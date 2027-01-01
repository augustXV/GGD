extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
const D := preload("res://scripts/building/room_dressing.gd")
const STALLS := preload("res://scripts/expedition/hall_stalls.gd")
const COLONY := preload("res://scripts/expedition/greenhouse_colony.gd")
const SCALE := 6 # pixels per metre of the 42 m module
static var _stamps := {}
static var _water_stamps := {}
const WATER_PROPS := ["greenhouse/01_seed_planter","greenhouse/37_fungal_planter","greenhouse/18_pump","greenhouse/40_filter_valve","greenhouse/41_pump_valve","greenhouse/17_filter","greenhouse/03_sink","greenhouse/24_shower"]
static var _pipes := {}
var marks: Image
var water_marks: Image
var sconces := ShaderMaterial.new()

func _init() -> void:
	sconces.shader = preload("res://scripts/expedition/greenhouse_sconce.gdshader")

# One contact map per room, in room coordinates. Red is reflected fungus light,
# green is the wall lamp spill and blue is occlusion. Use the actual rotated boxes.
func _stamp(at: Vector2, half: Vector2i, fungus: bool, lit: bool) -> void:
	var key := Vector4i(half.x,half.y,int(fungus),int(lit))
	if not _stamps.has(key):
		var radius := 14 if fungus or lit else 5
		var mid := half+Vector2i.ONE*radius
		var image := Image.create(mid.x*2,mid.y*2,false,Image.FORMAT_RGBA8)
		for y in image.get_height():
			for x in image.get_width():
				var p := (Vector2(x,y)+Vector2(0.5,0.5)-Vector2(mid)).abs()-Vector2(half)
				var d := p.max(Vector2.ZERO).length()
				image.set_pixel(x,y,Color(float(fungus),float(lit),1.0-smoothstep(0,5,d),1.0-smoothstep(0,radius,d)))
		_stamps[key] = image
	var stamp: Image = _stamps[key]
	var center := Vector2i((at+Vector2.ONE*21)*SCALE)
	marks.blend_rect(stamp,Rect2i(Vector2i.ZERO,stamp.get_size()),center-stamp.get_size()/2)

# Dedicated narrow, neutral wetness mask, only on the actual water-handling props.
# Same room coordinates as the existing contact RGB, no geometry or RNG.
func _water_stamp(at: Vector2, half: Vector2i) -> void:
	if not _water_stamps.has(half):
		var mid := half+Vector2i.ONE*5
		var img := Image.create(mid.x*2,mid.y*2,false,Image.FORMAT_RGBA8)
		for y in img.get_height():
			for x in img.get_width():
				var p := (Vector2(x,y)+Vector2(0.5,0.5)-Vector2(mid)).abs()-Vector2(half)
				var d := p.max(Vector2.ZERO).length()
				img.set_pixel(x,y,Color(1,1,1,1.0-smoothstep(0,5,d)))
		_water_stamps[half] = img
	var stamp: Image = _water_stamps[half]
	var center := Vector2i((at+Vector2.ONE*21)*SCALE)
	water_marks.blend_rect(stamp,Rect2i(Vector2i.ZERO,stamp.get_size()),center-stamp.get_size()/2)

func _contacts(parent: Node3D, transform: Transform3D, lit := false) -> void:
	for body in parent.get_children():
		if not body is StaticBody3D:
			continue
		var shape := body.get_child(0) as CollisionShape3D
		if not shape or not shape.shape is BoxShape3D:
			continue
		var size: Vector3 = shape.shape.size
		var box: AABB = transform*body.transform*shape.transform*AABB(-size/2,size)
		if box.position.y>0.1 or maxf(box.size.x,box.size.z)>3.6:
			continue
		var at := box.get_center()
		var half := Vector2i((Vector2(box.size.x,box.size.z)*SCALE/2).round())
		_stamp(Vector2(at.x,at.z),half,body.has_node("OysterCluster"),lit)
		for child in body.get_children():
			if child.get_meta("prop_key","") in WATER_PROPS:
				_water_stamp(Vector2(at.x,at.z),half)
				break

static func _band(parent: Node3D, ruined := false) -> void:
	var concrete := WallMaterialLibrary.get_material("wall_exp_ruined_soot" if ruined else "wall_shared_concrete_panel",false)
	for child in parent.get_children():
		if child is CSGBox3D:
			var bottom := maxf(0,child.position.y-child.size.y*0.5)
			child.material = P.SURFACE.wall_material_from(concrete,child.size.y,bottom,false,false,false,true)
		elif child is StaticBody3D:
			for mesh in child.get_children():
				if mesh.is_in_group("base_wall_visuals"):
					var glass: bool = mesh.is_in_group("glass_block_visuals")
					mesh.material_override = P.SURFACE.wall_material_from(null if glass else concrete,mesh.mesh.size.y,0,glass,false,false,true)

func dress(room: ModularRoom, interior: Node3D, material: ShaderMaterial) -> void:
	marks = Image.create(42*SCALE,42*SCALE,false,Image.FORMAT_RGBA8)
	marks.fill(Color.BLACK)
	water_marks = Image.create(42*SCALE,42*SCALE,false,Image.FORMAT_RGBA8)
	water_marks.fill(Color.BLACK)
	var ruined: bool = room.get_meta("room_style")=="ruins"
	_band(room.get_node("Walls"),ruined)
	_band(interior,ruined)
	_contacts(interior,Transform3D.IDENTITY)
	for node: Node3D in interior.get_children():
		if node.is_in_group("hall_stalls"):
			_contacts(node,node.transform)
		if not node.has_meta("activity"):
			continue
		var kind: String = node.get_meta("activity")
		var bay := node.has_meta("wall_anchor") and not node.has_meta("narrow")
		var shower := node.has_meta("shower")
		var violet := shower or kind in ["seed","clinic"]
		_contacts(node,node.transform,bay and not violet)
		if bay:
			var heavy := kind in ["filter","valves","repair"] and not shower
			_pipe_run(node,Vector3(0,0,-2.1),room,heavy,violet)
			if kind=="beds" and node.has_meta("side_bay"):
				var hooks := D.WALL.mount(node,Vector3(0,1.35,-2.1),Vector3.BACK,0.48,true,room)
				if hooks:
					P.part(hooks,Vector3(0,0.2,0),Vector3(1.62,0.09,0.046),P.WOOD)
					for x in [-0.55,0,0.55]:
						D.prop(hooks,"bunker_gas_mask",Vector3(x,0,0.15),Vector3(0.33,0.41,0.28))
			if not node.has_meta("side_bay"):
				if kind=="clinic":
					D.wall_prop(node,Vector3(0,1.35,-2.1),Vector3.BACK,"bunker_medkit",Vector3(0.58,0.42,0.19),room)
				elif kind in ["filter","valves","repair"]:
					D.wall_prop(node,Vector3(-0.74,1.12,-2.1),Vector3.BACK,"bunker_fusebox",Vector3(0.6,0.72,0.23),room)
				elif kind in ["seed","sort"]:
					_shelf(node,Vector3(0,1.24,-2.1),room,"bunker_carton" if kind=="sort" else "bunker_food_can")
		if ruined and not node.has_meta("log_index") and node.has_meta("wall_anchor"):
			var rng := D.rng_for(hash(node.position),"plaster")
			for i in 8:
				var p := Vector3(rng.randf_range(-1.3,1.3),0.04,rng.randf_range(0.64,1.25))
				D.prop(node,"custom_debris",p,Vector3(0.49,0.09,0.31)*rng.randf_range(0.5,1.4),i*2.4)
	if room.has_meta("waiting_hall"):
		material.set_shader_parameter("waiting",true)
		for x in [-12,12]:
			for z in [-11,11]:
				for dx in [-1.6,1.6]:
					_backrest(interior,Vector3(x+dx,0.8,z+signi(z)*0.37))
				D.prop(interior,"bunker_papers",Vector3(x+signi(x)*1.3,0.032,z-signi(z)*0.82),Vector3(0.63,0.048,0.4),x*0.24)
				D.prop(interior,"bunker_gas_mask" if x*z>0 else "bunker_rope",Vector3(x-2,0.95,z),Vector3(0.34,0.3,0.32))
				_pipe_run(interior,Vector3(x,0,signi(z)*20.7),room,false,false,PI if z>0 else 0.0)
	if room.has_meta("gallery_axis"):
		var axis: Vector3 = room.get_meta("gallery_axis")
		var side := Vector3.BACK if axis.x>0 else Vector3.RIGHT
		for end in [-1,1]:
			var at: Vector3 = axis*end*10.4-side*3.1
			_pipe_run(interior,at,room,false,false,atan2(side.x,side.z))
	material.set_shader_parameter("footprint",ImageTexture.create_from_image(marks))
	water_marks.convert(Image.FORMAT_R8)
	material.set_shader_parameter("water_footprint",ImageTexture.create_from_image(water_marks))

static func _shelf(parent: Node3D, at: Vector3, room: Node3D, key: String) -> void:
	var shelf := D.WALL.mount(parent,at,Vector3.BACK,0.67,true,room)
	if not shelf:
		return
	P.part(shelf,Vector3(0,0,0.21),Vector3(1.76,0.067,0.42),P.WOOD)
	for x in [-0.66,0.66]:
		P.part(shelf,Vector3(x,-0.16,0.16),Vector3(0.053,0.42,0.05),P.STEEL).rotation.x = PI/4
	var can := key=="bunker_food_can"
	for i in (6 if can else 3):
		var size := Vector3(0.19,0.28,0.19) if can else Vector3(0.45,0.32,0.34)
		var x := (i-2.5)*0.27 if can else (i-1)*0.54
		D.prop(shelf,key,Vector3(x,0.034+size.y/2,0.22),size)

static func _backrest(parent: Node3D, at: Vector3) -> void:
	for side in [-1,1]:
		P.part(parent,at+Vector3(side*1.07,0.29,0),Vector3(0.063,0.72,0.083),P.STEEL)
	for i in 3:
		P.part(parent,at+Vector3.UP*(0.21+i*0.175),Vector3(2.46,0.14,0.074),Color("855338"))

func stall(bay: Node3D) -> void:
	_band(bay)
	var index := STALLS.TITLES.find(bay.get_meta("site"))
	_pipe_run(bay,Vector3(1.95,0,-4.89),bay,index==3,index in [0,2])
	_shelf(bay,Vector3(-2,1.05,-4.89),bay,["bunker_medkit","bunker_food_can","bunker_radio","bunker_carton","bunker_ammo_can"][index])
	var details := ["bunker_medkit","dining_mug","bunker_radio","bunker_toolbox","bunker_gas_mask"]
	D.prop(bay,details[index],Vector3(2.84,1.11,3.04),Vector3(0.5,0.32,0.38))
	COLONY.sprout(bay,Vector3(-5.41,0,-4.35),0.35,1.5)
	for side in [-1,1]:
		P.part(bay,Vector3(side*5.45,0.01,0),Vector3(0.085,0.01,8.94),Color("b78c50"))
		P.part(bay,Vector3(0,0.01,side*4.44),Vector3(10.9,0.01,0.085),Color("b78c50"))

# The support owns the fade. No pipes are mounted on doors or free-standing islands.
func _pipe_run(parent: Node3D, at: Vector3, room: Node3D, heavy: bool, violet: bool, yaw := 0.0) -> void:
	var mount := D.WALL.mount(parent,at+Vector3.UP*1.25,Vector3.BACK.rotated(Vector3.UP,yaw),2.3,true,room)
	if not mount:
		return
	if not _pipes.has(heavy):
		_pipes[heavy] = _manifold(heavy)
	var item := MeshInstance3D.new()
	item.name = "IrrigationPipes"
	item.mesh = _pipes[heavy]
	item.position.y = -1.25
	item.visibility_range_end = 42
	mount.add_child(item)
	# All wall lenses share the room circuit. They add no bulbs, triggers or light slots.
	var p := Vector3(0,0.27 if heavy else 0.57,0.064)
	var case_size := Vector3(1.91,0.23,0.1) if violet else Vector3(0.34,0.46,0.11)
	P.part(mount,p,case_size,Color("3a322e"))
	var glow := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(3.2,1.54)
	glow.mesh = quad
	glow.material_override = sconces
	glow.set_instance_shader_parameter("violet",violet)
	glow.position = p+Vector3.BACK*0.062
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.visibility_range_end = 42
	mount.add_child(glow)

# Batch collars, wheels, elbows and risers into one reusable mesh per pipe size.
static func _manifold(heavy: bool) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bronze := Color("995939")
	var steel := Color("514746")
	var radius := 0.115 if heavy else 0.052
	var z := radius+0.02
	for i in 2:
		var y := 2.31-i*(0.5 if heavy else 0.16)
		var r := radius*(1.0 if i==0 else 0.72)
		var x := 2.56-i*0.22
		var tint := steel if i==0 else bronze
		_rod(surface,Vector3(0,y,z),Vector3(x*2,0,0),r,tint)
		for side in [-1,1]:
			_rod(surface,Vector3(side*x,y*0.5,z),Vector3(0,y,0),r,tint)
			_rod(surface,Vector3(side*x,y,z),Vector3(0,r*2.1,0),r*1.18,steel)
			for h in [0.19,y-0.21]:
				_rod(surface,Vector3(side*x,h,z),Vector3(0,0.087,0),r*1.35,steel)
		for joint in [-2.0,-0.61,0.61,2.0]:
			_rod(surface,Vector3(joint,y,z),Vector3(0.09,0,0),r*1.35,bronze if i==0 else steel)
		if heavy:
			var center := Vector3(-0.88 if i else 0.96,y,z+0.23)
			_rod(surface,center-Vector3.BACK*0.1,Vector3(0,0,0.28),0.057,bronze)
			for j in 16:
				var spoke := Vector3.RIGHT.rotated(Vector3.BACK,j*TAU/16)*0.18
				var next := spoke.rotated(Vector3.BACK,TAU/16)
				_rod(surface,center+(spoke+next)*0.5,next-spoke,0.027,Color("be4824"))
				if j%4==0:
					_rod(surface,center+spoke/2,spoke,0.018,bronze)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.metallic = 0.39
	mat.roughness = 0.53
	surface.set_material(mat)
	return surface.commit()

static func _rod(surface: SurfaceTool, center: Vector3, axis: Vector3, radius: float, color: Color) -> void:
	var along := axis.normalized()
	var across := Vector3.RIGHT if absf(along.y)>0.99 else along.cross(Vector3.UP).normalized()
	surface.set_color(color)
	for i in 10:
		var a := across.rotated(along,TAU*i/10)
		var b := across.rotated(along,TAU*(i+1)/10)
		for k in [0,1,2,2,1,3]:
			var normal := a if k<2 else b
			surface.set_normal(normal)
			surface.add_vertex(center+normal*radius+axis*(0.5 if k%2 else -0.5))
