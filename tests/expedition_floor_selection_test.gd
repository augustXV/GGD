extends Node

var _failures: int = 0

func _ready() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	print("PASS: " if condition else "FAIL: ", label)
	if not condition:
		_failures += 1

func _run() -> void:
	GameManager.current_floor_id = "54321"
	await _check_menu_layouts()
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in range(20):
		await get_tree().physics_frame
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var elevator := main.find_child("ElevatorEntry", true, false) as ElevatorEntry
	var overlay := get_tree().get_first_node_in_group("expedition_overlay") as ExpeditionOverlay
	var destinations: Array[Dictionary] = ExpeditionManager.get_floor_destinations()
	_check(destinations.size() == 4 and destinations == ExpeditionManager.get_floor_destinations(), "Four stable numbered floors")
	var seen: Dictionary = {}
	var marked: int = 0
	var ordinary_index: int = -1
	var special_index: int = -1
	for i in range(destinations.size()):
		var d: Dictionary = destinations[i]
		_check(str(d.floor_number).is_valid_int() and d.floor_number != GameManager.current_floor_id and not seen.has(d.floor_number), "Distinct destination, never the base")
		seen[d.floor_number] = true
		if d.marked:
			marked += 1
			special_index = i
		else:
			ordinary_index = i
	_check(marked == 1 and normal_indices_ok(ordinary_index, special_index), "One specially marked floor")
	if elevator == null or overlay == null or not normal_indices_ok(ordinary_index, special_index):
		get_tree().quit(1)
		return
	var before: int = EconomyManager.get_amount("fuel")
	_check(not ExpeditionManager.start_destination(GameManager.current_floor_id) and EconomyManager.get_amount("fuel") == before, "Invalid floor cannot spend fuel")
	_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, [], false, false) and EconomyManager.get_amount("fuel") == before, "Empty explicit squad cannot spend fuel")
	var absent: Array[ResidentData] = [ResidentData.new()]
	_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, absent, true, false) and EconomyManager.get_amount("fuel") == before, "Missing squad member cannot spend fuel")
	var resident := get_tree().get_first_node_in_group("residents") as ResidentController
	if resident != null:
		var busy: Array[ResidentData] = [resident.data]
		resident.set_on_expedition(true)
		_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, busy, true, false) and EconomyManager.get_amount("fuel") == before, "Busy squad member cannot spend fuel")
		resident.set_on_expedition(false)
		resident.set_rest_requested(true)
		_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, busy, true, false) and EconomyManager.get_amount("fuel") == before, "Resting resident cannot be dispatched")
		resident.set_rest_requested(false)
		var saved_fatigue: int = resident.fatigue
		resident.fatigue = 100
		_check(not ExpeditionManager.start_destination(destinations[ordinary_index].floor_number, busy, true, false) and EconomyManager.get_amount("fuel") == before, "Exhausted resident cannot be dispatched")
		resident.fatigue = saved_fatigue
	EconomyManager.try_spend({"fuel": before})
	elevator.interact(player)
	await get_tree().process_frame
	_check(overlay.panel.visible and overlay.profiles_box.get_child_count() == 4, "Actual elevator opens numbered choices")
	for node in overlay.profiles_box.get_children():
		_check((node as Button).disabled, "Cannot leave without fuel")
	overlay.close()
	EconomyManager.add_resource("fuel", before)
	elevator.interact(player)
	await get_tree().process_frame
	await get_tree().process_frame
	var viewport_rect: Rect2 = get_viewport().get_visible_rect()
	_check(viewport_rect.encloses(overlay.panel.get_global_rect()), "Elevator panel fits viewport")
	_check(get_viewport().gui_get_focus_owner() is Button, "Elevator gives button keyboard focus")
	if OS.get_cmdline_user_args().has("visual"):
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/expedition_floor_menu.png"))
		get_tree().quit(0 if _failures == 0 else 1)
		return
	for i in range(destinations.size()):
		var btn := overlay.profiles_box.get_child(i) as Button
		_check(btn.text.contains(destinations[i].floor_number) and not btn.text.contains("shallow") and not btn.text.contains("deep") and not btn.text.contains("Мелкий") and not btn.text.contains("Глубокий"), "Button contains concrete floor number")
	var chosen: Dictionary = destinations[ordinary_index]
	var button := overlay.profiles_box.get_child(ordinary_index) as Button
	button.pressed.emit()
	_check(ExpeditionManager.is_expedition_active and not overlay.panel.visible, "Pressing floor button launches selected expedition")
	_check(ExpeditionManager.current_destination == chosen.floor_number and ExpeditionManager.active_sector.floor_display_name == chosen.title, "Selected floor number propagated into raid")
	_check(EconomyManager.get_amount("fuel") == before - int(chosen.cost.fuel), "Shown cost equals charged cost")
	_check(GameManager.current_floor_id == "54321", "Base ID retained during raid")
	var signature: Array[String] = _layout_signature()
	ExpeditionManager.collect_supplies({"food": 1})
	var food: int = EconomyManager.get_amount("food")
	await _finish_raid()
	_check(ExpeditionManager.last_destination == chosen.floor_number and ExpeditionManager.current_destination.is_empty(), "Returned destination recorded, active destination cleared")
	_check(EconomyManager.get_amount("food") >= food, "Cargo deposited after return")
	_check(player.get_floor_index() == 0, "Player back in base")

	_check(ExpeditionManager.start_destination(chosen.floor_number, [], true, false), "Revisit same numbered floor")
	_check(_layout_signature() == signature, "Same floor and cycle preserve procedural layout")
	await _finish_raid()

	# Actual WardenBoard launch chooses a floor instead of bypassing the elevator menu.
	var warden := get_tree().get_first_node_in_group("warden_overlay") as WardenOverlay
	warden.open()
	warden.squad_roster.clear()
	warden.warden_check.button_pressed = true
	warden.launch_btn.pressed.emit()
	_check(overlay.panel.visible and not ExpeditionManager.is_expedition_active and not overlay._auto_fill_roster, "WardenBoard launches floor selector with explicit squad")
	var special: Dictionary = destinations[special_index]
	(overlay.profiles_box.get_child(special_index) as Button).pressed.emit()
	_check(ExpeditionManager.is_expedition_active and ExpeditionManager.current_destination == special.floor_number, "Marked numbered floor launches")
	_check(ExpeditionManager.squad_manager.members.size() == 1, "Explicit solo squad preserved")
	_check(int(ExpeditionManager.active_sector.generation_stats.get("marked_extra_enemies", 0)) > 0, "Marked floor has additional danger")
	var rich_loot: bool = false
	for node: Node in ExpeditionManager.active_sector.find_children("*", "LootContainer", true, false):
		var loot := node as LootContainer
		if int(loot.loot_items.get("fuel", 0)) >= 2 and int(loot.loot_items.get("meds", 0)) > 0:
			rich_loot = true
	_check(rich_loot, "Marked floor contains higher-value loot")
	await _finish_raid()
	overlay.open_secret()
	_check(overlay.profiles_box.get_child_count() == 1 and overlay.panel.visible, "Secret service vent remains a separate option")
	var fuel: int = EconomyManager.get_amount("fuel")
	(overlay.profiles_box.get_child(0) as Button).pressed.emit()
	_check(ExpeditionManager.is_expedition_active and ExpeditionManager.current_profile == "secret" and EconomyManager.get_amount("fuel") == fuel, "Secret trip still free and launches")
	if ExpeditionManager.is_expedition_active:
		var item: String = str(BaseEventManager.CATALOG.ITEMS.keys()[0])
		var stock_before: int = int(BaseEventManager.request_stock.get(item, 0))
		_check(BaseEventManager.collect_item(item) and BaseEventManager.carried_items.has(item), "Specific loot can be collected during secret raid")
		for i in range(8):
			await get_tree().physics_frame
		while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
			await get_tree().process_frame
		ExpeditionManager.abort_expedition()
		_check(BaseEventManager.carried_items.is_empty() and int(BaseEventManager.request_stock.get(item, 0)) == stock_before, "Abort loses undelivered request items immediately")
	var original_number := GameManager.current_floor_id
	var marked_bath := false
	for base in range(51000,51064):
		GameManager.current_floor_id = str(base)
		var archives := 0
		var baths := 0
		for dest in ExpeditionManager.get_floor_destinations().slice(0,4):
			var bath: bool = dest.biome_id=="BETONVOROT_BIOME"
			archives += int(dest.has_archive)
			baths += int(bath)
			if bath and dest.has_archive:
				_failures += 1
			if bath and dest.marked:
				marked_bath = true
		if archives!=1 or baths!=1:
			_failures += 1
		if marked_bath:
			break
	GameManager.current_floor_id = original_number
	_check(marked_bath,"Marked bath keeps the archive on a different destination")
	print("FLOOR SELECTION RESULT: ", _failures, " failures")
	get_tree().quit(0 if _failures == 0 else 1)

func _check_menu_layouts() -> void:
	for size: Vector2i in [Vector2i(1152, 648), Vector2i(1536, 864)]:
		var viewport := SubViewport.new()
		viewport.size = size
		get_tree().root.add_child(viewport)
		var sample := load("res://scenes/ui/expedition_overlay.tscn").instantiate() as ExpeditionOverlay
		viewport.add_child(sample)
		sample.open_elevator()
		await get_tree().process_frame
		await get_tree().process_frame
		var fits: bool = true
		var bounds := Rect2(Vector2.ZERO, Vector2(size))
		for node: Node in sample.find_children("*", "Control", true, false):
			var control := node as Control
			if control.is_visible_in_tree() and not bounds.encloses(control.get_global_rect()):
				fits = false
		_check(fits, "All visible elevator controls fit %s" % str(size))
		_check(viewport.gui_get_focus_owner() is Button, "Keyboard focus at %s" % str(size))
		viewport.free()

func _layout_signature() -> Array[String]:
	var layout: Array[String] = []
	for room: ModularRoom in ExpeditionManager.active_sector._get_all_modular_rooms():
		layout.append("%s:%s:%d" % [room.room_id, room.position, room.rotation_steps])
	layout.sort()
	return layout

func normal_indices_ok(ordinary_index: int, special_index: int) -> bool:
	return ordinary_index >= 0 and special_index >= 0

func _finish_raid() -> void:
	if not ExpeditionManager.is_expedition_active:
		return
	for i in range(8):
		await get_tree().physics_frame
	while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
		await get_tree().process_frame
	ExpeditionManager.evacuate()
	await get_tree().process_frame