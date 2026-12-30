extends Node

var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func wait_frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await wait_frames(30)
	var hud := main.get_node("Hud") as HudController
	var widget := hud._squad_widget
	var root := hud.get_node("Root") as Control
	check(root.get_node_or_null("ExpeditionLabel") == null and root.get_node_or_null("HpLabel") == null, "Old raid banner and duplicated health removed")
	check(widget._card_nodes[0].card.visible and widget._card_nodes[0].portrait.texture != null and not widget._card_nodes[1].card.visible, "Base portrait and health bar")
	check("Управляющий" in widget._card_nodes[0].card.tooltip_text or str(hud.player.resident_data.resident_name) in widget._card_nodes[0].card.tooltip_text, "Hover reveals character name")
	await wait_frames(5)
	_check_minimal_hud(hud, widget)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/hud_base_preview.png"))
	var roster: Array[ResidentData] = []
	for resident in get_tree().get_nodes_in_group("residents"):
		if resident.can_join_expedition() and roster.size() < 2:
			roster.append(resident.data)
	EconomyManager.add_resource("fuel", 30)
	var destination: Dictionary = ExpeditionManager.get_floor_destinations()[0]
	check(ExpeditionManager.start_destination(str(destination.floor_number), roster, true, false), "Enter numbered expedition with three characters")
	for i in range(35):
		await get_tree().physics_frame
	await wait_frames(5)
	var mgr := ExpeditionManager.squad_manager
	check(mgr.members.size() == 3, "Three characters")
	for i in range(3):
		var card: Dictionary = widget._card_nodes[i]
		check(card.card.visible and card.portrait.texture != null and card.preview.own_world_3d, "Independent portrait " + str(i))
		check(card.actor == mgr.members[i] and card.hp.value == mgr.members[i].current_hp, "Portrait identity and health " + str(i))
	if DisplayServer.get_name() != "headless":
		var card: Control = widget._card_nodes[1].card
		var hover := InputEventMouseMotion.new()
		hover.position = card.get_global_rect().get_center()
		hover.global_position = hover.position
		get_viewport().push_input(hover, true)
		await wait_frames(2)
		check(get_viewport().gui_get_hovered_control() == card, "Portrait receives mouse hover")
		var click := InputEventMouseButton.new()
		click.position = hover.position
		click.global_position = hover.position
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		get_viewport().push_input(click, true)
		click.pressed = false
		get_viewport().push_input(click, true)
	else:
		mgr.select_leader(1)
	await wait_frames(3)
	check(hud.player == mgr.members[1], "Leader binding switches")
	EconomyManager.add_resource("ammo", 2)
	check(_live_ammo(hud), "Ammo label updates on pickup")
	check(EconomyManager.try_spend({"ammo": 1}), "Spend ammo")
	check(_live_ammo(hud), "Ammo label updates on spend")
	mgr.members[1].current_hp = 42
	await wait_frames(3)
	check(widget._card_nodes[1].hp.value == 42, "Health bar updates")
	await wait_frames(5)
	_check_minimal_hud(hud, widget)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/hud_raid_preview.png"))
		for i in range(3):
			var image: Image = widget._card_nodes[i].preview.get_texture().get_image()
			check(image != null and not image.is_empty() and image.get_pixel(66, 78) != image.get_pixel(0, 0), "Real portrait rendered " + str(i))
		get_window().size = Vector2i(800, 600)
		await wait_frames(10)
		_check_minimal_hud(hud, widget)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/hud_800_preview.png"))
	ExpeditionManager.evacuate()
	await wait_frames(8)
	check(widget._card_nodes[0].card.visible and not widget._card_nodes[1].card.visible, "Return restores single portrait")
	print("HUD RESULT: ", failures)
	get_tree().quit(failures)

func _check_minimal_hud(hud: HudController, widget: SquadHudWidget) -> void:
	var root := hud.get_node("Root") as Control
	for removed in ["DayPlate", "ResourcesPlate", "ContamPlate", "Messages", "ExpeditionLabel", "HpLabel"]:
		check(root.get_node_or_null(removed) == null, "No permanent HUD: " + removed)
	var ammo: Control = hud.ammo_lbl.get_parent()
	var rect := ammo.get_global_rect()
	check(ammo.is_visible_in_tree() and _live_ammo(hud), "Only live equipped ammunition and state shown")
	check(not rect.intersects(widget.get_global_rect()) and rect.end.y <= root.size.y and rect.end.x <= root.size.x, "Ammo fits clear of portraits")
	var pack := root.get_node("BackpackOverlay")
	check(not pack.modal.visible and pack.get_child_count() == 1, "Backpack has no persistent button")

func _live_ammo(hud: HudController) -> bool:
	var gun := Armory.weapon(hud.player)
	var lines := hud.ammo_lbl.text.split("\n")
	if gun.is_empty():
		return lines.size() >= 2 and lines[0] == "Без оружия" and lines[1] == "Патроны  %d" % EconomyManager.get_amount("ammo")
	var stats: Dictionary = gun.stats
	var stock := EconomyManager.get_amount("ammo") if stats.ammo == "ammo" else int(Armory.ammo.get(stats.ammo, 0))
	var loaded := mini(stock, stats.capacity - gun.used)
	return lines.size() >= 2 and lines[0] == "%s  %d/%d" % [stats.calibre, loaded, stock]
