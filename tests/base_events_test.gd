extends Node

var failures: int = 0
var main: Node
var player: PlayerController

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	main = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in range(30):
		await get_tree().physics_frame
	player = get_tree().get_first_node_in_group("player") as PlayerController
	var director := BaseEventManager
	_check(director.residents().size() >= 2, "Residents available")
	var id: int = director.open_event("sealed_door")
	var spec: Dictionary = director.CATALOG.EVENTS["sealed_door"]
	_check(id > 0 and director.get_event(id).clues.is_empty(), "Investigation begins without evidence")
	_check(not director.resolve_event(id, "seal"), "Cannot resolve before examining two clues")
	_inspect_all(id)
	_check(director.get_event(id).clues.size() == 2, "Inspected two physical clues")
	_check(not director.inspect_clue(id, 0), "No duplicate clue")
	var parts: int = EconomyManager.get_amount("parts")
	_check(director.resolve_event(id, "seal") and EconomyManager.get_amount("parts") == parts - 2, "Seal choice pays real materials")
	_check(director.get_event(id).is_empty() and director.open_event("sealed_door") == 0, "One-off incident cannot repeat")
	director.reset_run()
	var floor_node := director.base_floor()
	var before: float = floor_node.get_system_value("pipes")
	id = director.open_event("leaking_pipes")
	_check(floor_node.get_system_value("pipes") < before and director.get_event(id).remaining == 3, "Crisis damages actual pipes and lasts three cycles")
	var damage_after: float = floor_node.get_system_value("pipes")
	_next_day()
	_check(director.get_event(id).remaining == 2 and floor_node.get_system_value("pipes") < damage_after, "Unresolved leak persists and worsens")
	_next_day()
	_check(director.get_event(id).remaining == 1, "Second cycle persists")
	_next_day()
	_check(director.get_event(id).is_empty(), "Crisis expires with consequence")
	director.reset_run()
	EconomyManager.add_bundle({"fuel": 20, "food": 20, "parts": 20})
	id = director.open_event("party_order")
	var task: Dictionary = director.get_event(id)
	_check(not str(task.get("target_floor", "")).is_empty(), "Specific order has floor hint")
	var number: String = str(task.target_floor)
	_check(ExpeditionManager.start_destination(number, [], true, false), "Entered real numbered floor")
	var crate: LootContainer
	for node: Node in ExpeditionManager.active_sector.find_children("*", "LootContainer", true, false):
		if node.request_item_id == "sealed_report":
			crate = node as LootContainer
			break
	_check(crate != null, "Requested loot placed in actual destination")
	if crate != null:
		crate.interact(player)
		var before_pickup := player.global_position
		for drop in crate.get_parent().get_children():
			if drop.has_meta("crate_drop"):
				player.global_position = drop.global_position + Vector3.BACK * 0.6
				drop.interact(player)
		player.global_position = before_pickup
		_check(int(director.carried_items.get("sealed_report", 0)) == 1 and int(director.request_stock.get("sealed_report", 0)) == 0, "Found item is field cargo, not yet on base")
		crate.interact(player)
		_check(int(director.carried_items.get("sealed_report", 0)) == 1, "Cannot collect contract item twice")
	for i in range(15):
		await get_tree().physics_frame
	while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
		await get_tree().process_frame
	ExpeditionManager.evacuate()
	await get_tree().process_frame
	_check(int(director.request_stock.get("sealed_report", 0)) == 1 and director.carried_items.is_empty(), "Specific loot delivered only on evacuation")
	_check(director.return_count == 1 and not director.return_report.is_empty(), "Successful return has new base news")
	_inspect_all(id)
	var trust: int = director.party_trust
	var quota: int = EconomyManager.quota_progress
	_check(director.resolve_event(id, "submit") and int(director.request_stock.get("sealed_report", 0)) == 0, "Order consumes specific loot")
	_check(director.party_trust > trust and EconomyManager.quota_progress == quota, "Party trust rises while quota stays separate")
	var stored_container_count: int = director._looted_floor_containers.size()
	_check(ExpeditionManager.start_destination(number, [], true, false), "Revisit same floor within the cycle")
	var empty_crates: int = 0
	for node: Node in ExpeditionManager.active_sector.find_children("*", "LootContainer", true, false):
		if node.is_looted:
			empty_crates += 1
	_check(stored_container_count >= 1 and empty_crates >= 1, "Previously collected container remains empty")
	for i in range(12):
		await get_tree().physics_frame
	while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
		await get_tree().process_frame
	ExpeditionManager.evacuate()
	await get_tree().process_frame
	_check(director.return_count == 2, "Every successful return records distinct news")
	director.reset_run()
	var people := director.residents()
	var mentor: ResidentController = people[0]
	var student: ResidentController = people[1]
	mentor.learned_skills["technical"] = 2
	mentor.sanity = 80
	student.sanity = 80
	mentor.fatigue = 0
	student.fatigue = 0
	student.learned_skills.erase("technical")
	student.set_work_specialty("technical")
	mentor.last_work_day = -1
	student.last_work_day = -1
	_check(director.start_training(student), "Mentor assigned to skill training")
	_check(not mentor.can_join_expedition() and not student.can_join_expedition(), "Both occupied in training")
	_next_day()
	_check(director.is_training_busy(student), "Training takes a cycle")
	_next_day()
	_check(student.skill_level("technical") == 1 and not director.is_training_busy(student), "Training permanently transfers a skill")
	student.set_rest_requested(true)
	_check(not student.can_join_expedition(), "Rest blocks raid assignment")
	student.set_rest_requested(false)
	var observation: int = director.open_event("voices", student.get_instance_id())
	_inspect_all(observation)
	EconomyManager.add_resource("food", 2)
	_check(director.resolve_event(observation, "quarantine") and not director.restricted_reason(student).is_empty(), "Investigation can trigger two-cycle observation and block the resident")
	var quarantine: int = 0
	for event: Dictionary in director.active_events:
		if event.kind == "observation":
			quarantine = int(event.id)
	EconomyManager.add_resource("meds", 1)
	_check(quarantine > 0 and director.resolve_event(quarantine, "release") and director.restricted_reason(student).is_empty(), "Treat and release isolated resident")
	var visit: int = director.open_event("neighbor_trade")
	EconomyManager.add_bundle({"food": 10})
	var food: int = EconomyManager.get_amount("food")
	_check(director.resolve_event(visit, "trade") and EconomyManager.get_amount("food") == food - 3 and director.neighbor_trust > 50, "Trade consumes real food, raises neighbor trust")
	director.set_ration_policy("work")
	var pair: Array[ResidentController] = [mentor, student]
	mentor.set_work_specialty("none")
	mentor.hunger = 30
	student.hunger = 90
	director.order_rations(pair)
	_check(pair[0] == student, "Policy affects ration order")
	var warden := get_tree().get_first_node_in_group("warden_overlay") as WardenOverlay
	warden.open()
	warden._open_events()
	_check(warden.events_overlay.root.visible, "Events and politics reachable from actual warden board")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/base_events_ui.png"))
	warden.events_overlay._close()
	_check(warden.panel.visible, "Return to board works")
	print("BASE EVENTS RESULT: ", "OK" if failures == 0 else "FAIL", " (", failures, " failures)")
	get_tree().quit(failures)

func _inspect_all(id: int) -> void:
	for node: Node in get_tree().get_nodes_in_group("base_event_markers"):
		if int(node.event_id) == id:
			player.global_position = node.global_position + Vector3(0, 0.2, -0.5)
			node.interact(player)

func _next_day() -> void:
	_check(GameManager.finish_day(), "Manual day transition")
	GameManager._advance_phase()
	GameManager._advance_phase()

func _check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ", message)
	if not ok:
		failures += 1