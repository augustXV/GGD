extends Node3D

func _ready() -> void:
	var mesh := NavigationMesh.new()
	var verts := PackedVector3Array()
	var idx: Dictionary = {}
	var quads: Array[Array] = [
		[Vector3(0, 0.5, -1.15), Vector3(0, 0.5, 1.15), Vector3(10, 0.5, 1.15), Vector3(10, 0.5, -1.15)],
		[Vector3(4.2, 0.5, 1.1), Vector3(4.2, 0.5, 1.9), Vector3(5.8, 0.5, 1.9), Vector3(5.8, 0.5, 1.1)],
		[Vector3(2.35, 0.5, 1.85), Vector3(2.35, 0.5, 5.65), Vector3(8.65, 0.5, 5.65), Vector3(8.65, 0.5, 1.85)],
	]
	for quad: Array in quads:
		var indices := PackedInt32Array()
		for p: Vector3 in quad:
			if not idx.has(p):
				idx[p] = verts.size()
				verts.append(p)
			indices.append(int(idx[p]))
		mesh.add_polygon(indices)
	mesh.vertices = verts
	var region := NavigationRegion3D.new()
	region.navigation_mesh = mesh
	add_child(region)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var map: RID = get_world_3d().navigation_map
	var path: PackedVector3Array = NavigationServer3D.map_get_path(map, Vector3(1, 0.5, 0), Vector3(5.5, 0.5, 4), true)
	print("TJOIN path points: %d, end dist: %.2f" % [path.size(), path[path.size() - 1].distance_to(Vector3(5.5, 0.5, 4)) if path.size() > 0 else -1.0])
	get_tree().quit()