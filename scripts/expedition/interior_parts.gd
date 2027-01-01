extends RefCounted

const SURFACE := preload("res://scripts/building/base_surface.gd")
const WOOD := Color("70452e")
const DARK := Color("362c28")
const IVORY := Color("c2b18f")
const STEEL := Color("495a58")
static var materials := {}
static var shapes := {}
static var _collision_shapes := {}

static func part(parent: Node3D, at: Vector3, size: Vector3, tint: Color) -> MeshInstance3D:
	if not materials.has(tint):
		var material := StandardMaterial3D.new()
		material.albedo_color = tint
		material.roughness = 0.88
		materials[tint] = material
	if not shapes.has(size):
		if shapes.size() >= 4096:
			shapes.clear()
		var shape := BoxMesh.new()
		shape.size = size
		shapes[size] = shape
	var item := MeshInstance3D.new()
	item.mesh = shapes[size]
	item.material_override = materials[tint]
	item.position = at
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The first visual exactly matching a large physical box casts a shadow; trim does not.
	if parent is StaticBody3D and parent.get_child_count()==1 and size.y>=0.60 and minf(size.x,size.z)>=0.30:
		var collider := parent.get_child(0) as CollisionShape3D
		var box := collider.shape as BoxShape3D if collider != null else null
		if box != null and box.size.is_equal_approx(size) and collider.position.is_equal_approx(at):
			item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(item)
	return item

static func collision(parent: Node3D, size: Vector3) -> CollisionShape3D:
	var shape := CollisionShape3D.new()
	if parent is StaticBody3D:
		if not _collision_shapes.has(size):
			if _collision_shapes.size() >= 4096:
				_collision_shapes.clear()
			var box := BoxShape3D.new()
			box.size = size
			_collision_shapes[size] = box
		shape.shape = _collision_shapes[size]
	else:
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
	parent.add_child(shape)
	return shape

static func solid(parent: Node3D, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	collision(body, size)
	parent.add_child(body)
	return body

# Both sides of an opening use the same transverse coordinate. Never grow
# beyond the envelope reserved by the layout or change the span of a panel.
static func wall_size(at: Vector3, size: Vector3, finish: String) -> Vector3:
	var axis := Vector3.AXIS_X if size.x<size.z else Vector3.AXIS_Z
	if size.y<1.8 or size[axis]>0.55 or maxf(size.x,size.z)<0.6:
		return size
	var line := roundi(at[axis]*100)
	var ratio := 1.0
	if "glass" in finish:
		ratio = 0.55
	elif "concrete" not in finish and "utility" not in finish:
		ratio = [0.58,0.76,1.0][posmod(line+axis,3)]
	size[axis] = minf(size[axis],maxf(0.085,snappedf(size[axis]*ratio,0.005)))
	return size

static func wall(parent: Node3D, at: Vector3, size: Vector3, finish := "wall_base_apartment_wallpaper", cutaway := true) -> void:
	size = wall_size(at,size,finish)
	var body := solid(parent, at, size)
	body.add_child(SURFACE.wall_visual(size, finish, cutaway))

static func label(parent: Node3D, at: Vector3, text: String, distance := 10.0) -> Label3D:
	var sign := Label3D.new()
	sign.position = at
	sign.text = text
	sign.pixel_size = 0.009
	sign.font_size = 26
	sign.outline_size = 6
	sign.modulate = Color("e6d6a9")
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.visibility_range_end = distance
	parent.add_child(sign)
	return sign

static func scuff(parent: Node3D, at: Vector3, rng: RandomNumberGenerator, wear: int) -> void:
	for i in range(2 + wear):
		var p := at + Vector3(rng.randf_range(-0.75, 0.75), 0.004 * i, rng.randf_range(-0.7, 0.7))
		var scratch := part(parent, p, Vector3(rng.randf_range(0.14, 0.7), 0.007, 0.02 + 0.03 * wear), Color("4b4034") if i % 2 == 0 else Color("8a775d"))
		scratch.rotation.y = rng.randf_range(-0.6, 0.6)
	if wear >= 2:
		part(parent, at + Vector3(0.3, 0.03, -0.5), Vector3(0.31, 0.012, 0.24), IVORY).rotation.y = 0.42

static func handrail(parent: Node3D, at: Vector3, run: float, rise: float) -> void:
	for i in 5:
		var t := i / 4.0
		part(parent, at + Vector3(0, t * rise + 0.43, t * run), Vector3(0.05, 0.9, 0.05), STEEL)
	var rail := part(parent, at + Vector3(0, rise * 0.5 + 0.9, run * 0.5), Vector3(0.11, 0.09, Vector2(run, rise).length() + 0.15), WOOD)
	rail.rotation.x = -atan2(rise, run)

static func mailboxes(parent: Node3D, at: Vector3, number: int) -> void:
	var mount := preload("res://scripts/building/wall_attachment.gd").mount(parent, at, Vector3.FORWARD, 0.92)
	if mount != null:
		parent = mount
		at = Vector3.ZERO
	part(parent, at, Vector3(1.74, 0.92, 0.24), STEEL)
	for i in 4:
		for row in 2:
			var p := at + Vector3(i * 0.42 - 0.63, row * 0.44 - 0.22, -0.13)
			part(parent, p, Vector3(0.395, 0.405, 0.03), Color("70817a") if (i + row + number) % 4 else Color("755342"))
			part(parent, p + Vector3(0, 0.12, -0.025), Vector3(0.29, 0.038, 0.02), DARK)
			if i == 2:
				part(parent, p + Vector3(0, 0.06, -0.06), Vector3(0.21, 0.14, 0.01), IVORY).rotation.z = 0.21


# A plaque is geometry on the wall, never a billboard across the passage.
static func plaque(parent: Node3D, at: Vector3, normal: Vector3, text: String, width: float = 3.0, search_root: Node3D = null) -> Node3D:
	var height := 0.86 if "\n" in text or text.length() > 25 else 0.48
	var mount := preload("res://scripts/building/wall_attachment.gd").mount(parent, at, normal, height, true, search_root)
	if mount == null:
		return null
	mount.name = "PassagePlaque"
	mount.add_to_group("wall_plaques")
	var plate := part(mount, Vector3.ZERO, Vector3(width, height, 0.04), Color("#343d38"))
	var sign := Label3D.new()
	sign.text = text
	sign.position.z = 0.036
	sign.font_size = 32
	sign.pixel_size = 0.008
	sign.outline_size = 1
	sign.modulate = Color("#eadfc5")
	sign.width = width / sign.pixel_size - 24
	sign.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sign.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	sign.visibility_range_end = plate.visibility_range_end
	mount.add_child(sign)
	return mount
