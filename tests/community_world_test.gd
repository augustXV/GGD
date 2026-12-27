extends Node

var fails := 0

func check(ok: bool, text: String) -> void:
	print("PASS: " if ok else "FAIL: ", text)
	if not ok:
		fails += 1

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	ExpeditionManager.reset_floor_memory()
	if not ExpeditionManager.has_method("community_ids"):
		check(false, "Community IDs available")
		get_tree().quit(1)
		return
	var ids: Array = ExpeditionManager.call("community_ids")
	check(ids.size() >= 4, "Existing four directions acquire distinct community records")
	var friendly := 0
	var neighbors: Array[Dictionary] = []
	var hostile_floor := ""
	for id in ids:
		var c: Dictionary = ExpeditionManager.call("get_community", id)
		if c.attitude == "friendly":
			friendly += 1
			neighbors.append(c)
			check(c.known and c.people.size() >= 3, "Friendly neighbor known and populated")
		elif c.attitude == "hostile":
			hostile_floor = c.floor_number
	check(friendly == 2, "Two known friendly neighbors")
	check(ExpeditionManager.get_floor_destinations().size() == 4, "Four initial destinations retained")
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	for c in neighbors:
		EconomyManager.add_resource("fuel", 30)
		check(ExpeditionManager.start_destination(c.floor_number, [], true, false), "Travel to " + str(c.id))
		await frames(12)
		await nav_ready()
		var post := find_post(c.id)
		check(post != null, "Physical community intercom")
		if post != null:
			check(reaches(post.global_position), "Navigation reaches the physical intercom")
			player.global_position = post.global_position + Vector3(0, 0, 1.5)
			post.interact(player)
			check(post.panel != null and c.visits == 1 and c.greeting.contains(c.leader), "Known leader introduces")
			var nav: RID = post.get_world_3d().navigation_map
			var revision := NavigationServer3D.map_get_iteration_id(nav)
			check(post.open_gate() and post.gate.collision_layer == 0, "Friendly admission opens physical barrier")
			for i in range(300):
				if NavigationServer3D.map_get_iteration_id(nav) != revision:
					break
				OS.delay_msec(10)
				await get_tree().physics_frame
			check(reaches(post.block.global_position), "Opened airlock links navigation to shelter")
			post._close()
			check(ExpeditionManager.active_sector._count_own_enemies() > 0, "Friendly block does not make outside safe")
		ExpeditionManager.evacuate()
		await frames(10)
		EconomyManager.add_resource("fuel", 30)
		check(ExpeditionManager.start_destination(c.floor_number, [], true, false), "Return to same neighbor")
		await frames(10)
		post = find_post(c.id)
		if post != null:
			player.global_position = post.global_position + Vector3(0, 0, 1.5)
			post.interact(player)
			check(c.visits == 2 and c.greeting.contains("снова"), "Neighbor recognizes repeat visit")
			post._close()
		ExpeditionManager.evacuate()
		await frames(10)
	EconomyManager.add_resource("fuel", 30)
	check(ExpeditionManager.start_destination(hostile_floor, [], true, false), "Travel to mixed floor")
	await frames(12)
	var neutral: Dictionary = {}
	var ruined: Dictionary = {}
	var hostile: Dictionary = {}
	for c in ExpeditionManager.get_floor_communities(hostile_floor):
		if c.status == "quarantine":
			neutral = c
		elif c.status == "ruined":
			ruined = c
		elif c.attitude == "hostile":
			hostile = c
	var neutral_post := find_post(str(neutral.id))
	var hostile_post := find_post(str(hostile.id))
	var survivor_post := find_post(str(ruined.id))
	check(neutral_post != null and hostile_post != null and survivor_post != null, "Several independent communities on one floor")
	await nav_ready()
	if neutral_post != null:
		check(reaches(neutral_post.global_position), "Quarantine hatch reachable from elevator")
		player.global_position = neutral_post.global_position + Vector3(0, 0, 1.5)
		neutral_post.interact(player)
		check(not neutral_post.open_gate() and neutral_post.gate.collision_layer != 0, "Quarantine refuses entry")
		ExpeditionManager.collect_supplies({"food": 2})
		var meds_before := int(neutral.stock.meds)
		check(neutral_post.trade() and int(neutral.stock.meds) == meds_before - 2 and neutral_post.gate.collision_layer != 0, "Trade through closed hatch")
		neutral_post._close()
	if hostile_post != null:
		check(not hostile_post.open_gate(), "Hostile guard refuses access")
	if survivor_post != null:
		check(reaches(survivor_post.global_position), "Survivor workshop accessible without entering hostile shelter")
		check(survivor_post.open_gate(), "Ruined shelter admits rescue")
		var survivors: Array[ResidentController] = []
		for child in ExpeditionManager.active_sector.get_children():
			if child is ResidentController and child.get_meta("community_id", "") == ruined.id:
				survivors.append(child)
		check(survivors.size() == 2, "Two persistent survivors")
		if not survivors.is_empty():
			check(ExpeditionManager.accept_recruit(survivors[0]), "Accept actual rescue group")
			for person in survivors:
				person.global_position = ExpeditionManager.active_sector.get_exit_position()
	ExpeditionManager.evacuate()
	await frames(12)
	check(ruined.rescued, "Rescue marks real transferred people")
	EconomyManager.add_resource("fuel", 30)
	check(ExpeditionManager.start_destination(hostile_floor, [], true, false), "Revisit ruined block")
	await frames(12)
	var returned := 0
	for node in ExpeditionManager.active_sector.get_children():
		if node is ResidentController and node.get_meta("community_id", "") == ruined.id:
			returned += 1
	check(returned == 0, "Saved people never respawn")
	ExpeditionManager.evacuate()
	await frames(12)
	# Stage 13: elapsed cycles once, even while the floor is not instantiated.
	var neighbor: Dictionary = neighbors[0]
	neighbor.stock.food = 3
	neighbor.stock.meds = 0
	neighbor.systems = 55
	var before_taken := int(ExpeditionManager.get_floor_state(neighbor.floor_number).get("neighbor_taken", 0))
	GameManager.current_day += 2
	ExpeditionManager.tick_communities(GameManager.current_day)
	check(int(neighbor.last_day) == GameManager.current_day and (neighbor.systems > 55 or int(neighbor.strain) > 0), "Autonomous shifts and shortage effects across two days")
	var progress := str(neighbor)
	ExpeditionManager.tick_communities(GameManager.current_day)
	check(str(neighbor) == progress, "Same day is idempotent")
	var memory := ExpeditionManager.get_floor_state(neighbor.floor_number)
	check(int(memory.get("neighbor_taken", 0)) > before_taken, "Offscreen trio claims actual shared crate")
	EconomyManager.add_resource("fuel", 30)
	check(ExpeditionManager.start_destination(neighbor.floor_number, [], true, false), "Return after unvisited cycles")
	await frames(12)
	var taken := 0
	for crate in ExpeditionManager.active_sector.find_children("*", "LootContainer", true, false):
		if crate.is_looted and BaseEventManager._looted_floor_containers.has(BaseEventManager._container_key(crate)):
			taken += 1
	check(taken > 0, "Neighbor-cleared containers still empty")
	check(int(neighbor.last_day) == GameManager.current_day, "Visiting cannot double-run daily simulation")
	ExpeditionManager.evacuate()
	await frames(12)
	# Stage 14: same real worker node leaves, returns; guest works at an actual post.
	neighbor.route_open = true
	neighbor.status = "active"
	neighbor.trust = 40
	neighbor.stock.parts = 25
	var base_floor: BuildingFloor = ExpeditionManager._building_manager._floors[0]
	var station := ProductionStation.new()
	station.output_items = {"parts": 2}
	station.display_name = "Test workshop post"
	base_floor.add_child(station)
	station.global_position = player.global_position + Vector3(3, 0, 0)
	var outbound: Dictionary = {}
	var inbound: Dictionary = {}
	for offer in ExpeditionManager.get_labor_offers(neighbor.id):
		if offer.direction == "outgoing" and outbound.is_empty():
			outbound = offer
		elif offer.direction == "incoming" and offer.available and offer.profession == "workshop" and inbound.is_empty():
			inbound = offer
	check(not outbound.is_empty() and not inbound.is_empty(), "Offers list real worker and vacant production post")
	if not outbound.is_empty() and not inbound.is_empty():
		var worker := instance_from_id(int(outbound.id)) as ResidentController
		check(ExpeditionManager.hire_worker(neighbor.id, outbound.id, "outgoing", 1, "resource"), "Send own resident")
		check(worker.on_expedition and worker.has_meta("neighbor_contract") and not worker.visible and not worker.can_join_expedition(), "Outbound worker physically absent and unavailable")
		EconomyManager.add_resource("parts", 20)
		var funds := EconomyManager.get_amount("parts")
		check(ExpeditionManager.hire_worker(neighbor.id, inbound.id, "incoming", 1, "resource"), "Invite foreign worker")
		var guest: ResidentController
		for node in get_tree().get_nodes_in_group("residents"):
			if node.get_meta("community_person_id", "") == inbound.id and node.get_meta("guest_worker", false):
				guest = node
				break
		check(is_instance_valid(guest) and guest.work_station != null and EconomyManager.get_amount("parts") == funds - 2, "Single actual guest claims post; one escrow charge")
		var contracts := ExpeditionManager.community_world.labor_contracts
		check(contracts.size() == 2 and not ExpeditionManager.hire_worker(neighbor.id, inbound.id, "incoming", 1), "No duplicate active contract")
		neighbor.route_open = false
		GameManager.current_day += 1
		ExpeditionManager.tick_communities(GameManager.current_day)
		check(worker.on_expedition and is_instance_valid(guest) and contracts.values().all(func(d: Dictionary) -> bool: return d.status == "delayed"), "Closed route delays both returns")
		neighbor.route_open = true
		GameManager.current_day += 1
		ExpeditionManager.tick_communities(GameManager.current_day)
		await frames(3)
		check(not worker.on_expedition and not is_instance_valid(guest) and contracts.values().all(func(d: Dictionary) -> bool: return d.status == "complete" and d.paid), "Contracts settle once, guest goes home")
		var now := EconomyManager.get_amount("parts")
		ExpeditionManager.tick_communities(GameManager.current_day)
		check(EconomyManager.get_amount("parts") == now, "Repeated tick cannot pay twice")
	# Neighborhood quota is due once per three actual cycles, not once per visit or day.
	neutral.quota = 100
	neutral.debt = 0
	neutral.stock.parts = 0
	var off_day: int = GameManager.current_day + 1
	if posmod(off_day, 3) == 0:
		ExpeditionManager.tick_communities(off_day)
		neutral.debt = 0
		off_day += 1
	GameManager.current_day = off_day
	ExpeditionManager.tick_communities(off_day)
	check(int(neutral.debt) == 0, "No quota charge on an ordinary cycle")
	var due_day: int = off_day + (3 - posmod(off_day, 3))
	GameManager.current_day = due_day
	ExpeditionManager.tick_communities(due_day)
	check(int(neutral.debt) > 0, "Quota charged on third cycle")
	print("COMMUNITY TEST: ", fails, " failures")
	get_tree().quit(1 if fails else 0)

func find_post(id: String) -> Node:
	for post in get_tree().get_nodes_in_group("community_posts"):
		if post.community_id == id:
			return post
	return null

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func nav_ready() -> void:
	var sector := ExpeditionManager.active_sector
	var map := sector.nav_region.get_navigation_map()
	var started := Time.get_ticks_msec()
	while sector.nav_region.is_baking() or NavigationServer3D.map_get_closest_point(map, sector.get_entry_position()).distance_to(sector.get_entry_position()) > 5.0:
		if Time.get_ticks_msec() - started > 10000:
			break
		OS.delay_msec(20)
		await get_tree().physics_frame
	await frames(5)

func reaches(goal: Vector3) -> bool:
	var sector := ExpeditionManager.active_sector
	var query := NavigationPathQueryParameters3D.new()
	query.map = sector.nav_region.get_navigation_map()
	query.start_position = sector.get_entry_position()
	query.target_position = goal
	query.path_search_max_polygons = ExpeditionSector.ROUTE_SEARCH_LIMIT
	var result := NavigationPathQueryResult3D.new()
	NavigationServer3D.query_path(query,result)
	var path := result.path
	return path.size() > 1 and path[-1].distance_to(goal) < 2.5
