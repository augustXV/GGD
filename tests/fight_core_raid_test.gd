extends Node
const RULES := preload("res://scripts/combat/combat_rules.gd")
var failures := 0
var main: Node
var manager := ExpeditionManager
var player: PlayerController
var number := ""

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func frames(n: int) -> void:
	for i in range(n): await get_tree().physics_frame
	await get_tree().process_frame

func action(actor: PlayerController, name: String) -> void:
	var event := InputEventAction.new()
	event.action = name
	event.pressed = true
	actor._unhandled_input(event)

func interact(actor: PlayerController, target: Node3D) -> void:
	# Test placement/selected interaction is controlled, then real input handler executes.
	actor.global_position = target.global_position + Vector3(0,0.12,0.8)
	actor._set_current_interactable(target)
	action(actor,"interact")

func launch(first: bool, resident: ResidentData = null) -> bool:
	var elevator := main.find_child("ElevatorEntry",true,false) as ElevatorEntry
	var overlay := get_tree().get_first_node_in_group("expedition_overlay") as ExpeditionOverlay
	interact(player,elevator)
	if resident != null: overlay.open_elevator([resident],false,false)
	elif not first: overlay.open_elevator([],true,false)
	var destinations := manager.get_floor_destinations()
	for i in range(destinations.size()):
		if str(destinations[i].floor_number)==number:
			var fuel_before := EconomyManager.get_amount("fuel")
			var attempt := [false, false]
			var retry := func(_bundle: Dictionary):
				if not attempt[0]:
					attempt[0]=true
					attempt[1]=manager.start_destination(number,[],true,false)
			if first: EconomyManager.resources_changed.connect(retry)
			(overlay.profiles_box.get_child(i) as Button).pressed.emit()
			if first:
				EconomyManager.resources_changed.disconnect(retry)
				check(attempt[0] and not attempt[1],"Reentrant launch rejected before spending fuel again")
				if attempt[1]: return false
			check(manager.is_expedition_active and not overlay.panel.visible and manager.current_destination==number and fuel_before-EconomyManager.get_amount("fuel")==int(destinations[i].cost.fuel),"Real F5 elevator/menu enters selected floor and charges once")
			return manager.is_expedition_active
	return false

func freeze() -> void:
	for actor: PlayerController in manager.squad_manager.members:
		actor.set_physics_process(false)
		actor.get_node("SquadMateAI").set_physics_process(false)
	for foe in get_tree().get_nodes_in_group("enemies"):
		if manager.active_sector.is_ancestor_of(foe): foe.set_physics_process(false)

func ready_sector() -> void:
	await frames(10)
	var region := manager.active_sector.nav_region
	var deadline := Time.get_ticks_msec()+15000
	while region.is_baking() and Time.get_ticks_msec()<deadline:
		await frames(1)
	await frames(3)
	freeze()

func lost_drop(id: int) -> Node3D:
	for node in get_tree().get_nodes_in_group("field_supplies"):
		if manager.active_sector.is_ancestor_of(node) and node.get_script()==preload("res://scripts/interactables/backpack_drop.gd") and node.item.kind=="weapon" and node.item.id==str(id):
			return node
	return null

func exit_raid(confirm := false) -> void:
	var sector := manager.active_sector
	var exit := sector._entry_room.get_node_or_null("ElevatorExit") as ExpeditionExit
	if exit==null: exit=sector._entry_room.find_child("ElevatorEntry",true,false) as ExpeditionExit
	check(exit!=null,"Production raid exit found")
	if exit==null: return
	# Production uses wall-clock milliseconds, not simulated delta in a headless run.
	while Time.get_ticks_msec()-exit._spawn_time_msec<1201:
		OS.delay_msec(15)
		await get_tree().process_frame
	player.global_position=sector.get_exit_position()
	player._set_current_interactable(exit)
	action(player,"interact")
	if confirm:
		check(manager.is_expedition_active and exit._confirm_until>Time.get_ticks_msec(),"First Space warns before leaving stranded wounded")
		action(player,"interact")

func _run() -> void:
	GameManager.current_floor_id="54321"
	main=load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene=main
	await frames(25)
	player=get_tree().get_first_node_in_group("player") as PlayerController
	EconomyManager.add_resource("fuel",50)
	EconomyManager.add_resource("ammo",15)
	EconomyManager.add_resource("meds",5)
	var destinations := manager.get_floor_destinations()
	for d in destinations:
		if d.biome_id=="RESIDENTIAL" and not d.marked:
			number=str(d.floor_number)
			break
	if number.is_empty(): number=str(destinations[0].floor_number)
	if not launch(true):
		get_tree().quit(1)
		return
	await ready_sector()
	var sector := manager.active_sector
	var team := manager.squad_manager
	check(team.members.size()==3 and main.is_ancestor_of(sector),"Real working sector and 3-person squad")
	if team.members.size()!=3:
		get_tree().quit(1)
		return
	var rescued := team.members[1]
	var lost := team.members[2]
	var rescued_origin := manager._raid_origins[rescued.get_instance_id()] as ResidentController
	var lost_origin := manager._raid_origins[lost.get_instance_id()] as ResidentController
	var rescued_name := rescued_origin.data.resident_name
	var lost_name := lost_origin.data.resident_name
	var player_gun := Armory.weapon(player)
	var rescued_gun := Armory.weapon(rescued)
	var lost_gun := Armory.weapon(lost)
	var lost_id := int(lost_gun.id)
	var enemy: PossessedEnemy
	for foe in get_tree().get_nodes_in_group("enemies"):
		if foe is PossessedEnemy and sector.is_ancestor_of(foe):
			enemy=foe
			break
	check(enemy!=null,"Generated real enemy available")
	if enemy==null:
		get_tree().quit(1)
		return
	# Find a clear pair around generated enemy; no injected enemy or combat resolver.
	var foe_pos := enemy.global_position
	var found := false
	for direction in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
		player.global_position=foe_pos+direction*2.0
		await frames(2)
		if RULES.clear_path(player,foe_pos+Vector3.UP*0.9):
			found=true
			break
	check(found,"Controlled placement in generated room has clear LOS")
	rescued.global_position=player.global_position+Vector3.UP*5
	lost.global_position=player.global_position+Vector3.UP*5
	player.set_flashlight_enabled(false)
	player.visual_pivot.rotation.y=atan2(player.global_position.x-foe_pos.x,player.global_position.z-foe_pos.z)
	await frames(2)
	var hp := enemy.current_hp
	var ammo := EconomyManager.get_amount("ammo")
	var id := player.attack_action_id
	action(player,"attack")
	check(enemy.current_hp<hp and EconomyManager.get_amount("ammo")==ammo-1 and player.attack_action_id==id+1,"Actual F5 attack input hits generated enemy and spends exactly once")
	var heard := enemy._alert_timer>0.0
	enemy._look_left=0
	enemy._physics_process(1.0/60)
	check(heard and (is_instance_valid(enemy._target_entity) or enemy.behavior==PossessedEnemy.Behavior.INVESTIGATE),"Enemy perceives visible target or investigates actual shot noise")
	team.issue_command(SquadMateAI.Command.RETREAT)
	check((rescued.get_node("SquadMateAI") as SquadMateAI).current_command==SquadMateAI.Command.RETREAT,"Existing retreat command")
	# Open generated crate and use real drop with deliberately reentrant cargo signal.
	var crate: LootContainer
	for node in sector.find_children("*","LootContainer",true,false):
		if node.has_meta("sector_crate") and not node.is_looted and (node.loot_items.has("parts") or node.loot_items.has("food") or node.loot_items.has("fuel")):
			crate=node
			break
	check(crate!=null,"Generated bulk crate")
	if crate==null:
		get_tree().quit(1)
		return
	var crate_key: String=BaseEventManager._container_key(crate)
	interact(player,crate)
	var drop: Node3D
	for node in get_tree().get_nodes_in_group("field_supplies"):
		if node.has_meta("crate_drop") and node.get_parent()==crate.get_parent() and node.item.kind=="resource" and node.item.id in ["parts","food","fuel"]:
			drop=node
			break
	check(drop!=null,"Opening crate creates actual loot drop")
	if drop==null:
		get_tree().quit(1)
		return
	var kind: String=drop.item.id
	var count: int=drop.item.count
	var cargo_before: int=manager.carried_supplies.get(kind,0)
	var base_before: int=EconomyManager.get_amount(kind)
	var again := [false]
	var retry := func():
		if not again[0]:
			again[0]=true
			drop.interact(player)
	manager.cargo_changed.connect(retry)
	interact(player,drop)
	manager.cargo_changed.disconnect(retry)
	check(again[0] and int(manager.carried_supplies.get(kind,0))==cargo_before+count and EconomyManager.get_amount(kind)==base_before,"Reentrant pickup transfers one stack only, bulk stays in pack")
	check(BaseEventManager._looted_floor_containers.has(crate_key) and not BaseEventManager._looted_floor_containers[crate_key].has("resource/"+kind),"Crate memory removes only collected stack")
	var small: LootContainer
	for node in get_tree().get_nodes_in_group("field_supplies"):
		if sector.is_ancestor_of(node) and node.get_script()==preload("res://scripts/expedition/field_supplies.gd") and node.loot_items.has("ammo"):
			small=node
			break
	check(small!=null,"Generated independent ammo pickup")
	if small!=null:
		var small_key: String=small.key
		var stock := EconomyManager.get_amount("ammo")
		var units: int=small.loot_items.ammo
		var repeated := [false]
		var again_small := func():
			if not repeated[0]:
				repeated[0]=true
				small.interact(player)
		manager.cargo_changed.connect(again_small)
		interact(player,small)
		manager.cargo_changed.disconnect(again_small)
		check(repeated[0] and EconomyManager.get_amount("ammo")==stock+units and sector.floor_memory.small_finds.has(small_key),"Independent pickup once, live ammo usable and find remembered")
	# Protected real phase sequence; positions are scripted, not a human route.
	var shelter := sector._entry_room.to_global(sector.service.REFUGE)
	for i in range(team.members.size()): team.members[i].global_position=shelter+Vector3(i*0.9,0.1,0)
	player.take_damage(7)
	var wounded_hp := player.current_hp
	sector.service.operate("seal",player)
	check(team.members.all(sector.service.protected),"Real shelter seal protects group")
	var before_count := sector._count_own_enemies()
	var limit: int=manager.config.max_enemies+manager.config.siren_extra_enemies+manager.config.samosbor_extra_enemies
	var expected_wave: int=mini(manager.config.siren_extra_enemies,maxi(0,limit-before_count))
	var enemy_hp := enemy.current_hp
	GameManager._advance_phase()
	check(GameManager.current_phase==GameManager.Phase.SIREN and manager.threat_level==1 and sector._count_own_enemies()==before_count+expected_wave,"SIREN raises threat and spawns existing wave")
	GameManager._advance_phase()
	await frames(12)
	check(GameManager.current_phase==GameManager.Phase.SAMOSBOR and manager.threat_level==2 and sector.lighting.surge and team.members.size()==3,"SAMOSBOR surge/emergency light and sealed group survives")
	check(player.current_hp==wounded_hp and is_instance_valid(enemy) and enemy.current_hp==enemy_hp,"Phase does not heal player/enemy")
	manager.evacuate()
	check(manager.is_expedition_active,"Evacuation denied during SAMOSBOR")
	GameManager._advance_phase()
	await frames(10)
	check(GameManager.current_phase==GameManager.Phase.DAY and not sector.lighting.surge,"DAY clears surge")
	sector.service.operate("seal",player)
	# Casualties deliberately induced by production damage handler.
	rescued.global_position=player.global_position+Vector3.RIGHT
	lost.global_position=sector.get_exit_position()+Vector3(12,0.1,12)
	rescued.take_damage(999)
	lost.take_damage(999)
	var ai := rescued.get_node("SquadMateAI") as SquadMateAI
	var meds := EconomyManager.get_amount("meds")
	check(ai.try_stabilize(player) and EconomyManager.get_amount("meds")==meds-1,"Real stabilization spends one med")
	check((player.get_node("SquadMateAI") as SquadMateAI).pickup_downed_mate(rescued),"Real carry established")
	player.global_position=sector.get_exit_position()
	check(manager.stranded_wounded()==[lost],"One rescued carrier at elevator, one stranded")
	var amount: int=manager.carried_supplies.get(kind,0)
	base_before=EconomyManager.get_amount(kind)
	var return_before := BaseEventManager.return_count
	var reentered := [false]
	var reenter := func(_bundle: Dictionary):
		if not reentered[0]:
			reentered[0]=true
			manager.evacuate()
	EconomyManager.resources_changed.connect(reenter)
	await exit_raid(true)
	EconomyManager.resources_changed.disconnect(reenter)
	check(reentered[0] and not manager.is_expedition_active and EconomyManager.get_amount(kind)==mini(base_before+amount,EconomyManager.get_storage_cap()) and BaseEventManager.return_count==return_before+1,"Reentrant evacuation deposits cargo and event once")
	check(manager.last_destination==number and manager.last_raid_report.contains(rescued_name) and manager.last_raid_report.contains(lost_name),"One return report keeps rescued/lost names")
	check(rescued.get_life_state()==PlayerController.LifeState.RESCUED and lost.get_life_state()==PlayerController.LifeState.DEAD and rescued_gun.lost=="" and lost_gun.lost==number,"Rescue keeps equipment, stranded death loses it")
	check(is_instance_valid(rescued_origin) and not rescued_origin.on_expedition and lost_origin.is_queued_for_deletion(),"Base residents reflect casualty consequences")
	check(player.get_floor_index()==0 and Armory.weapon(player).id==player_gun.id and manager.backpack_entries().is_empty(),"F5 base player and original owner retained, pack cleared")
	await frames(6)
	if not is_instance_valid(player) or not launch(false):
		get_tree().quit(1)
		return
	await ready_sector()
	check(manager.get_floor_state(number).visits==2 and BaseEventManager._looted_floor_containers.has(crate_key) and not BaseEventManager._looted_floor_containers[crate_key].has("resource/"+kind),"Revisit remembers collected crate stack")
	var restored_crate: LootContainer
	for node in manager.active_sector.find_children("*","LootContainer",true,false):
		if BaseEventManager._container_key(node)==crate_key:
			restored_crate=node
			break
	check(restored_crate!=null and restored_crate.is_looted,"Actual revisited crate stays open")
	var cache := lost_drop(lost_id)
	check(cache!=null,"Lost equipment appears on same floor")
	if cache==null:
		get_tree().quit(1)
		return
	interact(player,cache)
	check(Armory.recovered.has(lost_id) and lost_gun.lost==number,"Recover equipment into pack, not delivered yet")
	manager.abort_expedition()
	check(not manager.is_expedition_active and Armory.recovered.is_empty() and lost_gun.lost==number,"Abort does not deliver recovered equipment")
	await frames(6)
	check(is_instance_valid(player) and player.get_floor_index()==0,"Abort returns living warden rather than deleting actor")
	if not is_instance_valid(player) or not launch(false):
		get_tree().quit(1)
		return
	await ready_sector()
	cache=lost_drop(lost_id)
	check(cache!=null,"Lost equipment persists after aborted recovery")
	if cache!=null:
		interact(player,cache)
		await exit_raid()
		check(lost_gun.lost=="" and not Armory.recovered.has(lost_id) and not Armory.equipped.values().has(lost_id),"Recovered equipment delivered unassigned once")
		var report: String=manager.last_raid_report
		manager.evacuate()
		manager.abort_expedition()
		check(manager.last_raid_report==report,"Idle repeat return/abort does not rewrite report")
		await frames(5)
		var volunteer: ResidentData
		for resident in get_tree().get_nodes_in_group("residents"):
			if resident.can_join_expedition():
				volunteer=resident.data
				break
		check(volunteer!=null,"Available resident for unsealed incident")
		if volunteer!=null and launch(false,volunteer):
			await ready_sector()
			var victim := manager.squad_manager.members[0]
			var victim_gun := Armory.weapon(victim)
			var victim_name := volunteer.resident_name
			var returned_before := BaseEventManager.return_count
			check(not manager.active_sector.service.protected(victim),"Unsealed actor exposed")
			GameManager._advance_phase()
			GameManager._advance_phase()
			check(not manager.is_expedition_active and not GameManager.is_game_over and victim.get_life_state()==PlayerController.LifeState.DEAD and victim_gun.lost==number,"Actual SAMOSBOR signal kills exposed resident, warden survives at base")
			check(manager.last_raid_report.contains(victim_name) and BaseEventManager.return_count==returned_before,"Forced abort records loss without delivery")
			await frames(5)
	print("FIGHT RAID RESULT: ",failures)
	get_tree().quit(1 if failures else 0)
