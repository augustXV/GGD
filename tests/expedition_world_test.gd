extends Node

const PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, name: String) -> void:
	print("PASS: " if ok else "FAIL: ", name)
	if not ok:
		failures += 1

func wait_frames(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame

func wait_nav() -> void:
	await wait_frames(10)
	while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
		await get_tree().process_frame
	await wait_frames(5)

func signature(sector: ExpeditionSector) -> Array[String]:
	var result: Array[String] = []
	for room: ModularRoom in sector._get_all_modular_rooms():
		result.append("%s:%s:%s:%s" % [room.room_id, str(room.occupied_cells), room.rotation_steps, room.get_meta("room_style", "entry")])
	result.sort()
	return result

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await wait_frames(20)
	var manager := ExpeditionManager
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var destinations := manager.get_floor_destinations()
	var types: Dictionary = {}
	var ordinary: Dictionary = {}
	var marked: Dictionary = {}
	for d: Dictionary in destinations:
		types[d.biome_id] = true
		if d.marked:
			marked = d
		elif ordinary.is_empty() or d.biome_id == "OCCUPIED":
			ordinary = d
	check(types.size() == 4, "Each starting destination has distinct actual biome")
	EconomyManager.add_resource("fuel", 30)
	check(manager.start_destination(str(ordinary.floor_number), [], true, false), "Start real numbered expedition")
	await wait_nav()
	var sector := manager.active_sector
	check(sector.generation_stats.cells_count >= 21 and sector.generation_stats.cells_count <= 35 and ExpeditionGenerator.CELL_SIZE == 42.0, "Original grid and area range retained")
	check(sector.get_entry_position().distance_to(sector.global_position) < 30.0 and player.global_position.distance_to(sector.get_entry_position()) < 4.0, "Expedition really starts at remote sector")
	check(sector.generation_stats.room_styles.size() >= 3, "Varied functional interiors on a single floor")
	var rooms := sector._get_non_entry_rooms()
	var nav_map := sector.nav_region.get_navigation_map()
	var nav_start := Time.get_ticks_msec()
	while NavigationServer3D.map_get_closest_point(nav_map, sector.get_entry_position()).distance_to(sector.get_entry_position()) > 10.0 and Time.get_ticks_msec() - nav_start < 6000:
		OS.delay_msec(20)
		await get_tree().physics_frame
	var reachable := 0
	for room: ModularRoom in rooms:
		var goal := sector._get_room_spawn_point(room)
		var points := NavigationServer3D.map_get_path(nav_map, sector.get_entry_position(), goal, true)
		if points.size() >= 2 and points[points.size()-1].distance_to(goal) < 5.0:
			reachable += 1
	check(reachable == rooms.size(), "Every module accessible through navigation (%d/%d)" % [reachable, rooms.size()])
	check(int(sector.generation_stats.exit_routes) == rooms.size(), "Every section has a lift direction sign")
	var old_signature := signature(sector)
	var loot: LootContainer
	for node in sector.find_children("*", "LootContainer", true, false):
		if node.has_meta("sector_crate") and not node.is_looted:
			loot = node
			break
	check(loot != null, "Loot containers exist")
	if loot == null:
		get_tree().quit(1)
		return
	var loot_position := loot.global_position
	check(manager.cargo_capacity == 18, "Solo has limited cargo")
	check(not manager.collect_supplies({"fuel": 20}) and manager.carried_weight() == 0, "Excess cargo refused without loss")
	var original_pos := player.global_position
	player.global_position = loot.global_position+Vector3(0,-0.52,1.6)
	player._set_current_interactable(loot)
	var action := main.find_child("InteractionPrompt",true,false) as Button
	check(action!=null and action.visible and action.text.contains("Открыть"),"HUD displays open button")
	if action!=null:
		action.pressed.emit()
	check(loot.is_looted and manager.carried_weight()==0,"Opening a crate does not transfer cargo")
	player.set_physics_process(false)
	var left := 0
	for drop in loot.get_parent().get_children():
		if not drop.has_meta("crate_drop"):
			continue
		if drop.item.kind=="resource" and drop.item.id in ["meds","ammo"]:
			left += 1
			continue
		var approach: Vector3 = drop.global_basis.z * signf(drop.position.z - loot.position.z)
		player.global_position = drop.global_position + approach * 0.65
		player.visual_pivot.look_at(player.visual_pivot.global_position - approach)
		await wait_frames(4)
		player._refresh_interaction()
		check(player._current_target == drop and action.visible, "Physical drop offers interaction")
		action.pressed.emit()
		var weight := manager.carried_weight()
		drop.interact(player)
		check(manager.carried_weight()==weight,"Drop accepted only once")
	player.set_physics_process(true)
	player.global_position = original_pos
	check(manager.carried_weight()>0,"Picking up loot transfers cargo")
	var count := manager.carried_weight()
	loot.interact(player)
	check(manager.carried_weight() == count, "Cannot take same container twice")
	var pressure_before := manager.field_pressure
	for i in range(3):
		GameManager.emit_noise(player.global_position, 18.0)
	check(manager.field_pressure > pressure_before and manager.field_pressure >= 3, "Decisions and noise raise threat")
	await wait_frames(90)
	check(GameManager.current_phase == GameManager.Phase.DAY and manager.field_pressure == 3, "Waiting alone does not raise pressure or start timer")
	var trade: Node
	var clue: Node
	for node in get_tree().get_nodes_in_group("field_encounters"):
		if node.kind == "trade" and trade == null:
			trade = node
		if node.kind == "clue" and clue == null:
			clue = node
	if trade != null and manager.collect_supplies({"parts": 2}):
		var trust := int(manager.faction_relations.get(trade.faction, 0))
		trade.interact(player)
		check(trade.resolved and int(manager.faction_relations.get(trade.faction, 0)) > trust, "Trade consumes field cargo and changes reputation")
	else:
		check(false, "Faction trade available on occupied/residential block")
	if DisplayServer.get_name() != "headless":
		var display_room := rooms[0]
		for room: ModularRoom in rooms:
			if str(room.get_meta("room_style", "")) == "apartments":
				display_room = room
				break
		player.global_position = display_room.to_global(Vector3(12, 0.35, -7))
		await wait_frames(45)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/expedition_new_room.png"))
	manager.evacuate()
	await wait_frames(15)
	var next_day := GameManager.current_day + 1
	while posmod(int(ordinary.floor_number) + next_day, 3) != 0:
		next_day += 1
	GameManager.current_day = next_day
	GameManager.day_started.emit(next_day)
	EconomyManager.add_resource("fuel", 30)
	check(manager.start_destination(str(ordinary.floor_number), [], true, false), "Return after another cycle")
	await wait_nav()
	sector = manager.active_sector
	check(signature(sector) == old_signature, "Main geometry and room functions persist across cycles")
	check(not str(sector.generation_stats.altered_section).is_empty(), "Samozbor changes one section without replacing floor")
	var found_empty := false
	for node in sector.find_children("*", "LootContainer", true, false):
		if node.global_position.distance_to(loot_position) < 0.05:
			found_empty = node.is_looted
	check(found_empty, "Loot stays exhausted across different cycles")
	var restored := 0
	for drop in get_tree().get_nodes_in_group("field_supplies"):
		if drop.has_meta("crate_drop") and drop.global_position.distance_to(loot_position)<3:
			restored += 1
	check(restored==left,"Only unclaimed drops return")
	check(manager.get_floor_state(str(ordinary.floor_number)).visits == 2, "Visit history recorded")
	manager.evacuate()
	await wait_frames(15)
	EconomyManager.add_resource("fuel", 30)
	check(manager.start_destination(str(marked.floor_number), [], true, false), "Enter special numbered floor")
	await wait_nav()
	sector = manager.active_sector
	check(not str(sector.generation_stats.landmark).is_empty() and sector._landmark != null, "Special biome has physical landmark")
	check(sector.generation_stats.cells_count >= 21 and sector.generation_stats.cells_count <= 35, "Special floor preserves map area")
	var marker: Node
	for node in get_tree().get_nodes_in_group("field_encounters"):
		if node.kind == "clue" and not node.resolved:
			marker = node
			break
	check(marker != null, "Unique landmark has discoverable clue")
	if marker != null:
		marker.interact(player)
		check(marker.resolved and int(BaseEventManager.carried_items.get("memory_box", 0)) == 1, "Investigation clue becomes real mission cargo")
	if DisplayServer.get_name() != "headless":
		player.global_position = sector._landmark.to_global(Vector3(float(sector._landmark.grid_size.x - 1) * 21.0, 0.4, float(sector._landmark.grid_size.y - 1) * 21.0))
		await wait_frames(45)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/expedition_new_landmark.png"))
	manager.evacuate()
	await wait_frames(15)
	check(int(BaseEventManager.request_stock.get("memory_box", 0)) >= 1, "Clue delivered to base")
	check(manager.discovered_floors.is_empty(), "New numbers are not added arbitrarily")
	EconomyManager.add_resource("fuel", 30)
	check(manager.start_destination(str(ordinary.floor_number), [], true, false), "Separate rescue test begins")
	await wait_nav()
	sector = manager.active_sector
	var nav_start_rescue := Time.get_ticks_msec()
	while NavigationServer3D.map_get_closest_point(sector.nav_region.get_navigation_map(), sector.get_entry_position()).distance_to(sector.get_entry_position()) > 5.0 and Time.get_ticks_msec() - nav_start_rescue < 6000:
		OS.delay_msec(20)
		await get_tree().physics_frame
	var survivor: ResidentController
	for child in sector.get_children():
		if child is ResidentController and bool(child.get_meta("recruitable", false)):
			survivor = child
			break
	if survivor == null:
		var data := ResidentData.new()
		data.resident_name = "Test survivor"
		survivor = load("res://scenes/resident.tscn").instantiate() as ResidentController
		survivor.data = data
		survivor.set_meta("recruitable", true)
		survivor.set_meta("recruit_id", "test_survivor")
		survivor.set_meta("recruit_group", "test")
		sector.add_child(survivor)
	var entry := sector.get_exit_position()
	survivor.global_position = entry + Vector3(8, 0, 4)
	player.global_position = entry
	var initial := survivor.global_position.distance_to(entry)
	check(manager.accept_recruit(survivor) and manager.carried_weight() >= 5, "Rescue requires explicit acceptance and occupies capacity")
	for child in sector.get_children():
		if child is ResidentController and child != survivor and bool(child.get_meta("recruit_accepted", false)):
			child.global_position = survivor.global_position + Vector3(0, 0, 2.0)
	for step in range(40):
		await wait_frames(30)
		if manager.waiting_survivors() == 0:
			break
		OS.delay_msec(5)
	check(survivor.global_position.distance_to(entry) < initial - 1.0 and manager.waiting_survivors() == 0, "Accepted survivor follows squad to elevator")
	var recruit_id := str(survivor.get_meta("recruit_id"))
	manager.evacuate()
	await wait_frames(15)
	check(is_instance_valid(survivor) and not FloorLayout.get_floor_of(survivor) is ExpeditionSector and bool(manager.get_floor_state(str(ordinary.floor_number)).rescued.get(recruit_id, false)), "Survivor joins base and is not respawned")
	print("EXPEDITION WORLD RESULT: ", failures, " failures")
	get_tree().quit(failures)
