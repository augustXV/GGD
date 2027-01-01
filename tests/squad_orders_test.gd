extends Node

var failures := 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for frame in range(20):
		await get_tree().physics_frame
	var warden := get_tree().get_first_node_in_group("player") as PlayerController
	var roster: Array[ResidentData] = []
	for resident in get_tree().get_nodes_in_group("residents"):
		if resident.can_join_expedition() and roster.size() < 3:
			roster.append(resident.data)
	var menu := get_tree().get_first_node_in_group("warden_overlay") as WardenOverlay
	menu.open()
	menu.warden_check.button_pressed = false
	for data in roster:
		menu.squad_checks[data].button_pressed = true
	check(menu.leader_choice.item_count == 3, "Select three residents without warden")
	menu.close()
	check(warden.is_in_group("player") and not ExpeditionManager.is_expedition_active, "Cancel keeps control")
	check(not ExpeditionManager.start_expedition("patrol", "DEFAULT", roster, true), "Reject fourth")
	check(not ExpeditionManager.start_expedition("patrol", "DEFAULT", [roster[0], roster[0]], false), "Reject duplicate")
	var returns := BaseEventManager.return_count
	for size in [1, 2]:
		check(ExpeditionManager.start_expedition("patrol", "DEFAULT", roster.slice(0, size - 1), true, "", "", false), "Patrol size %d" % size)
		check(ExpeditionManager.squad_manager.members.size() == size, "Exact roster")
		ExpeditionManager.evacuate()
		await get_tree().process_frame
	check(BaseEventManager.return_count == returns, "Patrol does not trigger expedition events")
	EconomyManager.add_bundle({"fuel": 20})
	var gate = get_tree().get_first_node_in_group("base_expansion_gates")
	gate.target_floor.damage_system("pipes", 10)
	gate.target_floor.repair_system("pipes", 10)
	EconomyManager.add_bundle({"parts": 20})
	check(gate.begin_expansion(), "Open after repair")
	gate._on_new_day(1)
	await get_tree().process_frame
	menu.open()
	menu.leader_choice.select(2)
	menu._launch_squad()
	var overlay := get_tree().get_first_node_in_group("expedition_overlay") as ExpeditionOverlay
	overlay._launch(ExpeditionManager.get_floor_destinations()[0].id)
	var mgr := ExpeditionManager.squad_manager
	check(mgr.leader_index == 2 and get_tree().get_first_node_in_group("player") == mgr.members[2] and warden.is_input_locked, "Real elevator leader and locked warden")
	ExpeditionManager.evacuate()
	await get_tree().process_frame
	check(get_tree().get_first_node_in_group("player") == warden and not warden.is_input_locked, "Control restored")
	check(get_tree().get_nodes_in_group("apartment_slots").size() == 8, "Wing survives return")
	check(ExpeditionManager.start_expedition("patrol", "DEFAULT", roster, false), "Patrol without warden")
	mgr = ExpeditionManager.squad_manager
	var guard := mgr.members[1]
	var scout := mgr.members[2]
	var ai := scout.get_node("SquadMateAI") as SquadMateAI
	mgr.selected_mate = guard
	mgr.issue_command(SquadMateAI.Command.GUARD)
	mgr.selected_mate = null
	var crates: Array[LootContainer] = []
	for i in range(2):
		var crate := LootContainer.new()
		main.add_child(crate)
		crate.global_position = scout.global_position + Vector3.RIGHT * i
		crate.loot_items = {"parts": 1}
		crates.append(crate)
	mgr.search_area()
	check(ai.interact_target in crates and guard.get_node("SquadMateAI").current_command == SquadMateAI.Command.GUARD, "Separate search and guard")
	mgr.select_leader(1)
	check(ai.interact_target in crates, "Other member keeps assignment")
	for frame in range(6):
		await get_tree().physics_frame
	check(not crates[0].is_looted and not crates[1].is_looted and ai.work_time>0, "Search occupies the assigned scout")
	for frame in range(130):
		if crates[0].is_looted and crates[1].is_looted: break
		await get_tree().physics_frame
	check(crates[0].is_looted and crates[1].is_looted and ExpeditionManager.carried_supplies.get("parts") == 2, "Area looted once")
	var cargo := get_tree().get_first_node_in_group("heavy_cargo") as HeavyCargo
	cargo.global_position = scout.global_position
	var can_carry := scout.resident_data.can_carry_heavy
	scout.resident_data.can_carry_heavy = true
	mgr.selected_mate = scout
	mgr.issue_command(SquadMateAI.Command.INTERACT)
	check(ai.interact_target == cargo, "Assign cargo to one carrier")
	for frame in range(65):
		if cargo.carrier_front==scout: break
		await get_tree().physics_frame
	check(cargo.carrier_front == scout, "Selected carrier picked up cargo")
	mgr.issue_command(SquadMateAI.Command.FOLLOW)
	check(cargo.carrier_front == null and not scout.is_carrying_heavy, "Recall drops cargo")
	scout.resident_data.can_carry_heavy = can_carry
	mgr.selected_mate = null
	# A free third member can take control without breaking the two-person carry.
	var duo := HeavyCargo.new()
	duo.carry_type = HeavyCargo.CarryType.DUO
	main.add_child(duo)
	var front := mgr.members[0]
	var front_can := front.resident_data.can_carry_heavy
	var rear_can := guard.resident_data.can_carry_heavy
	front.resident_data.can_carry_heavy = true
	guard.resident_data.can_carry_heavy = true
	mgr.select_leader(0)
	var start := front.global_position
	guard.global_position = start + Vector3(1.65, 0, 0)
	scout.global_position = start + Vector3(3.3, 0, 0)
	duo.global_position = start
	check(duo.pickup_duo(front, guard), "Two carriers lift cargo before switch")
	guard.get_node("SquadMateAI").set_command(SquadMateAI.Command.CARRY_DUO)
	mgr.select_leader(2)
	check(duo.carrier_front == front and duo.carrier_rear == guard and duo.freeze, "Free leader does not drop duo cargo")
	for frame in range(25):
		await get_tree().physics_frame
	check(duo.carrier_front == front and duo.carrier_rear == guard and front.is_carrying_heavy and guard.is_carrying_heavy, "Pair keeps cargo in AI control")
	mgr.select_leader(1)
	check(duo.carrier_front == guard and duo.carrier_rear == front, "Selecting rear carrier swaps pair roles without dropping")
	duo.drop_cargo()
	check(not front.is_carrying_heavy and not guard.is_carrying_heavy, "Explicit drop releases both carriers")
	duo.queue_free()
	front.resident_data.can_carry_heavy = front_can
	guard.resident_data.can_carry_heavy = rear_can
	mgr.select_leader(1)
	var panel := TechPanel.new()
	main.add_child(panel)
	panel.global_position = scout.global_position
	var mech := load("res://data/semyonich_data.tres") as ResidentData
	var electric := load("res://data/residents/vitya.tres") as ResidentData
	check(panel.repair_cost(electric) < panel.repair_cost(null), "Electrical specialty")
	var original := scout.resident_data
	scout.resident_data = mech
	panel.interact(scout)
	check(panel.diagnosed and not panel.is_activated and panel.repair_cost(null) == panel.repair_cost(electric), "Mechanical diagnosis")
	scout.resident_data = original
	ai.set_command(SquadMateAI.Command.INTERACT, panel.global_position, panel)
	mgr.issue_command(SquadMateAI.Command.FOLLOW)
	check(ai.interact_target == null, "Recall releases target")
	ai.set_command(SquadMateAI.Command.INTERACT, panel.global_position, panel)
	panel.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(ai.current_command == SquadMateAI.Command.FOLLOW, "Lost target releases order")
	ai.set_command(SquadMateAI.Command.INTERACT, crates[0].global_position, crates[0])
	ai.enter_downed()
	check(ai.interact_target == null, "Wound releases target")
	mgr.issue_command(SquadMateAI.Command.INTERACT)
	var rescue_count := 0
	for person in mgr.members:
		if person.get_node("SquadMateAI").interact_target == scout:
			rescue_count += 1
	check(rescue_count == 1 or ai.being_carried_by != null, "Single rescuer")
	var rescuer := front.get_node("SquadMateAI") as SquadMateAI
	var saved_pos := front.global_position
	var facing := guard.visual_pivot.rotation
	var lit := guard.flashlight.visible
	guard.visual_pivot.rotation = Vector3.ZERO
	guard.set_flashlight_enabled(true)
	front.global_position = guard.global_position + Vector3.FORWARD*2
	rescuer._dodge_cooldown = 0
	rescuer._flashlight_dodge_delay = 0
	rescuer._try_shift_anchor_from_flashlight(guard,0.12)
	check(rescuer._dodge_cooldown==0,"Ignore brief flashlight sweep")
	rescuer._try_shift_anchor_from_flashlight(guard,0.14)
	check(rescuer._dodge_cooldown>=0.7 and rescuer._dodge_cooldown<=1.5,"Random step duration under steady beam")
	var flank := rescuer._anchored_follow_pos
	var start_dodge := front.global_position
	var stable := true
	var senses := preload("res://scripts/npc/monster_senses.gd")
	var duration := rescuer._dodge_cooldown
	for i in floori(duration*60):
		front.global_position = start_dodge.lerp(flank,i/(duration*60))
		if not rescuer._compute_formation_slot_position(guard,1.0/60).is_equal_approx(flank):
			stable = false
	check(stable and not senses.beam_hits(front,guard,flank+Vector3.UP*1.2),"One uninterrupted target clears the flashlight cone")
	guard.set_flashlight_enabled(false)
	rescuer._clearing_beam = false
	var saved_velocity := guard.velocity
	guard.velocity = Vector3.ZERO
	front.global_position = guard.global_position + Vector3.FORWARD * 1.8
	rescuer._anchored_follow_pos = guard.global_position + Vector3.BACK * 2
	check(rescuer._compute_formation_slot_position(guard,1.0/60).is_equal_approx(front.global_position),"Stopped leader does not pull nearby follower through squad")
	guard.velocity = saved_velocity
	var angle := front.visual_pivot.rotation.y
	rescuer._reset_heading()
	for i in 90:
		rescuer._face_travel(Vector3.RIGHT*(0.05 if i%2==0 else -0.05),1.0/60)
	check(absf(angle_difference(angle,front.visual_pivot.rotation.y))<0.01,"Alternating avoidance cannot spin stationary ally")
	front.global_position = saved_pos
	guard.visual_pivot.rotation = facing
	guard.set_flashlight_enabled(lit)
	front.resident_data.can_carry_heavy = true
	var before := front.get_collision_exceptions()
	check(rescuer.pickup_downed_mate(scout),"Pick up wounded scout")
	ai._process_downed(0.01)
	check(scout.global_position.y - front.global_position.y > 1.0, "Wounded passenger rests at shoulder height")
	var push := rescuer._compute_squad_separation()
	front.visual_pivot.rotation.y += PI
	ai._process_downed(0.01)
	check(push.is_equal_approx(rescuer._compute_squad_separation()) and scout in front.get_collision_exceptions(),"Passenger does not steer or push carrier")
	rescuer.drop_carried_mate()
	check(front.get_collision_exceptions()==before,"Drop preserves squad collision settings")
	front.resident_data.can_carry_heavy = front_can
	guard.take_damage(999)
	guard.take_damage(999)
	check(mgr.get_active_leader() == mgr.members[0] and not GameManager.is_game_over, "Leader down transfers control")
	for member in mgr.members.duplicate():
		var agent := member.get_node("SquadMateAI") as SquadMateAI
		agent.enter_downed()
		agent._process_downed(1000)
	await get_tree().process_frame
	check(not ExpeditionManager.is_expedition_active and not GameManager.is_game_over and get_tree().get_first_node_in_group("player") == warden and ExpeditionManager.carried_supplies.is_empty(), "Lost patrol, warden alive, no loot")
	print("SQUAD RESULT: ", failures)
	get_tree().quit(failures)
