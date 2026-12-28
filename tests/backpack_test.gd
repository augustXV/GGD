extends Node

var failures := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func wait_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await wait_frames(25)
	var overlay := main.get_node("Hud/Root/BackpackOverlay")
	check(not overlay.modal.visible and overlay.get_child_count() == 1, "Backpack hidden on base")
	var destination: Dictionary = ExpeditionManager.get_floor_destinations()[0]
	EconomyManager.add_resource("fuel", 30)
	check(ExpeditionManager.start_destination(str(destination.floor_number), [], true, false), "Begin real solo raid")
	for i in 15:
		await get_tree().physics_frame
	check(ExpeditionManager.cargo_capacity == ExpeditionManager.capacity_for(1), "Existing solo capacity")
	var capacity := ExpeditionManager.cargo_capacity
	var field_ammo := EconomyManager.get_amount("ammo")
	check(ExpeditionManager.collect_supplies({"food":2,"fuel":2,"parts":1,"ammo":1}), "Collect mixed supplies")
	check(EconomyManager.get_amount("ammo") >= field_ammo and not ExpeditionManager.carried_supplies.has("ammo"), "Operational ammo remains separate")
	check(ExpeditionManager.collect_base_module("filter"), "Pick up module")
	check(BaseEventManager.collect_item("valve"), "Collect mission item")
	ExpeditionManager._rescue_load = 5
	ExpeditionManager.pocket_load = 1
	var cells := 0
	for entry: Dictionary in ExpeditionManager.backpack_entries():
		cells += int(entry.cells)
	check(cells == 19 and cells == ExpeditionManager.carried_weight(), "Grid matches food/fuel/parts/module/quest/reserved footprints")
	# The above reservations intentionally exceed solo capacity by one to test match, not clipping.
	ExpeditionManager._rescue_load = 0
	ExpeditionManager.pocket_load = 0
	check(ExpeditionManager.collect_supplies({"parts":capacity-ExpeditionManager.carried_weight()}), "Fill remaining cells")
	check(not ExpeditionManager.collect_supplies({"parts":1}), "Reject overflow without losing loot")
	check(ExpeditionManager.carried_weight() == capacity, "Exact capacity")
	_press(KEY_I)
	await wait_frames(4)
	check(overlay.modal.visible and get_tree().paused and overlay.grid.get_child_count() == capacity, "Real grid modal shows all cells")
	check(overlay.grid.get_global_rect().end.x <= get_viewport().get_visible_rect().size.x, "Grid fits viewport")
	var actor := ExpeditionManager.squad_manager.get_active_leader()
	var before := ExpeditionManager.carried_weight()
	overlay.grid.get_child(0).pressed.emit()
	check(not overlay.drop.disabled and overlay.grid.get_child(0).button_pressed, "Selecting a real cell highlights and enables action")
	overlay.drop.pressed.emit()
	check(ExpeditionManager.carried_weight() == before-1, "Dropping selected cell frees one slot")
	var cache := _cache()
	check(is_instance_valid(cache), "Dropped item exists in world")
	if is_instance_valid(cache):
		cache.interact(actor)
		cache.interact(actor)
		check(ExpeditionManager.carried_weight() == before, "Re-pick exactly once")
	await wait_frames(2)
	for pair in [["module", "filter", 5], ["request", "valve", 1]]:
		check(ExpeditionManager.drop_backpack_item(pair[0], pair[1], actor), "Drop " + pair[0])
		check(ExpeditionManager.carried_weight() == before-int(pair[2]), "Correct freed footprint")
		cache = _cache()
		if is_instance_valid(cache):
			cache.interact(actor)
		await wait_frames(2)
		check(ExpeditionManager.carried_weight() == before, "Recover " + pair[0])
	check(not ExpeditionManager.drop_backpack_item("resource","invalid",actor), "Reject bogus item")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/backpack_preview.png"))
		get_window().size = Vector2i(800,600)
		await wait_frames(10)
		check(overlay.grid.get_global_rect().end.x <= get_viewport().get_visible_rect().size.x and overlay.drop.get_global_rect().end.y <= get_viewport().get_visible_rect().size.y, "Small window grid and controls fit")
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/backpack_800_preview.png"))
	_press(KEY_ESCAPE)
	check(not get_tree().paused and not overlay.modal.visible, "Close resumes gameplay")
	var food := EconomyManager.get_amount("food")
	var modules_before := int(EconomyManager.module_stock.get("filter", 0))
	var requests_before := int(BaseEventManager.request_stock.get("valve", 0))
	ExpeditionManager.evacuate()
	await wait_frames(5)
	check(not overlay.modal.visible and ExpeditionManager.backpack_entries().is_empty(), "Return clears grid")
	check(EconomyManager.get_amount("food") == mini(food+2, EconomyManager.get_storage_cap()), "Supplies credited once")
	check(int(EconomyManager.module_stock.get("filter", 0)) == modules_before+1, "Module credited once")
	check(int(BaseEventManager.request_stock.get("valve",0)) == requests_before+1, "Mission item returns")
	var roster: Array[ResidentData] = []
	for resident in get_tree().get_nodes_in_group("residents"):
		if resident.can_join_expedition() and roster.size() < 2:
			roster.append(resident.data)
	EconomyManager.add_resource("fuel", 30)
	var next: Dictionary = ExpeditionManager.get_floor_destinations()[0]
	check(roster.size() == 2 and ExpeditionManager.start_destination(str(next.floor_number), roster, true, false), "Three-person expedition")
	for i in 15:
		await get_tree().physics_frame
	check(ExpeditionManager.capacity_for(3) == ExpeditionManager.cargo_capacity, "Three-person capacity")
	var large_capacity := ExpeditionManager.cargo_capacity
	check(ExpeditionManager.collect_supplies({"fuel":3,"parts":large_capacity-6}), "Full team backpack")
	_press(KEY_I)
	await wait_frames(5)
	check(overlay.modal.visible and overlay.grid.get_child_count() == large_capacity, "Larger grid uses team capacity")
	check(overlay.drop.get_global_rect().end.y <= get_viewport().get_visible_rect().size.y, "Larger grid controls fit")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/backpack_full_preview.png"))
	_press(KEY_I)
	ExpeditionManager.evacuate()
	await wait_frames(5)
	check(not get_tree().paused and not overlay.modal.visible and ExpeditionManager.backpack_entries().is_empty(), "Second return clears inventory")
	print("BACKPACK RESULT: ", failures)
	get_tree().quit(failures)

func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	get_viewport().push_input(event)
	event.pressed = false
	get_viewport().push_input(event)

func _cache() -> Node3D:
	for node in get_tree().get_nodes_in_group("field_supplies"):
		if node.get_script().resource_path.ends_with("backpack_drop.gd") and not node.is_queued_for_deletion():
			return node
	return null
