extends Node

const SURFACE = preload("res://scripts/building/base_surface.gd")

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25:
		await get_tree().physics_frame
	EconomyManager.add_resource("fuel",60)
	var args := OS.get_cmdline_user_args()
	var repeat := "--repeat" in args
	for lap in range(2 if repeat else 1):
		if not await _sample(lap, "--micro" in args):
			get_tree().quit(1)
			return
		if lap == 0 and repeat:
			ExpeditionManager.evacuate()
			for i in 25:
				await get_tree().physics_frame
	get_tree().quit(0)

func _sample(lap: int, micro: bool) -> bool:
	var start := Time.get_ticks_msec()
	if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false):
		return false
	var sector := ExpeditionManager.active_sector
	print("LOAD ",lap," synchronous_ms=", Time.get_ticks_msec()-start, " meshes=",sector.find_children("*","MeshInstance3D",true,false).size()," rooms=",sector.generator._placed_rooms.size(), " clipped_faces=",sector.generation_stats.coplanar_faces_removed)
	var sync := Time.get_ticks_msec()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		print("LOAD ",lap," first_draw_ms=",Time.get_ticks_msec()-start)
	for i in 4:
		await get_tree().physics_frame
	print("LOAD ",lap," first_frames_ms=", Time.get_ticks_msec()-sync, " baking=", sector.nav_region.is_baking())
	while sector.nav_region.is_baking():
		await get_tree().process_frame
	print("LOAD ",lap," ready_ms=",Time.get_ticks_msec()-start," polys=",sector.nav_region.navigation_mesh.get_polygon_count())
	if micro:
		var rooms := sector._get_all_modular_rooms()
		for room in rooms:
			if room.get_sockets() != room.find_children("*", "RoomSocket", true, false):
				print("FAIL: Scoped sockets order/count changed")
				return false
		var unique_static := {}
		var total_static := 0
		for shape in sector.find_children("*","CollisionShape3D",true,false):
			if shape.get_parent() is StaticBody3D and shape.shape is BoxShape3D:
				unique_static[shape.shape.get_instance_id()] = true
				total_static += 1
		print("MICRO static box resources ",unique_static.size(),"/",total_static)
		var begin := Time.get_ticks_usec()
		var socket_count := 0
		for i in 100:
			for room in rooms:
				socket_count += room.get_sockets().size()
		print("MICRO sockets 100 full passes: ",(Time.get_ticks_usec()-begin)/1000.0," ms, socket_count=",socket_count)
		begin = Time.get_ticks_usec()
		var center := SURFACE._fade_center
		var camera := SURFACE._fade_camera
		for i in 500:
			SURFACE.update_wall_fade(center+Vector3(float(i)*0.01,0,0),camera)
		print("MICRO fade 500 moving updates: ",(Time.get_ticks_usec()-begin)/1000.0," ms, materials=",SURFACE._walls.size())
		SURFACE.update_wall_fade(center,camera)
	return true