extends Node

const LIGHTING := preload("res://scripts/expedition/raid_lighting.gd")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	var vp := get_viewport().get_viewport_rid()
	if DisplayServer.get_name()!="headless":
		RenderingServer.viewport_set_measure_render_time(vp,true)
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	EconomyManager.add_resource("fuel",30)
	if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false,54320):
		get_tree().quit(1)
		return
	await frames(35)
	var sector := ExpeditionManager.active_sector
	while sector.nav_region.is_baking():
		await get_tree().process_frame
	var grid: LIGHTING = sector.lighting
	var actor := ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	var room: ModularRoom = sector.generator._placed_rooms[1]
	for candidate in sector._get_non_entry_rooms():
		if candidate.has_meta("flat_count"):
			room = candidate
			break
	actor.global_position = room.to_global(Vector3(0,0.2,0))
	await frames(60)
	get_tree().paused = true
	var camera := get_viewport().get_camera_3d()
	camera.size = 14.0
	# Pin the phase origin for repeatable A/B; all measured ticks are 75 ms.
	grid.clock = 10.0
	grid.timer = 0.0
	grid.refresh_left = 0.0
	grid.click_after = 0.0
	grid._process(0.075)
	grid.profile_lamps = true
	print("LIGHT_BENCH ",JSON.stringify({"gpu":RenderingServer.get_video_adapter_name(),"viewport":str(get_viewport().size),"fixtures":get_tree().get_nodes_in_group("raid_lamps").size(),"pool":grid.pool.size(),"seed":54320,"room":room.room_id,"zoom":camera.size}))
	# Same real scene, actor, camera and deterministic clock progression;
	# isolate the lighting update from moving AI and render thread variance.
	for lap in 3:
		for phase in ["steady","surge","restore"]:
			if phase=="restore":
				GameManager.current_phase = GameManager.Phase.DAY
				for panel: TechPanel in grid.circuits:
					grid.switch(panel,false,false)
					grid.switch(panel,true,true)
			else:
				GameManager.current_phase = GameManager.Phase.SAMOSBOR if phase=="surge" else GameManager.Phase.DAY
			# Restore initial time/phase is monotonic, rather than restart lamps between ticks.
			await sample(grid,phase,lap)
	get_tree().quit()

func sample(grid: LIGHTING, phase: String, lap: int) -> void:
	var start := Time.get_ticks_usec()
	var prev := start
	var tick := start
	var samples: Array[float] = []
	var sum := Vector4.ZERO
	var cpu := 0.0
	var gpu := 0.0
	var ram := 0.0
	var vram := 0.0
	var vp := get_viewport().get_viewport_rid()
	grid.lamp_profile_reset()
	while Time.get_ticks_usec()-start<1800000:
		var now := Time.get_ticks_usec()
		if now>=tick:
			grid._process(0.075)
			tick += 75000
		samples.append((now-prev)/1000.0)
		sum += Vector4(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),Performance.get_monitor(Performance.TIME_PROCESS)*1000,Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000)
		if DisplayServer.get_name()!="headless":
			cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp)
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		ram = maxf(ram,Performance.get_monitor(Performance.MEMORY_STATIC))
		vram = maxf(vram,Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
		prev = now
		await get_tree().process_frame
	samples.sort()
	var n := samples.size()
	print("LIGHT_SAMPLE ",JSON.stringify({"lap":lap,"phase":phase,"frames":n,"fps":1000.0*n/samples.reduce(func(a,b):return a+b),"p95_ms":samples[int(n*0.95)],"p99_ms":samples[int(n*0.99)],"draws":sum.x/n,"triangles":sum.y/n,"process_ms":sum.z/n,"physics_ms":sum.w/n,"render_cpu_ms":cpu/n,"render_gpu_ms":gpu/n,"ram_mib":ram/1048576.0,"vram_mib":vram/1048576.0,"lighting":grid.lamp_profile.duplicate()}))
