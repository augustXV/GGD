extends Node

const LIGHTING := preload("res://scripts/expedition/raid_lighting.gd")
const LAMP := preload("res://scripts/expedition/raid_lamp.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok:
		failures += 1

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func snapshot(grid: LIGHTING, lamps: Array, actor: Node3D, fixture: LAMP, camera: Camera3D) -> String:
	# lit() deliberately performs its original on-demand refresh and physics rays.
	var lit := [grid.lit(actor.global_position),grid.lit(actor.global_position+Vector3.RIGHT*2.0),grid.lit(fixture.global_position-Vector3.UP*2.0)]
	var aimed := grid.aimed(camera,camera.unproject_position(fixture.global_position))
	var values := []
	for lamp: LAMP in lamps:
		var glass_visible := is_instance_valid(lamp.glass) and lamp.glass.visible
		var material_id := lamp.glass.material_override.get_instance_id() if is_instance_valid(lamp.glass) and lamp.glass.material_override else 0
		values.append([lamp.key,lamp.state,lamp.fed,lamp.start_at,lamp.glow,glass_visible,material_id])
	var slots := []
	for light: OmniLight3D in grid.pool:
		var lamp_key := ""
		for lamp: LAMP in grid.assigned:
			if grid.assigned[lamp]==light:
				lamp_key = lamp.key
				break
		slots.append([lamp_key,light.visible,light.global_position if light.visible else Vector3.ZERO,light.light_energy if light.visible else 0.0,light.omni_range if light.visible else 0.0,light.light_color if light.visible else Color.BLACK,light.shadow_enabled,light.omni_shadow_mode])
	return var_to_str([values,slots,lit,aimed.key if aimed!=null else "",grid.click_after,grid.starter.global_position,grid.hum.global_position]).sha256_text()

func reset_grid(grid: LIGHTING, initial: Array, memory: Dictionary, actor: Node3D, at: Vector3) -> void:
	grid.clock = 10.0
	grid.timer = 0.0
	grid.refresh_left = 0.0
	grid.surge = false
	grid.last_focus = Vector3.INF
	grid.nearby.clear()
	grid.assigned.clear()
	for light in grid.pool:
		light.hide()
	actor.global_position = at
	grid.listener = at
	grid.changes.clear()
	grid.changes.merge(memory)
	grid.click_after = INF
	for row in initial:
		var lamp: LAMP = row[0]
		lamp.state = row[1]
		lamp.fed = row[2]
		lamp.start_at = row[3]
		lamp.glow = 0.0
		lamp.refresh(grid.clock,false)
	grid.click_after = 0.0
	grid.starter.stop()
	grid.hum.stop()
	grid.starter.global_position = grid.global_position
	grid.hum.global_position = grid.global_position
	grid.invalidate_lamp_schedule()
	GameManager.current_phase = GameManager.Phase.DAY

func replay(grid: LIGHTING, lamps: Array, actor: Node3D, fixture: LAMP, camera: Camera3D, at: Vector3) -> Dictionary:
	var panel: TechPanel = grid.sectors[fixture.room]
	var hashes := []
	var images: Array[Image] = []
	grid.lamp_profile_reset()
	for i in 96:
		match i:
			8: grid.switch(panel,false,false)
			12: grid.switch(panel,true,true)
			20: GameManager.current_phase = GameManager.Phase.SIREN
			30: GameManager.current_phase = GameManager.Phase.SAMOSBOR
			42: fixture.change("broken")
			45: fixture.change("empty")
			48: fixture.change("normal")
			56: fixture.change("blink")
			60: GameManager.current_phase = GameManager.Phase.DAY
			65: fixture.change("dim")
			68: grid.switch(panel,false,true)
			72: grid.switch(panel,true,true)
			80: fixture.change("normal")
			86: actor.global_position = at+Vector3(10,0,10)
			92: actor.global_position = at
		grid._process(0.075)
		hashes.append(snapshot(grid,lamps,actor,fixture,camera))
		if DisplayServer.get_name()!="headless" and i in [6,36,75]:
			camera.size = 4.0 if i==6 else (14.0 if i==36 else 36.0)
			SURFACE.update_wall_fade(actor.global_position,camera.global_basis.z)
			for j in 8:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			images.append(get_viewport().get_texture().get_image())
	return {"hashes":hashes,"images":images,"profile":grid.lamp_profile.duplicate(),"ram_mib":Performance.get_monitor(Performance.MEMORY_STATIC)/1048576.0,"vram_mib":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0}

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	EconomyManager.add_resource("fuel",30)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false,54320),"Start seeded real expedition")
	if failures>0:
		get_tree().quit(failures)
		return
	await frames(35)
	var sector := ExpeditionManager.active_sector
	while sector.nav_region.is_baking():
		await get_tree().process_frame
	var grid: LIGHTING = sector.lighting
	var actor := ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	var lamps := get_tree().get_nodes_in_group("raid_lamps")
	var initial := []
	var fixture: LAMP
	for lamp: LAMP in lamps:
		initial.append([lamp,lamp.state,lamp.fed,lamp.start_at])
		if fixture==null and lamp.kind=="tube" and lamp.working() and lamp.fed:
			fixture = lamp
	check(fixture!=null and grid.pool.size()==14,"Working tube and unchanged 14-slot pool")
	if failures>0:
		get_tree().quit(failures)
		return
	var at := fixture.global_position-Vector3.UP*2.35
	actor.global_position = at
	await frames(60)
	get_tree().paused = true
	var camera := get_viewport().get_camera_3d()
	camera.global_position = at+Vector3(10,12,10)
	camera.look_at(at)
	camera.size = 14.0
	var memory := grid.changes.duplicate(true)
	grid.profile_lamps = true
	grid.full_refresh = true
	reset_grid(grid,initial,memory,actor,at)
	var a := await replay(grid,lamps,actor,fixture,camera,at)
	grid.full_refresh = false
	camera.size = 14.0
	reset_grid(grid,initial,memory,actor,at)
	var b := await replay(grid,lamps,actor,fixture,camera,at)
	var diffs := []
	for i in a.hashes.size():
		if a.hashes[i]!=b.hashes[i]:
			diffs.append(i)
	check(diffs.is_empty(),"96 exact snapshots: every lamp state/glow/material/visibility, AI lit/aimed, pooled light/slot/shadow and audio click position/timing; differing ticks "+str(diffs))
	print("LIGHT_EQ_PROFILE A ",a.profile," B ",b.profile)
	print("LIGHT_EQ_MEMORY A ",a.ram_mib,"/",a.vram_mib," B ",b.ram_mib,"/",b.vram_mib)
	check(b.profile.calls<a.profile.calls,"Fewer redundant refresh calls")
	if DisplayServer.get_name()!="headless":
		for i in a.images.size():
			var metrics: Dictionary = a.images[i].compute_image_metrics(b.images[i],false)
			print("LIGHT_IMAGE ",i," ",metrics)
			check(metrics.peak_snr>=45.0 and metrics.mean<0.4,"Equivalent frozen camera frame "+str(i))
			if "--capture-light-frames" in OS.get_cmdline_user_args() and not OS.get_environment("GGD_TEST_ARTIFACTS").is_empty():
				var path := OS.get_environment("GGD_TEST_ARTIFACTS").path_join(str(i))
				a.images[i].save_png(path+"_a.png")
				b.images[i].save_png(path+"_b.png")

	var pos := at+Vector3(0.45,2.25,0.65)
	var added := grid._add(fixture.room,pos,"tube")
	added.state = "blink"
	added.fed = true
	added.start_at = grid.clock+0.15
	grid._process(0.075)
	check(grid.fixtures[fixture.room].has(added) and grid._timed_lamps.has(added),"Added fixture enters timed schedule")
	added.queue_free()
	await get_tree().process_frame
	grid._process(0.075)
	check(not is_instance_valid(added) and grid.fixtures[fixture.room].all(func(lamp):return is_instance_valid(lamp)) and grid._timed_lamps.all(func(lamp):return is_instance_valid(lamp)),"Removed fixture no stale references in schedule or circuit")
	get_tree().paused = false
	GameManager.current_phase = GameManager.Phase.DAY
	ExpeditionManager.evacuate()
	await frames(12)
	check(ExpeditionManager.active_sector==null,"Floor unload")
	print("LIGHT REFRESH RESULT: ",failures)
	get_tree().quit(failures)
