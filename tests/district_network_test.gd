extends Node

var failures := 0
func check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ", message)
	if not ok:
		failures += 1

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(18)
	ExpeditionManager.community_ids()
	var world: Dictionary = ExpeditionManager.communities
	var network = GameManager.district
	network.ensure(world)
	check(network.connected.size() == 3, "Home and two neighbors connected")
	var one: String = network.connected[1]
	var two: String = network.connected[2]
	var outside: String = ""
	for id: String in world:
		if not network.connected.has(id):
			outside = id
			break
	check(not outside.is_empty(), "Unconnected block exists")
	var floor := get_tree().get_first_node_in_group("building_floors") as BuildingFloor
	check(is_instance_valid(floor), "Home floor receives district state")
	var health := floor.get_system_value("pipes")
	network.trigger_fault("pump", world)
	check(not network.raw_supply("home", "water") and network.supply("home", "water") and network.raw_supply(outside, "water"), "Only consumers of failed pump affected; reserve gives delay")
	network.tick(2, world)
	check(floor.is_system_failed("pipes") and floor.get_system_value("pipes") == health and not bool(world[one].utilities.water) and not bool(world[two].utilities.water), "Local integrity unchanged, shared water stops")
	network.tick(2, world)
	check(network.last_day == 2 and int(network.water_reserve.home) == 0, "Same cycle not applied twice")
	var report: String = network.diagnose_home("pipes")
	var number: String = network.sites.pump.floor_number
	check(not number.is_empty() and report.contains(number) and network.discover("pump") == number, "Diagnosis reveals exactly one numbered pump floor")
	EconomyManager.add_resource("fuel", 20)
	check(ExpeditionManager.start_destination(number, [], true, false), "Visit numbered district repair site")
	await frames(8)
	var sector := ExpeditionManager.active_sector
	check(is_instance_valid(sector) and sector.floor_memory.get("network_site", "") == "pump", "Actual site linked to floor memory")
	var posts := get_tree().get_nodes_in_group("district_posts")
	check(posts.size() == 3, "Three physical engineering posts")
	var leader := ExpeditionManager.squad_manager.get_active_leader()
	var start := Time.get_ticks_msec()
	while sector.nav_region.is_baking() or NavigationServer3D.map_get_closest_point(sector.nav_region.get_navigation_map(), sector.get_entry_position()).distance_to(sector.get_entry_position()) > 5:
		if Time.get_ticks_msec() - start > 15000: break
		OS.delay_msec(20)
		await frames(1)
	var unreachable := 0
	for node in posts:
		var path := NavigationServer3D.map_get_path(sector.nav_region.get_navigation_map(), sector.get_entry_position(), node.global_position, true)
		if path.size() < 2 or path[-1].distance_to(node.global_position) > 2.5: unreachable += 1
	check(unreachable == 0, "Engineer posts reachable from lift")
	ExpeditionManager.collect_supplies({"parts": 3})
	check(not network.repair_site("pump", leader), "Cannot repair unisolated section")
	for post in posts:
		if post.mode == "isolate":
			post.interact(leader)
	for post in posts:
		if post.mode == "repair":
			post.interact(leader)
	check(network.site_live("pump") and network.supply("home", "water") and world[one].utilities.water and world[two].utilities.water, "Physical repair restores all linked consumers")
	ExpeditionManager.evacuate()
	await frames(5)
	network.tick(3, world)
	network.trigger_fault("substation", world)
	check(not network.site_live("pump") and not network.site_live("relay") and network.supply("home", "water"), "Power failure cascades; stored water gives delay")
	network.tick(4, world)
	check(not network.home_system_available("power") and not network.home_system_available("pipes") and not network.home_system_available("mail"), "Dependent power, water, mail fail")
	check(network.reserve_power() and network.home_system_available("power") and not network.site_live("pump"), "Local reserve does not power the district")
	check(not network.reserve_power(), "Reserve charged once")
	network.diagnose_home("power")
	EconomyManager.add_resource("food", 6)
	world[one].stock.parts = 8
	check(network.ask_repair("substation", one) and network.site_live("pump") and network.home_system_available("mail"), "Neighbor repairs actual cause")
	network.set_heat_transit(false, world)
	check(network.supply("home", "heat") and not network.supply(one, "heat") and not network.supply(two, "heat") and network.supply(outside, "heat"), "Heat transit affects linked neighbors only")
	network.set_heat_transit(true, world)
	network.redirect_water(two, world)
	check(not network.raw_supply("home", "water") and network.raw_supply(two, "water"), "Diversion changes actual consumers")
	network.redirect_water("", world)
	check(network.raw_supply("home", "water"), "Restored routing")
	var stock: int = world[one].stock.parts
	check(not network.ask_repair("substation", one) and world[one].stock.parts == stock, "Repair does not repeat")
	print("DISTRICT NETWORK TEST: ", failures, " failures")
	get_tree().quit(1 if failures > 0 else 0)
