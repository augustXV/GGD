extends SceneTree
const PROP := preload("res://scripts/visual/prop_visual.gd")
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	var anchor := Node3D.new()
	root.add_child(anchor)
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/props/manifest.json"))
	var directory := DirAccess.open("res://assets/props")
	for file in directory.get_files():
		if file.begins_with("custom_") and file.ends_with(".glb"):
			data.append({"name":file.get_basename()})
	for file in DirAccess.get_files_at(PROP.GREENHOUSE_ROOT):
		if file.ends_with(".glb"):
			data.append({"name":"greenhouse/" + file.get_basename()})
	var failed := 0
	for item in data:
		var key: String = item.name
		var packed := load(PROP.model_path(key)) as PackedScene
		if packed == null:
			print("FAIL LOAD ",key)
			failed += 1
			continue
		var source := packed.instantiate() as Node3D
		anchor.add_child(source)
		var count := 0
		for mesh: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
			for i in range(mesh.mesh.get_surface_count()):
				var mat := mesh.get_active_material(i) as StandardMaterial3D
				if mat != null and (mat.albedo_texture != null or key.begins_with("custom_")):
					count += 1
		if count == 0:
			print("FAIL TEXTURE ", key)
			failed += 1
		source.free()
		var detached := Node3D.new()
		var visual := PROP.mount(detached,key,Vector3(1,1,1),Vector3(1.0,1.4,0.7))
		anchor.add_child(detached)
		if visual == null:
			print("FAIL FIT ",key)
			failed += 1
		else:
			var imported := visual.get_child(0) as Node3D
			var bounds := detached.global_transform.affine_inverse() * visual.global_transform * PROP._bounds(visual,imported)
			if bounds.size.distance_to(Vector3(1,1.4,0.7)) > 0.01 or bounds.get_center().distance_to(Vector3.ONE) > 0.01:
				print("FAIL BOUNDS ",key," ",bounds)
				failed += 1
		detached.free()
	print("PROP CHECK: ",data.size()," models, ",failed," failures")
	quit(failed)
