extends Node

var failures := 0
var nav_revision := -1
var sound_origin := Vector3.INF

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func route_length(site: Node3D) -> float:
	await frames(4)
	var region: NavigationRegion3D = site.sector.nav_region
	var nav_map := region.get_navigation_map()
	var start_time := Time.get_ticks_msec()
	while region.is_baking() or site._rebake or NavigationServer3D.map_get_iteration_id(nav_map) == nav_revision or NavigationServer3D.map_get_closest_point(nav_map, site.global_position).distance_to(site.global_position) > 5:
		if Time.get_ticks_msec() - start_time > 10000:
			return INF
		OS.delay_msec(15)
		await frames(1)
	nav_revision = NavigationServer3D.map_get_iteration_id(nav_map)
	await frames(6)
	var start := site.to_global(Vector3(5, 0, 0))
	var finish := site.to_global(Vector3(15, 0, 0))
	var route := NavigationServer3D.map_get_path(region.get_navigation_map(), start, finish, true)
	if route.is_empty() or route[-1].distance_to(finish) > 2.0:
		return INF
	var length := 0.0
	for i in range(1, route.size()):
		length += route[i].distance_to(route[i-1])
	return length

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	var manager := ExpeditionManager
	var number := ""
	for floor_info in manager.get_floor_destinations():
		if floor_info.title.contains("Т-04"):
			number = floor_info.floor_number
	var roster: Array[ResidentData] = []
	for r in get_tree().get_nodes_in_group("residents"):
		if r.can_join_expedition() and r.data.can_carry_heavy and roster.size() < 2:
			roster.append(r.data)
	EconomyManager.add_resource("fuel", 30)
	check(manager.start_destination(number, roster, true, false), "Numbered floor with T-04")
	await frames(8)
	var sector := manager.active_sector
	var site := sector.service
	var team := manager.squad_manager
	var leader := team.get_active_leader()
	var mate := team.members[1]
	var guard := team.members[2]
	var ai := mate.get_node("SquadMateAI") as SquadMateAI
	var detour := await route_length(site)
	check(detour > 16.0 and detour < 40.0, "Walkable detour around closed gate %.2f" % detour)
	var circuit := site.circuit
	var s := site.state
	check(site.cargo != null and site.cargo.is_inside_tree(), "Motor exists in world")
	site.operate("feed", leader)
	var initial: float = s.water
	circuit.tick(4)
	check(s.water == initial, "No phantom drainage")
	site.panel.interact(leader)
	circuit.tick(1)
	leader.global_position = site.to_global(Vector3(7, 0.2, 1))
	var before := leader.contamination
	await frames(32)
	check(leader.contamination > before, "Spores reach the passage")
	check(circuit.spores() and s.water > 0 and s.water < initial and site.hum.playing, "Shared fan, pump, gradual flow")
	site.operate("damper", leader)
	check(not circuit.spores(), "Damper isolates spores")
	site.panel.interact(leader)
	var isolated := leader.contamination
	await frames(32)
	check(leader.contamination == isolated, "Closed branch stops exposure")
	var stopped: float = s.water
	circuit.tick(1)
	check(s.water == stopped, "Switch off stops pump")
	site.operate("drain", leader)
	circuit.tick(15)
	check(s.water <= 0.01 and is_equal_approx(s.collector, initial), "Mass conserved into collector")
	site.operate("patch", leader)
	check(s.leak and circuit.pressure() > 0, "No live steam repair")
	site.operate("heat", leader)
	site.operate("patch", leader)
	site.operate("heat", leader)
	check(not s.leak and circuit.pressure() == 4 and not circuit.blocked_reason().is_empty(), "Repair before thaw")
	circuit.tick(8)
	check(circuit.blocked_reason().is_empty(), "Thaw")
	leader.global_position = site.posts.drive.global_position + Vector3.RIGHT
	mate.global_position = site.posts.drive.global_position + Vector3.LEFT
	team.selected_mate = mate
	team.issue_command(SquadMateAI.Command.INTERACT)
	await frames(5)
	check(site._holding(), "Assigned operator keeps drive engaged")
	check(ai.hold_position.distance_to(site.posts.drive.global_position) < 2.6, "Operator stays at the local drive")
	team.issue_command(SquadMateAI.Command.FOLLOW)
	site.operate("gate", leader)
	check(not s.open and not site._holding(), "Recall prevents opening")
	site.hold_drive(mate)
	site.operate("gate", leader)
	check(s.open and site.gate.collision_layer == 0 and ai.current_command == SquadMateAI.Command.FOLLOW, "Open shortcut and release")
	site.operate("gate", leader)
	check(not s.open and site.gate.collision_layer == 1, "Isolate section")
	EconomyManager.add_module("mounting_kit")
	var kits := int(EconomyManager.module_stock.mounting_kit)
	nav_revision = NavigationServer3D.map_get_iteration_id(sector.nav_region.get_navigation_map())
	site.operate("drive", leader)
	site.operate("drive", leader)
	site.operate("gate", leader)
	check(s.open and int(EconomyManager.module_stock.mounting_kit) == kits - 1, "Solo clamp consumed once")
	var shortcut := await route_length(site)
	check(shortcut < 13.0, "Navigation uses restored shortcut %.2f" % shortcut)
	GameManager.noise_made.connect(func(point: Vector3, radius: float):
		if radius == 32.0:
			sound_origin = point)
	site.operate("speaker", leader)
	check(sound_origin == site.posts.speaker.global_position, "Noise from loudspeaker")
	leader.global_position = site.cargo.global_position + Vector3.RIGHT
	mate.global_position = site.cargo.global_position + Vector3.LEFT
	team.issue_command(SquadMateAI.Command.INTERACT)
	check(site.cargo.carrier_front == leader and site.cargo.carrier_rear == mate, "Two-person cargo")
	mate.take_damage(20)
	check(site.cargo.carrier_front == null and not leader.is_carrying_heavy, "Wound drops cargo")
	site.operate("stash", leader)
	check(s.stashed and not site.cargo.visible, "Hidden cargo")
	guard.take_damage(999)
	check(manager.stranded_wounded().has(guard), "Warn before abandoning")
	guard.global_position = mate.global_position
	check(ai.pickup_downed_mate(guard), "Pick up wounded")
	mate.global_position = sector.get_exit_position()
	check(manager.stranded_wounded().is_empty(), "Carrier at lift")
	var origin := manager._raid_origins.get(guard.get_instance_id()) as ResidentController
	var fatigue_before := origin.fatigue
	var trip_fatigue := 25 if BaseEventManager.has_room("gear") else 35
	var carried_gun := Armory.weapon(guard)
	manager.evacuate()
	check(manager.last_raid_report.contains(roster[1].resident_name), "Injury in report")
	check(guard.get_life_state()==PlayerController.LifeState.RESCUED and guard.current_hp==0 and not mate.is_carrying_heavy,"Real elevator records rescued state and releases carry")
	check(origin.fatigue==mini(100,fatigue_before+trip_fatigue+45) and carried_gun.lost=="","Existing injury cost applied once; rescued equipment retained")
	await frames(6)
	check(manager.start_destination(number, [roster[0]], true, false), "Revisit")
	await frames(6)
	sector = manager.active_sector
	site = sector.service
	team = manager.squad_manager
	leader = team.get_active_leader()
	mate = team.members[1]
	check(site.state.open and not site.state.leak and not site.state.damper and site.state.stashed and not site.cargo.visible, "Persistent repairs, shortcut and stash")
	site.operate("stash", leader)
	check(site.cargo.visible and not site.state.stashed, "Recover motor")
	var dropped := Vector3(13, 0.6, 3)
	site.cargo.position = dropped
	manager.evacuate()
	await frames(6)
	for person in get_tree().get_nodes_in_group("residents"):
		if person.data == roster[0]:
			person.fatigue = 0
	check(manager.start_destination(number, [roster[0]], true, false), "Return for dropped motor")
	sector = manager.active_sector
	site = sector.service
	team = manager.squad_manager
	leader = team.get_active_leader()
	mate = team.members[1]
	check(site.cargo.position.distance_to(dropped) < 0.1, "Unstashed motor stays where left")
	var refuge := sector._entry_room.to_global(site.REFUGE)
	leader.global_position = refuge
	mate.global_position = refuge + Vector3.RIGHT
	check(not site.protected(leader), "Open refuge unsafe")
	site.operate("seal", leader)
	check(site.protected(leader), "Sealed refuge safe")
	site.operate("wait", leader)
	check(GameManager.current_phase == GameManager.Phase.SIREN, "Voluntary cycle")
	GameManager._advance_phase()
	check(not GameManager.is_game_over and team.members.size() == 2, "Sealed squad survives")
	GameManager._advance_phase()
	site.operate("seal", leader)
	var motors := int(EconomyManager.module_stock.get("motor", 0))
	leader.global_position = sector.get_exit_position()
	mate.global_position = leader.global_position + Vector3.RIGHT
	site.cargo.global_position = leader.global_position
	site.cargo.pickup_duo(leader, mate)
	manager.evacuate()
	check(int(EconomyManager.module_stock.get("motor", 0)) == motors + 1 and s.delivered, "Motor delivered once")
	await frames(5)
	check(manager.start_destination(number, [], true, false), "Final visit")
	check(manager.active_sector.service.cargo == null, "No duplicate motor")
	manager.evacuate()
	await frames(6)
	var volunteer: ResidentData
	for r in get_tree().get_nodes_in_group("residents"):
		if r.can_join_expedition():
			volunteer = r.data
			break
	check(manager.start_destination(number, [volunteer], false, false), "One resident, warden at home")
	var lost_team := manager.squad_manager
	var lost_actor := lost_team.members[0]
	var lost_gun := Armory.weapon(lost_actor)
	# Synchronous HP listeners must not re-enter the same forced loss.
	lost_actor.hp_changed.connect(func(hp: int, _max_hp: int):
		if hp==0: lost_team._on_member_died(lost_actor))
	manager.active_sector.resolve_samosbor()
	check(not manager.is_expedition_active and not GameManager.is_game_over and manager.last_raid_report.contains(volunteer.resident_name), "Unsealed resident lost outside")
	check(lost_actor.get_life_state()==PlayerController.LifeState.DEAD and lost_actor.current_hp==0 and not lost_gun.lost.is_empty(),"Forced death marks status and loses existing equipment")
	var loss_report := manager.last_raid_report
	lost_team._on_member_died(lost_actor)
	check(manager.last_raid_report==loss_report and lost_team.members.is_empty(),"Repeated forced death cannot repeat loss/report")
	print("ENGINEERING RESULT: ", failures)
	get_tree().quit(failures)

