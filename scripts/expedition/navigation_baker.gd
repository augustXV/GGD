extends RefCounted

# Parse physical colliders without asking RenderingServer for CSG meshes.
# Godot's built-in CSG navigation parser otherwise reads back visual meshes.
static func bake(region: NavigationRegion3D) -> void:
	if not is_instance_valid(region) or region.navigation_mesh == null or region.is_baking():
		return
	var mesh := region.navigation_mesh
	var group := StringName("_nav_colliders_%d" % region.get_instance_id())
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_EXPLICIT
	mesh.geometry_source_group_name = group
	var bodies: Array[Node] = []
	for body in region.find_children("*", "StaticBody3D", true, false):
		if not body.is_queued_for_deletion():
			body.add_to_group(group)
			bodies.append(body)

	# CSG collision is represented by CPU-side primitive shapes for this bake only.
	# The proxy is removed from physics by its disabled process mode.
	var proxy := StaticBody3D.new()
	proxy.process_mode = Node.PROCESS_MODE_DISABLED
	proxy.disable_mode = CollisionObject3D.DISABLE_MODE_REMOVE
	proxy.collision_layer = 1
	proxy.collision_mask = 0
	var inverse := region.global_transform.affine_inverse()
	for node in region.find_children("*", "CSGShape3D", true, false):
		var csg := node as CSGShape3D
		if not csg.use_collision or csg.is_queued_for_deletion() or csg.get_parent() is CSGShape3D:
			continue
		var shape: Shape3D
		if csg is CSGBox3D:
			var box := BoxShape3D.new()
			box.size = csg.size
			shape = box
		elif csg is CSGCylinder3D:
			var cylinder := CylinderShape3D.new()
			cylinder.radius = csg.radius
			cylinder.height = csg.height
			shape = cylinder
		elif csg is CSGSphere3D:
			var sphere := SphereShape3D.new()
			sphere.radius = csg.radius
			shape = sphere
		if shape == null:
			continue
		var collider := CollisionShape3D.new()
		collider.shape = shape
		collider.transform = inverse * csg.global_transform
		proxy.add_child(collider)
	region.add_child(proxy)
	proxy.add_to_group(group)
	# Scene parsing is synchronous; only the actual bake runs on the worker.
	region.bake_navigation_mesh(true)
	for body in bodies:
		if is_instance_valid(body):
			body.remove_from_group(group)
	proxy.remove_from_group(group)
	proxy.queue_free()
