extends Node
var failures := 0

func check(ok: bool, msg: String) -> void:
	print("PASS: " if ok else "FAIL: ", msg)
	if not ok: failures += 1

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n: await get_tree().physics_frame

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	ExpeditionManager.community_ids()
	var world: Dictionary = ExpeditionManager.communities
	var net = GameManager.district
	var social = GameManager.district_social
	net.ensure(world)
	social.ensure(world, net.connected)
	var a: Dictionary = world[net.connected[1]]
	var b: Dictionary = world[net.connected[2]]
	var relative: Dictionary = a.people[1]
	var kin: Dictionary = b.people[1]
	var relative_id: String = relative.id
	var kin_id: String = kin.id
	check(relative.links.get(kin_id, "") == "родня", "Personal kinship independent of wardens")
	var shared_number: String = a.floor_number
	var first_claim := ExpeditionManager._claim_on_number(a, shared_number)
	var second_claim := ExpeditionManager._claim_on_number(b, shared_number)
	check(not first_claim.is_empty() and second_claim.is_empty() and str(b.get("contested_with", "")) == str(a.id), "Competing trios cannot obtain the same shared cache twice")
	var pair: String = social._pair(a.id, b.id)
	net.set_heat_transit(false, world)
	social.tick(2, world, net)
	net.set_heat_transit(true, world)
	check(int(social.pair_relations[pair]) < 0 and relative.links.has(kin_id), "Disagreement does not break family link")
	EconomyManager.add_resource("food", 20)
	b.stock.food = 0
	b.crisis_days = 2
	b.help_requested = true
	var previous_food := EconomyManager.get_amount("food")
	check(social.help(b.id, "food", 5) and b.stock.food == 5 and EconomyManager.get_amount("food") == previous_food - 5 and int(b.help_debt) == -1 and not b.help_requested, "Aid costs stock once, debt and crisis relief are separate from quota")
	b.stock.food = 18
	a.stock.food = 0
	a.systems = 20
	social.tick(3, world, net)
	social.tick(4, world, net)
	check(a.help_requested and not social.assembly_pending, "Long deficit yields request; one crisis is not an assembly")
	for day: int in range(5, 11):
		social.tick(day, world, net)
	check(a.status == "abandoned" and social._living(a).is_empty() and not a.former_residents.is_empty(), "Without aid the block loses residents and retains traces")
	var found := false
	for person: Dictionary in b.people:
		if person.id == relative_id and person.links.has(kin_id):
			found = true
	check(found, "Same person moved to family, no replacement identity")
	EconomyManager.add_resource("food", 10)
	EconomyManager.add_resource("parts", 10)
	check(social.resettle(a.id) and a.status == "active" and social._living(a).size() >= 1, "Abandoned block can be reoccupied with paid supplies")
	var ids := {}
	var duplicate := false
	for c: Dictionary in world.values():
		for person: Dictionary in social._living(c):
			if ids.has(person.id): duplicate = true
			ids[person.id] = true
	check(not duplicate, "No duplicate residents after relocation")
	a.crisis_days = 2
	b.crisis_days = 2
	a.stock.food = 0
	b.stock.food = 0
	social.tick(11, world, net)
	check(social.assembly_pending and not social.assembly_done, "Only shared severe crisis offers optional assembly")
	EconomyManager.add_resource("food", 10)
	check(social.convene() and not social.convene(), "Assembly is voluntary and one-off")
	a.stock.food = 20
	b.stock.food = 20
	b.stock.parts = 10
	b.stock.fuel = 8
	b.trust = 30
	b.status = "active"
	var floor := get_tree().get_first_node_in_group("building_floors") as BuildingFloor
	floor.repair_system("power", 100)
	floor.repair_system("pipes", 100)
	floor.repair_system("ventilation", 100)
	net.redirect_water("", world)
	EconomyManager.add_resource("parts", 20)
	var parts := EconomyManager.get_amount("parts")
	check(social.sign_maintenance(b.id) and not social.sign_maintenance(b.id) and EconomyManager.get_amount("parts") == parts - 1, "Joint service contract debits once")
	check(GameManager.household_powered() and GameManager.daily_fuel_cost() == 0, "Working contracted household covers base heat")
	var station := ProductionStation.new()
	station.input_cost = {"fuel": 1}
	station.output_items = {"food": 5}
	floor.add_child(station)
	station.global_position = Vector3(0, 0, 2)
	check(station.effective_input_cost().is_empty(), "Working utilities replace emergency fuel for farm")
	var fuel := EconomyManager.get_amount("fuel")
	station.interact(null)
	check(station.pending and EconomyManager.get_amount("fuel") == fuel, "Farm shift queues without emergency fuel")
	station.complete_shift()
	check(not station.pending, "Paid shift resolves once")
	station.queue_free()
	net.trigger_fault("substation", world)
	check(not GameManager.household_powered() and GameManager.daily_fuel_cost() > 0, "External failure restores upkeep pressure")
	net.diagnose_home("power")
	EconomyManager.add_resource("food", 5)
	b.stock.parts = 10
	net.ask_repair("substation", b.id)
	var overlay := get_tree().get_first_node_in_group("warden_overlay") as WardenOverlay
	overlay.district_overlay.open(overlay.open)
	check(overlay.district_overlay.root.visible and overlay.district_overlay.list.get_child_count() > 5, "District UI renders known contracts and reports")
	if OS.get_cmdline_user_args().has("visual") and DisplayServer.get_name() != "headless":
		await frames(10)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/district_overlay_preview.png"))
		get_tree().quit(1 if failures > 0 else 0)
		return
	overlay.district_overlay.root.hide()
	var number := ""
	for d: Dictionary in ExpeditionManager.get_floor_destinations():
		if not d.get("marked", false) and not d.get("has_service", false):
			number = d.floor_number
			break
	EconomyManager.add_resource("fuel", 30)
	var initial_day := GameManager.current_day
	for count: int in [1, 2, 3]:
		var roster: Array[ResidentData] = []
		for resident: ResidentController in BaseEventManager.residents():
			if resident.can_join_expedition() and resident.data.roster_category == "base" and roster.size() < count - 1:
				roster.append(resident.data)
		check(roster.size() == count - 1 and ExpeditionManager.start_destination(number, roster, true, false), "Same floor raid team %d" % count)
		await frames(8)
		if not is_instance_valid(ExpeditionManager.squad_manager):
			continue
		check(ExpeditionManager.squad_manager.members.size() == count and ExpeditionManager.cargo_capacity == 18 + (count - 1) * 12, "Carrying capacity and available assistants %d" % count)
		if count == 3:
			var team := ExpeditionManager.squad_manager
			var lost: PlayerController = team.members[1]
			var lost_name: String = lost.resident_data.resident_name
			for resident: ResidentController in BaseEventManager.residents():
				resident.relationships[lost_name] = 5
			team._on_member_died(lost)
			ExpeditionManager.evacuate()
			await frames(3)
			check(BaseEventManager.return_report.contains(lost_name) and BaseEventManager.household_feedback.contains("пустое место"), "Actual raid loss creates household memory")
		else:
			ExpeditionManager.evacuate()
			await frames(3)
	check(GameManager.current_day == initial_day, "Free exploration does not advance day")
	GameManager._start_new_day()
	check(GameManager.current_day == initial_day + 1, "One explicit new day advances cycle once")
	print("DISTRICT SOCIAL TEST: ", failures, " failures")
	get_tree().quit(1 if failures > 0 else 0)
