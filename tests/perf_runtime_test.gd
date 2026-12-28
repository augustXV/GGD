extends Node

const SURFACE := preload("res://scripts/building/base_surface.gd")
const MOUNTS := preload("res://scripts/building/wall_attachment.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, msg: String) -> void:
	print("PASS: " if ok else "FAIL: ", msg)
	if not ok: failures += 1

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25: await get_tree().physics_frame
	EconomyManager.add_resource("fuel",30)
	if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false):
		get_tree().quit(1)
		return
	var sector := ExpeditionManager.active_sector
	for i in 35: await get_tree().physics_frame
	while sector.nav_region.is_baking(): await get_tree().process_frame
	var mounts := get_tree().get_nodes_in_group("wall_attachments")
	var cam := get_viewport().get_camera_3d()
	var positions: Array[Vector3] = []
	for room in sector._get_all_modular_rooms():
		for x in [-8,0,8]:
			positions.append(room.to_global(Vector3(x,0.4,-5)))
	var all_equal := true
	var largest_near := 0
	var indexed_usec := 0
	var old_usec := 0
	for at in positions:
		var start := Time.get_ticks_usec()
		SURFACE.update_wall_fade(at,cam.global_basis.z)
		indexed_usec += Time.get_ticks_usec()-start
		largest_near = maxi(largest_near,MOUNTS._previous.size())
		var indexed: Array[bool] = []
		for mount in mounts: indexed.append(mount.visible)
		start = Time.get_ticks_usec()
		for mount in mounts: mount._process(0.0)
		old_usec += Time.get_ticks_usec()-start
		for i in mounts.size():
			if indexed[i]!=mounts[i].visible: all_equal=false
	check(all_equal,"Indexed cutaway matches every original attachment visibility test")
	check(largest_near < mounts.size()/4,"Cutaway scans only local mounts")
	print("MOUNTS positions=",positions.size()," total=",mounts.size()," max_near=",largest_near," index_us=",indexed_usec," old_us=",old_usec)

	var idle_cargo := get_tree().get_nodes_in_group("heavy_cargo").filter(func(c): return sector.is_ancestor_of(c) and c.carrier_front==null)
	check(not idle_cargo.is_empty() and idle_cargo.all(func(c): return not c.is_physics_processing()),"Idle cargo has no scripted physics callback")
	print("CARGO idle callbacks removed=",idle_cargo.size())
	var possessed: PossessedEnemy
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy is PossessedEnemy and sector.is_ancestor_of(enemy):
			possessed = enemy
			break
	check(is_instance_valid(possessed),"Possessed patrol exists")
	if not is_instance_valid(possessed):
		get_tree().quit(1)
		return
	possessed.set_physics_process(false)
	var nav := possessed.nav_agent
	var map := nav.get_navigation_map()
	var destination := NavigationServer3D.map_get_closest_point(map,possessed.global_position+Vector3(3,0,3))
	var events := [0]
	nav.path_changed.connect(func(): events[0]+=1)
	for i in 24:
		possessed._repath_timer=0
		possessed._repath_to(destination)
		nav.get_next_path_position()
		await get_tree().physics_frame
	check(nav.is_target_reachable(),"Fixed patrol target stays reachable")
	print("NAV same_target_path_changed=",events[0])
	check(events[0]<=2,"Same reachable target does not recompute a path every tick")
	var new_destination := NavigationServer3D.map_get_closest_point(map,destination+Vector3(-3,0,2))
	possessed._repath_timer=0
	possessed._repath_to(new_destination)
	await get_tree().physics_frame
	nav.get_next_path_position()
	check(nav.target_position==new_destination,"A changed destination is still sent to navigation")
	ExpeditionManager.evacuate()
	for i in 25: await get_tree().physics_frame
	var indexed_mounts := 0
	for bucket: Dictionary in MOUNTS._buckets.values(): indexed_mounts += bucket.size()
	check(indexed_mounts == get_tree().get_nodes_in_group("wall_attachments").size(),"Returning to base removes departed floor entries")
	print("PERF RESULT: ", failures)
	get_tree().quit(failures)