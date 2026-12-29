extends RefCounted

# Batch only opaque, shadow-free stationary dressing and bare trim, never walls,
# carried props, independently hidden nodes or gameplay objects.
const CELL_SIZE := 21.0
const MIN_INSTANCES := 3
const STATIC_TAGS := ["room_equipment","raid_worksites","expedition_flats","room_dressing"]

static func _opaque(material: Material) -> bool:
	return material is StandardMaterial3D and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED

static func _plain_path(node: Node, stop: Node) -> bool:
	while node != null and node != stop:
		if node.get_script() != null or not (node.get_class() in ["Node3D","StaticBody3D"]):
			return false
		if not node.is_visible_in_tree():
			return false
		for tag in node.get_groups():
			if not tag in STATIC_TAGS:
				return false
		node = node.get_parent()
	return node == stop

static func _eligible(mesh: MeshInstance3D) -> bool:
	if mesh.mesh == null or mesh.get_child_count()!=0 or mesh.get_script()!=null or not mesh.get_groups().is_empty():
		return false
	if not mesh.is_visible_in_tree() or mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
		return false
	if mesh.visibility_range_begin != 0.0 or mesh.visibility_range_end != 0.0 or mesh.transparency != 0.0 or mesh.material_overlay != null:
		return false
	if mesh.skin != null or (mesh.mesh is ArrayMesh and mesh.mesh.get_blend_shape_count()!=0) or mesh.top_level or mesh.extra_cull_margin != 0.0:
		return false
	if mesh.material_override != null and not _opaque(mesh.material_override):
		return false
	for i in mesh.mesh.get_surface_count():
		if mesh.get_surface_override_material(i) != null or not _opaque(mesh.get_active_material(i)):
			return false
	return true

static func _record(mesh: MeshInstance3D, root: Node3D, groups: Dictionary) -> void:
	if not _eligible(mesh):
		return
	var xf := root.global_transform.affine_inverse() * mesh.global_transform
	# Avoid huge bounds that defeat frustum culling across the entire floor.
	var cell := Vector2i(floori(xf.origin.x/CELL_SIZE),floori(xf.origin.z/CELL_SIZE))
	var key := [mesh.mesh,mesh.material_override,mesh.layers,mesh.gi_mode,cell]
	groups.get_or_add(key,[]).append(mesh)

static func apply(rooms: Array[ModularRoom]) -> Dictionary:
	var stats := {"sources":0,"batches":0,"instances":0,"usec":0}
	var started := Time.get_ticks_usec()
	for room in rooms:
		var root := room.get_node_or_null("FunctionalInterior") as Node3D
		if root == null:
			continue
		var groups := {}
		# Only plain, static subtrees. The layout groups are annotations,
		# never behaviour; all other group/script boundaries remain untouched.
		for mesh: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
			if _plain_path(mesh.get_parent(),root):
				_record(mesh,root,groups)
		for key in groups:
			var nodes: Array = groups[key]
			if nodes.size()<MIN_INSTANCES:
				continue
			var first := nodes[0] as MeshInstance3D
			var batch := MultiMeshInstance3D.new()
			batch.name = "StaticDecorBatch"
			batch.cast_shadow = first.cast_shadow
			batch.layers = first.layers
			batch.gi_mode = first.gi_mode
			batch.material_override = first.material_override
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = first.mesh
			mm.instance_count = nodes.size()
			var bounds := AABB()
			for i in nodes.size():
				var source := nodes[i] as MeshInstance3D
				var xf := root.global_transform.affine_inverse()*source.global_transform
				mm.set_instance_transform(i,xf)
				var item_bounds := xf * source.get_aabb()
				bounds = item_bounds if i==0 else bounds.merge(item_bounds)
			mm.custom_aabb = bounds
			batch.multimesh = mm
			root.add_child(batch)
			for source: MeshInstance3D in nodes:
				source.free()
			stats.sources += nodes.size()
			stats.batches += 1
			stats.instances += mm.instance_count
	stats.usec = Time.get_ticks_usec()-started
	return stats
