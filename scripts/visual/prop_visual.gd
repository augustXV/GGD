extends RefCounted

const ROOT := "res://assets/props/"
const GREENHOUSE_ROOT := "res://assets/biom/greenhouse/model/props/"
const PBR := preload("res://scripts/building/period_pbr.gd")
static var _models: Dictionary = {}
static var _model_bounds: Dictionary = {}
static var _worn_materials: Dictionary = {}

static func model_path(key: String) -> String:
	if key.begins_with("greenhouse/"):
		return GREENHOUSE_ROOT + key.trim_prefix("greenhouse/") + ".glb"
	return ROOT + key + ".glb"

# Visual shell fitted to a pre-existing gameplay volume; does not create colliders.
static func mount(parent: Node3D, key: String, center: Vector3, size: Vector3) -> Node3D:
	return mount_path(parent, model_path(key), key, center, size)

# The imported fronts face +Z. Fit in local axes before turning around the footprint centre.
static func facing(parent: Node3D, key: String, center: Vector3, size: Vector3, front: Vector3) -> Node3D:
	var local_size := Vector3(size.z,size.y,size.x) if absf(front.x)>0.5 else size
	var visual := mount(parent,key,Vector3.ZERO,local_size)
	if visual:
		var yaw := atan2(front.x,front.z)
		visual.position = center+visual.position.rotated(Vector3.UP,yaw)
		visual.rotation.y = yaw
	return visual

static func mount_path(parent: Node3D, path: String, key: String, center: Vector3, size: Vector3) -> Node3D:
	if not _models.has(path):
		if not ResourceLoader.exists(path):
			return null
		_models[path] = load(path) as PackedScene
	var packed: PackedScene = _models[path]
	if packed == null:
		return null
	var visual := Node3D.new()
	visual.name = "Prop_" + key
	visual.set_meta("prop_key", key)
	parent.add_child(visual)
	var imported := packed.instantiate() as Node3D
	if imported == null:
		visual.queue_free()
		return null
	visual.add_child(imported)
	for mesh: MeshInstance3D in imported.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_begin = 0.0
		mesh.visibility_range_end = 0.0
		if size.length() < 0.72:
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if key.begins_with("custom_"):
			_weather(mesh)
	if not _model_bounds.has(path):
		_model_bounds[path] = _bounds(visual, imported)
	var bounds: AABB = _model_bounds[path]
	if bounds.size.x <= 0.001 or bounds.size.y <= 0.001 or bounds.size.z <= 0.001:
		visual.queue_free()
		return null
	# Match long furniture to a rotated existing footprint.
	if maxf(size.x, size.z) > minf(size.x, size.z) * 1.2 and maxf(bounds.size.x, bounds.size.z) > minf(bounds.size.x, bounds.size.z) * 1.2 and (size.x > size.z) != (bounds.size.x > bounds.size.z):
		imported.rotate_y(PI * 0.5)
		var rotated_key := path + ":rotated"
		if not _model_bounds.has(rotated_key):
			_model_bounds[rotated_key] = _bounds(visual, imported)
		bounds = _model_bounds[rotated_key]
	var factor := size / bounds.size
	visual.scale = factor
	visual.position = center - bounds.get_center() * factor
	return visual

# One shared, inexpensive wear texture for the original Blender models.
static func _weather(mesh: MeshInstance3D) -> void:
	var path := ROOT + "textures/custom_wear.png"
	if mesh.mesh == null or not ResourceLoader.exists(path):
		return
	for surface in mesh.mesh.get_surface_count():
		var original := mesh.get_active_material(surface) as StandardMaterial3D
		if original == null or original.albedo_texture != null:
			continue
		var id := original.get_instance_id()
		if not _worn_materials.has(id):
			var worn := original.duplicate() as StandardMaterial3D
			worn.albedo_texture = load(path)
			worn.albedo_color = original.albedo_color.darkened(0.15)
			worn.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			worn.uv1_scale = Vector3(2,2,2)
			var name := original.resource_name.to_lower()
			if name == "wood":
				var maps := PBR.maps("rosewood_veneer_02")
				if not maps.is_empty():
					worn.albedo_texture = maps[0]
					worn.albedo_color = Color(0.9,0.85,0.78)
					worn.roughness = 0.82
					worn.uv1_scale = Vector3.ONE
			_worn_materials[id] = worn
		mesh.set_surface_override_material(surface, _worn_materials[id])

# Zero render layers, not visibility: preserve the CSG's original collision.
static func replace_csg(old: CSGShape3D, key: String, yaw: float = 0.0) -> void:
	if old == null:
		return
	var dim := Vector3.ZERO
	if old is CSGBox3D:
		dim = old.size
	elif old is CSGCylinder3D:
		dim = Vector3(old.radius * 2.0, old.height, old.radius * 2.0)
	if dim == Vector3.ZERO:
		return
	var visual := mount(old, key, Vector3.ZERO, dim)
	if visual != null:
		visual.position = visual.position.rotated(Vector3.UP, yaw)
		visual.rotation.y = yaw
		old.layers = 0
		old.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _bounds(root: Node3D, imported: Node3D) -> AABB:
	var meshes := imported.find_children("*", "MeshInstance3D", true, false)
	if imported is MeshInstance3D:
		meshes.push_back(imported)
	var result := AABB()
	var first := true
	for mesh: MeshInstance3D in meshes:
		if mesh.mesh == null:
			continue
		var relative := mesh.transform
		var p := mesh.get_parent_node_3d()
		while p != root and p != null:
			relative = p.transform * relative
			p = p.get_parent_node_3d()
		var box := relative * mesh.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result
