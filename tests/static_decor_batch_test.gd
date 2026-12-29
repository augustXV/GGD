extends Node

const BATCH := preload("res://scripts/expedition/static_decor_batch.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok:
		failures += 1

func _add(out: Dictionary, mesh: Mesh, material: Material, layers: int, shadow: int, gi: int, xf: Transform3D) -> void:
	if mesh == null:
		return
	var key := [mesh,material,layers,shadow,gi]
	out.get_or_add(key,[]).append(xf)

func geometry(root: Node3D) -> Dictionary:
	var out := {}
	for mesh: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		_add(out,mesh.mesh,mesh.material_override,mesh.layers,mesh.cast_shadow,mesh.gi_mode,mesh.global_transform)
	for batch: MultiMeshInstance3D in root.find_children("*","MultiMeshInstance3D",true,false):
		if batch.multimesh == null:
			continue
		for i in batch.multimesh.instance_count:
			_add(out,batch.multimesh.mesh,batch.material_override,batch.layers,batch.cast_shadow,batch.gi_mode,batch.global_transform*batch.multimesh.get_instance_transform(i))
	return out

func equivalent(a: Dictionary,b: Dictionary, check_transforms: bool) -> bool:
	if a.size()!=b.size():
		print("Geometry group count: ",a.size()," vs ",b.size())
		return false
	for key in a:
		if not b.has(key) or a[key].size()!=b[key].size():
			print("Geometry key mismatch ",key," A ",a[key].size()," B ",b.get(key,[]).size())
			return false
		if not check_transforms:
			continue
		var remaining: Array = b[key].duplicate()
		for x: Transform3D in a[key]:
			var match_i := -1
			for i in remaining.size():
				var y: Transform3D = remaining[i]
				if x.origin.distance_to(y.origin)<0.001 and x.basis.is_equal_approx(y.basis):
					match_i = i
					break
			if match_i<0:
				print("Transform mismatch ",x," nearest ",remaining[0] if not remaining.is_empty() else null," key ",key)
				return false
			remaining.remove_at(match_i)
	return true

func collisions(root: Node3D) -> String:
	var data := []
	for shape: CollisionShape3D in root.find_children("*","CollisionShape3D",true,false):
		data.append([str(shape.get_path()),shape.global_transform,shape.shape.get_instance_id() if shape.shape!=null else 0,shape.disabled])
	for csg: CSGShape3D in root.find_children("*","CSGShape3D",true,false):
		data.append([str(csg.get_path()),csg.global_transform,csg.use_collision])
	return var_to_str(data).sha256_text()

func capture(cam: Camera3D, size: float) -> Image:
	cam.size = size
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()

func _run() -> void:
	if not "--no-room-batching" in OS.get_cmdline_user_args():
		check(false,"Launch with --no-room-batching for manual A/B")
		get_tree().quit(1)
		return
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25:
		await get_tree().physics_frame
	EconomyManager.add_resource("fuel",30)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Start seeded real expedition")
	if failures>0:
		get_tree().quit(failures)
		return
	var sector := ExpeditionManager.active_sector
	for i in 35:
		await get_tree().physics_frame
	while sector.nav_region.is_baking():
		await get_tree().process_frame
	var actor := ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	var rooms := sector._get_all_modular_rooms()
	var target: ModularRoom = rooms[1]
	for room in rooms:
		if room.has_meta("flat_count"):
			target = room
			break
	actor.global_position = target.to_global(Vector3(0,0.2,0))
	for i in 60:
		await get_tree().physics_frame
	get_tree().paused = true
	var before := geometry(sector)
	var before_collision := collisions(sector)
	var before_nodes := get_tree().get_node_count()
	var camera := get_viewport().get_camera_3d()
	var images: Array[Image] = []
	if DisplayServer.get_name()!="headless":
		for size in [4.0,14.0,36.0]:
			images.append(await capture(camera,size))
	var stats := BATCH.apply(rooms)
	check(stats.sources>0 and stats.sources==stats.instances and stats.batches<stats.sources,"Batch count: "+str(stats))
	var gpu := DisplayServer.get_name()!="headless"
	check(equivalent(before,geometry(sector),gpu),"Identical mesh/material/layer/shadow/GI counts"+(" and transforms" if gpu else " (dummy backend does not expose transforms)"))
	check(before_collision==collisions(sector),"CollisionShape and CSG identity, transforms and collision flags unchanged")
	check(before_nodes-get_tree().get_node_count()==stats.sources-stats.batches,"Expected runtime node reduction")
	if DisplayServer.get_name()!="headless":
		var index := 0
		for size in [4.0,14.0,36.0]:
			var after := await capture(camera,size)
			var original := images[index]
			var metrics := original.compute_image_metrics(after,false)
			print("IMAGE_COMPARE ",size," ",metrics)
			check(metrics.peak_snr>=45.0 and metrics.mean<0.1,"Frozen frame equivalent at zoom "+str(size))
			# Also report rather than hide rasterisation differences. Same frozen world, camera and exposure.
			if not OS.get_environment("GGD_TEST_ARTIFACTS").is_empty():
				var prefix := OS.get_environment("GGD_TEST_ARTIFACTS").path_join(str(int(size)))
				original.save_png(prefix+"_a.png")
				after.save_png(prefix+"_b.png")
			index += 1
	print("STATIC BATCH RESULT: ",failures)
	get_tree().quit(failures)
