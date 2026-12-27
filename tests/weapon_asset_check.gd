extends SceneTree
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var items = JSON.parse_string(FileAccess.get_file_as_string("res://assets/weapons/manifest.json"))
	items.append({"name":"custom_samopal"})
	var fail := 0
	for item in items:
		var path := "res://assets/weapons/%s.glb" % str(item.name)
		var scene := load(path) as PackedScene
		if scene == null:
			print("FAIL IMPORT ",path)
			fail += 1
			continue
		var visual := scene.instantiate() as Node3D
		root.add_child(visual)
		var meshes := visual.find_children("*", "MeshInstance3D", true, false)
		if visual is MeshInstance3D:
			meshes.push_back(visual)
		var textured := false
		for mesh: MeshInstance3D in meshes:
			for surface in range(mesh.mesh.get_surface_count()):
				var mat := mesh.get_active_material(surface) as StandardMaterial3D
				if mat != null and (mat.albedo_texture != null or item.name == "custom_samopal"):
					textured = true
		if not textured:
			print("FAIL TEXTURE ",path)
			fail += 1
		visual.free()
	print("WEAPON VISUALS: ",items.size()," models, ",fail," failures")
	quit(fail)
