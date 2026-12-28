extends Node
# Real scene, fixed numbered floor. Render-only probe, no changes to game rules.
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func capture(rig: IsoCameraRig, zoom: float, label: String) -> void:
	rig.camera.size = zoom
	rig._target_zoom_size = zoom
	await frames(6)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image.save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/polyhaven_" + label + ".png")) != OK:
		failures += 1
	print("CAPTURE ", label, " zoom=", zoom)

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().quit(1)
		return
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	EconomyManager.add_resource("fuel",30)
	if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false):
		get_tree().quit(1)
		return
	await frames(35)
	var sector := ExpeditionManager.active_sector
	while sector.nav_region.is_baking():
		await get_tree().process_frame
	var actor := ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	var rig := get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	actor.set_physics_process(false)
	actor.flashlight.hide()
	var grid = sector.lighting
	var fixtures := {}
	for fixture in get_tree().get_nodes_in_group("raid_lamps"):
		if fixture.kind in ["chandelier","tube","alarm"] and not fixtures.has(fixture.kind):
			fixtures[fixture.kind] = fixture
	for kind in ["chandelier","tube","alarm"]:
		if not fixtures.has(kind):
			print("Missing lamp type: ",kind)
			failures += 1
			continue
		var lamp = fixtures[kind]
		var breaker = grid.sectors[lamp.room]
		breaker.set_power(kind != "alarm")
		lamp.change("normal")
		actor.global_position = lamp.global_position - Vector3.UP * 2.35
		rig.global_position = actor.global_position
		await frames(100)
		await capture(rig, 14.0, kind + "_normal")
		if kind == "chandelier":
			await capture(rig, 10.0, "warm_close")
			await capture(rig, 36.0, "warm_far")
			breaker.set_power(false)
			await frames(25)
			await capture(rig, 14.0, "dark")
			actor.flashlight.show()
			await capture(rig, 14.0, "flashlight")
			actor.flashlight.hide()
		print("LAMP ",kind," glow=",lamp.glow," tint=",lamp.tint)
	print("POLYHAVEN VISUAL RESULT ", failures)
	get_tree().quit(failures)
