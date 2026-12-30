extends "res://scripts/dev_greenhouse.gd"
var failures := 0

func _ready() -> void:
	super._ready()
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func frames(count: int) -> void:
	for i in count:
		await get_tree().physics_frame

func wait_sector() -> bool:
	var sector := ExpeditionManager.active_sector
	if not is_instance_valid(sector):
		return false
	var deadline := Time.get_ticks_msec() + 25000
	while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count() == 0:
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	await frames(10)
	return true

func signature(sector: ExpeditionSector) -> String:
	var data := sector.generator._placed_rooms.map(func(r): return [r.room_id, r.position, r.rotation_steps, r.get_meta("room_style", "")])
	return str(data)

func move_player(player: PlayerController) -> bool:
	var start := player.global_position
	for action in ["move_forward","move_right","move_left","move_backward"]:
		Input.action_press(action)
		await frames(24)
		Input.action_release(action)
		if Vector2(player.global_position.x-start.x,player.global_position.z-start.z).length() > .2:
			return true
	return false

func exit_raid() -> void:
	var sector := ExpeditionManager.active_sector
	var actor := ExpeditionManager.squad_manager.members[0]
	var parent := ExpeditionManager._return_parent
	var point := ExpeditionManager._return_position
	var interactor := sector._entry_room.get_node_or_null("ElevatorExit")
	check(interactor is ExpeditionExit, "real lift interaction")
	if not interactor is ExpeditionExit:
		return
	var lift := interactor as ExpeditionExit
	actor.global_position = sector.get_exit_position()
	actor.velocity = Vector3.ZERO
	await frames(5)
	var remaining := 1200 - (Time.get_ticks_msec()-lift._spawn_time_msec)
	if remaining > 0:
		await get_tree().create_timer(float(remaining)/1000.0+.05).timeout
	lift.interact(actor)
	if ExpeditionManager.is_expedition_active:
		lift.interact(actor)
	await frames(8)
	check(not ExpeditionManager.is_expedition_active and not is_instance_valid(ExpeditionManager.active_sector), "lift returns to base")
	check(is_instance_valid(actor) and actor.get_parent() == parent and actor.global_position.distance_to(point) < 1.5, "warden restored")
	check(get_tree().get_nodes_in_group("iso_camera").size() == 1, "one camera after evacuation")

func _test() -> void:
	while roster == null or roster.item_count == 0 or status.text.is_empty():
		await get_tree().process_frame
	check(get_tree().paused and biome.get_item_text(biome.selected) == "GREENHOUSE" and profile.get_item_text(profile.selected) == "deep" and int(seed_number.value) == 78533, "F6 Greenhouse preset")
	var snapshot := ""
	var original_env := get_viewport().get_camera_3d().environment
	var gpu := DisplayServer.get_name() != "headless"
	for lap in 3:
		if lap == 2:
			seed_number.value = 54001
		check(await rebuild(), "create #%d" % lap)
		if not await wait_sector():
			check(false, "navigation readiness")
			get_tree().quit(1)
			return
		var sector := ExpeditionManager.active_sector
		var metrics := sector.generator.build_metrics
		check(ExpeditionManager.current_biome == "GREENHOUSE", "real GREENHOUSE")
		check(metrics.planner == "rust", "real Rust planner")
		check(status.text.contains("rust"), "backend shown in DEV")
		var current := signature(sector)
		if lap == 0:
			snapshot = current
		check(current == snapshot if lap < 2 else current != snapshot, "seed layout #%d" % lap)
		var actor := ExpeditionManager.squad_manager.members[0]
		check(sector.is_ancestor_of(actor) and not actor.is_input_locked, "warden in generated world")
		check(await move_player(actor), "actual WASD input moves warden")
		if lap == 0:
			var grid = sector.lighting
			var panel: TechPanel = grid.sectors[sector._landmark]
			var powered: bool = sector._landmark.is_lit
			actor.global_position = sector._landmark.to_global(Vector3(21,0.12,19))
			actor.velocity = Vector3.ZERO
			grid.switch(panel,true,false)
			await get_tree().create_timer(0.75).timeout
			var camera := get_viewport().get_camera_3d()
			var base := original_env if original_env else camera.get_world_3d().environment
			var env := camera.environment
			check(env != null and env != base and env.ambient_light_energy > base.ambient_light_energy, "powered greenhouse has local camera fill")
			if gpu:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/greenhouse-user-probe/greenhouse_playable.png"))
			grid.switch(panel,false,false)
			await get_tree().create_timer(0.75).timeout
			check(env != null and is_equal_approx(env.ambient_light_energy,base.ambient_light_energy) and is_equal_approx(env.adjustment_contrast,base.adjustment_contrast), "no greenhouse fill without power")
			grid.switch(panel,powered,false)
		if lap == 2:
			await exit_raid()
		_set_open(true)
	for i in biome.item_count:
		if biome.get_item_text(i) == "RESIDENTIAL":
			biome.select(i)
			break
	check(await rebuild(), "reset into ordinary biome")
	if await wait_sector():
		check(ExpeditionManager.current_biome == "RESIDENTIAL" and ExpeditionManager.active_sector.generator.build_metrics.planner == "gdscript", "ordinary planner unchanged")
		check(await move_player(ExpeditionManager.squad_manager.members[0]), "ordinary controls")
		check(get_viewport().get_camera_3d().environment == original_env, "ordinary camera environment restored")
		await exit_raid()
	else:
		check(false, "ordinary navigation")
	get_tree().quit(1 if failures else 0)
