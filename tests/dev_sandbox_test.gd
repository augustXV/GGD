extends "res://scripts/dev_sandbox.gd"

var failures := 0

func _ready() -> void:
	super._ready()
	call_deferred("_test")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func _test() -> void:
	while roster == null or roster.item_count == 0:
		await get_tree().process_frame
	check(get_tree().paused, "settings pause simulation")
	check(roster.item_count >= 2, "real resident roster")
	if DisplayServer.get_name() != "headless" and "--gpu-proof" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://doc/dev-sandbox-panel-02.png"))
	roster.select(0, false)
	var snapshot := ""
	for lap in range(3):
		var start := Time.get_ticks_msec()
		check(await rebuild(), "create #%d" % lap)
		var sector := ExpeditionManager.active_sector
		if not is_instance_valid(sector):
			get_tree().quit(1)
			return
		while sector.nav_region.is_baking() or sector.nav_region.navigation_mesh.get_polygon_count() == 0:
			await get_tree().process_frame
		var layout := str(sector.generator._placed_rooms.map(func(r): return r.position))
		if lap == 0:
			snapshot = layout
		check(layout == snapshot, "same seed layout")
		check(ExpeditionManager.squad_manager.members.size() == 2, "chosen squad")
		check(ExpeditionManager.current_destination == "54320" and ExpeditionManager.current_biome == "RESIDENTIAL", "floor/biome")
		check(EconomyManager.get_amount("fuel") == 18, "resource preset minus normal cost")
		check(get_tree().get_nodes_in_group("iso_camera").size() == 1, "single world")
		check(not ExpeditionManager.squad_manager.members[0].is_input_locked, "player can move")
		print("SANDBOX_MS ", lap, " ", Time.get_ticks_msec()-start)
		if DisplayServer.get_name() != "headless" and lap == 2 and "--gpu-proof" in OS.get_cmdline_user_args():
			for i in range(60):
				await get_tree().physics_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://doc/dev-sandbox-proof-02.png"))
		_set_open(true)
	if "--gpu-proof" in OS.get_cmdline_user_args():
		get_tree().quit(1 if failures else 0)
		return
	seed_number.value = 87654
	biome.select(4)
	phase.select(1)
	seconds.value = 41
	day.value = 3
	check(await rebuild(), "different seed and phase")
	check(str(ExpeditionManager.active_sector.generator._placed_rooms.map(func(r): return r.position)) != snapshot, "different layout")
	check(GameManager.current_day == 3 and GameManager.current_phase == GameManager.Phase.SIREN and GameManager.seconds_left > 40 and ExpeditionManager.threat_level == 1, "phase/time uses world clock")
	for i in range(event.item_count):
		if event.get_item_text(i) == "leaking_pipes":
			event.select(i)
	phase.select(0)
	check(await rebuild(), "create with existing base event")
	check(BaseEventManager.active_events.any(func(e): return e.kind == "leaking_pipes"), "real event manager opened event")
	event.select(0)
	for i in range(biome.item_count):
		biome.select(i)
		check(await rebuild(), "biome " + biome.get_item_text(i))
	check(BaseEventManager.active_events.is_empty(), "previous event discarded")
	profile.select(1)
	warden.button_pressed = false
	check(await rebuild(), "deep profile without warden")
	check(ExpeditionManager.squad_manager.members.size() == 1, "resident-only squad")
	profile.select(2)
	phase.select(2)
	warden.button_pressed = true
	check(await rebuild(), "secret profile at Samosbor")
	check(GameManager.current_phase == GameManager.Phase.SAMOSBOR and ExpeditionManager.threat_level == 2, "Samosbor projected")
	check(ExpeditionManager.squad_manager != null and ExpeditionManager.squad_manager.members.size() == 2 and not GameManager.is_game_over, "Samosbor begins protected with real refuge")
	get_tree().quit(1 if failures else 0)
