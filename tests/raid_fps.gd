extends Node

# Windowed benchmark. Use --disable-vsync without --fixed-fps.
func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25:
		await get_tree().physics_frame
	EconomyManager.add_resource("fuel",30)
	var squad := "--squad" in OS.get_cmdline_user_args()
	if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",squad):
		get_tree().quit(1)
		return
	var sector := ExpeditionManager.active_sector
	for i in 35:
		await get_tree().physics_frame
	while sector.nav_region.is_baking():
		await get_tree().process_frame
	var actor := ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	print("BENCH squad ",ExpeditionManager.squad_manager.members.size())
	var points := {}
	for room in sector._get_non_entry_rooms():
		if room.has_meta("flat_count"):
			points.get_or_add("flats",room)
		elif room.get_meta("passage_units",0)>0:
			points.get_or_add("corridor",room)
		elif room.has_meta("inner_zones"):
			points.get_or_add("work",room)
	var counts := {}
	for group in ["room_equipment","raid_worksites","room_dressing","field_supplies","shift_logs","passage_furniture"]:
		counts[group] = get_tree().get_nodes_in_group(group).filter(func(n): return sector.is_ancestor_of(n)).size()
	print("BENCH ",RenderingServer.get_video_adapter_name()," ",get_viewport().size," zoom ",get_viewport().get_camera_3d().size," ",counts," meshes ",sector.find_children("*","MeshInstance3D",true,false).size())
	var fixtures := get_tree().get_nodes_in_group("wall_attachments")
	var begin := Time.get_ticks_usec()
	for j in 80:
		for mount in fixtures:
			mount._process(0.016)
	print("BENCH attachments %d, full pass %.3f ms" % [fixtures.size(),(Time.get_ticks_usec()-begin)/80000.0])
	if points.size()!=3:
		get_tree().quit(1)
		return
	for lap in 2:
		for label in ["work","corridor","flats"]:
			await sample(actor,points[label],label,lap)
	get_tree().quit()

func sample(actor: PlayerController, room: ModularRoom, label: String, lap: int) -> void:
	var times: Array[float] = []
	var totals := Vector4.ZERO
	var side := -1.0
	for member in ExpeditionManager.squad_manager.members:
		if member!=actor:
			member.global_position = room.to_global(Vector3(side,0.1,-7))
			side = 1.0
	var start := Time.get_ticks_usec()
	var prev := start
	while true:
		var now := Time.get_ticks_usec()
		var t := (now-start)*0.000001-1.0
		actor.global_position = room.to_global(Vector3(0,0.1,clampf(t,0,3)*4-6))
		if t>=0:
			times.append((now-prev)/1000.0)
			totals += Vector4(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),Performance.get_monitor(Performance.TIME_PROCESS)*1000,Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000)
		if t>=3:
			break
		prev = now
		await get_tree().process_frame
	times.sort()
	var avg := totals/times.size()
	print("BENCH %d %s fps %.2f ms %.2f p95 %.2f p99 %.2f draws %.0f tris %.0f process %.2f physics %.2f hp %d" % [lap,label,1000.0*times.size()/times.reduce(func(a,b):return a+b),times[times.size()/2],times[int(times.size()*0.95)],times[int(times.size()*0.99)],avg.x,avg.y,avg.z,avg.w,actor.current_hp])

