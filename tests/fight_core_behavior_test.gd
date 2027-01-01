extends Node
const LAB := preload("res://scenes/dev_fight.tscn")
var lab: Node
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func frames(n: int) -> void:
	for i: int in range(n): await get_tree().physics_frame

func setup(preset: Dictionary) -> void:
	await lab.rebuild(preset)
	lab.panel.hide()
	for actor: PlayerController in lab.squad.members:
		actor.set_physics_process(false)
		(actor.get_node("SquadMateAI") as SquadMateAI).set_physics_process(false)
	for foe: Node3D in lab.foes: foe.set_physics_process(false)

func _run() -> void:
	lab = LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test: await get_tree().process_frame
	if DisplayServer.get_name()!="headless":
		for i: int in range(5): await RenderingServer.frame_post_draw
	await setup({"squad":1,"enemies":1,"ammo":10})
	var actor: PlayerController = lab.squad.members[0]
	var enemy: PossessedEnemy = lab.foes[0]
	actor.position = Vector3(-3,0.05,0)
	enemy.position = Vector3(-1.8,0.05,0)
	actor.set_flashlight_enabled(false)
	await frames(3)
	enemy._state = PossessedEnemy.State.CHASE_TARGET
	enemy._target_entity = null
	enemy._look_left = 0
	enemy._attack_timer = 0
	enemy._on_noise_made(actor.global_position,10.0)
	var hp := actor.current_hp
	enemy._physics_process(1.0/60)
	check(enemy._target_entity==actor,"Visible actor takes priority over investigation of old noise")
	check(actor.current_hp==hp,"First contact warns before application of damage")
	# The old game had instant impact, new behavior must still resolve once.
	enemy._on_noise_made(actor.global_position,10.0)
	for i: int in range(25): enemy._physics_process(1.0/60)
	check(actor.current_hp<hp,"Warning resolves once despite repeated noise")
	# A despawned actor must not be passed to a typed target check.
	var retired := Node3D.new()
	lab.arena.add_child(retired)
	enemy._target_entity = retired
	retired.free()
	enemy._look_left = 1.0
	enemy._alert_timer = 0.0
	enemy._memory_left = 0.0
	enemy._process_chase(1.0/60)
	check(not is_instance_valid(enemy._target_entity),"Freed chase target is discarded")
	await setup({"squad":2,"enemies":1,"ammo":24})
	var mgr: SquadManager = lab.squad
	actor = mgr.members[1]
	var leader: PlayerController = mgr.members[0]
	enemy = lab.foes[0]
	actor.position = Vector3(-3,0.05,0)
	leader.position = Vector3(-7,0.05,4)
	enemy.position = Vector3(0,0.05,0)
	await frames(3)
	var ai := actor.get_node("SquadMateAI") as SquadMateAI
	actor._physics_process(actor._attack_cooldown+0.001)
	var gun := Armory.weapon(actor)
	var shots: int = gun.shots
	ai.set_command(SquadMateAI.Command.RETREAT,Vector3(-8,0,5))
	ai._process_tactical_aim_and_combat(enemy,null)
	check(gun.shots==shots,"Retreat command does not spend ammo or switch action to combat")
	actor._physics_process(actor._attack_cooldown+0.001)
	shots = gun.shots
	var crate := LootContainer.new()
	lab.arena.add_child(crate)
	crate.position = Vector3(-5,0,3)
	ai.set_command(SquadMateAI.Command.INTERACT,crate.position,crate)
	ai._process_tactical_aim_and_combat(enemy,null)
	check(gun.shots==shots and ai.interact_target==crate,"Assigned interaction retains priority")
	actor._physics_process(actor._attack_cooldown+0.001)
	shots = gun.shots
	ai.set_command(SquadMateAI.Command.HOLD,actor.position)
	# Frozen AI needs the same recognition and turning ticks as the live controller.
	for tick in 120:
		ai.awareness.track(actor,enemy,1.0/Engine.physics_ticks_per_second)
		ai._process_tactical_aim_and_combat(enemy,null)
		if gun.shots>shots: break
		await frames(1)
	check(gun.shots==shots+1 and ai.current_command==SquadMateAI.Command.HOLD,"Hold still permits existing defensive action")
	await setup({"squad":1,"enemies":1,"scenario":1,"ammo":10})
	actor = lab.squad.members[0]
	enemy = lab.foes[0]
	actor.position = Vector3(-2,0.05,-3)
	enemy.position = Vector3(2,0.05,-3)
	actor.set_flashlight_enabled(false)
	await frames(3)
	enemy._state = PossessedEnemy.State.CHASE_TARGET
	enemy._target_entity = null
	enemy._look_left = 0
	enemy._on_noise_made(actor.global_position,10.0)
	enemy._physics_process(1.0/60)
	check(enemy.behavior==PossessedEnemy.Behavior.INVESTIGATE and enemy._target_entity==null,"Noise through wall investigates point but does not detect actor")
	actor.position = Vector3(3.1,0.05,-3)
	enemy.position = Vector3(2,0.05,-3)
	await frames(2)
	enemy._look_left = 0
	enemy._attack_timer = 0
	enemy._physics_process(1.0/60)
	check(enemy.behavior==PossessedEnemy.Behavior.WARNING,"Near visible contact gives warning state")
	var last := enemy._last_seen
	hp = actor.current_hp
	actor.position = Vector3(-2,0.05,-3)
	await frames(2)
	enemy._physics_process(1.0/60)
	check(enemy._target_entity==null and enemy.behavior==PossessedEnemy.Behavior.SEARCH and enemy._last_seen==last and actor.current_hp==hp,"Lost contact cancels warning and searches last known location")
	enemy._memory_left = 0
	enemy._alert_timer = 0
	enemy._look_left = 0
	enemy._physics_process(1.0/60)
	check(enemy.behavior==PossessedEnemy.Behavior.IDLE and not enemy._last_seen.is_finite(),"Expired memory returns to idle")
	enemy.position = Vector3(0.9,0.05,1.65)
	lab.door.close()
	await frames(2)
	enemy._target_door = lab.door
	enemy._state = PossessedEnemy.State.ATTACK_DOOR
	enemy._attack_timer = 0
	var door_hp: int = lab.door.current_hp
	enemy._physics_process(1.0/60)
	check(enemy.behavior==PossessedEnemy.Behavior.WARNING and lab.door.current_hp==door_hp,"Closed actual door attack warns first")
	lab.door.open()
	await frames(2)
	enemy._physics_process(1.0/60)
	check(lab.door.current_hp==door_hp and enemy._windup_left==0.0,"Opening real door cancels pending door contact")
	lab.door.close()
	await frames(2)
	enemy._state = PossessedEnemy.State.ATTACK_DOOR
	enemy._target_door = lab.door
	enemy._attack_timer = 0
	enemy._physics_process(1.0/60)
	for i: int in range(25): enemy._physics_process(1.0/60)
	check(lab.door.current_hp==door_hp-enemy.config.door_damage,"One existing door damage during warning/recovery interval")
	await setup({"squad":1,"enemies":1,"ammo":10})
	actor = lab.squad.members[0]
	enemy = lab.foes[0]
	actor.position = Vector3(0,0.05,0)
	enemy.position = Vector3(0,0.05,-3)
	actor.visual_pivot.rotation.y = 0
	actor.set_flashlight_enabled(true)
	await frames(2)
	enemy._check_flashlight()
	check(enemy._blind_timer>0.0,"Existing flashlight beam slows ordinary enemy")
	await setup({"squad":1,"enemies":1,"kind":1,"ammo":10})
	actor = lab.squad.members[0]
	var slime: SlimeneekEnemy = lab.foes[0]
	actor.position = Vector3(-3,0.05,0)
	slime.position = Vector3(-2,0.05,0)
	actor.set_flashlight_enabled(false)
	await frames(2)
	var contamination := actor.contamination
	slime._sense_left = 0.0
	slime._physics_process(1.0/60)
	check(slime.target==actor and slime.behavior==SlimeneekEnemy.Behavior.CONTACT_WARNING and actor.contamination==contamination,"Slime detects nearby dark actor; warns before contact")
	for i: int in range(22): slime._physics_process(1.0/60)
	check(actor.contamination==contamination+slime.contamination_damage and slime.behavior==SlimeneekEnemy.Behavior.RECOVER,"Slime uses existing contamination and recovery, not ordinary damage")
	await setup({"squad":3,"enemies":0,"scenario":1})
	mgr = lab.squad
	leader = mgr.members[0]
	leader.position = Vector3(5,0.05,1.65)
	mgr.members[1].position = Vector3(-4,0.05,1.0)
	mgr.members[2].position = Vector3(-6,0.05,2.4)
	lab.door.open()
	for mate: PlayerController in mgr.members.slice(1):
		mate.set_physics_process(true)
		(mate.get_node("SquadMateAI") as SquadMateAI).set_physics_process(true)
	await frames(300)
	check(mgr.members[1].position.x>0 and mgr.members[2].position.x>0 and mgr.members[1].global_position.distance_to(leader.global_position)<4.5 and mgr.members[2].global_position.distance_to(leader.global_position)<4.5,"Three-person squad reunites through open passage")
	await setup({"squad":2,"enemies":0,"scenario":1})
	mgr = lab.squad
	leader = mgr.members[0]
	actor = mgr.members[1]
	leader.position = Vector3(-4,0.05,1.65)
	actor.position = Vector3(-2,0.05,1.65)
	crate = LootContainer.new()
	lab.arena.add_child(crate)
	crate.position = Vector3(3,0.05,1.65)
	lab.door.close()
	ai = actor.get_node("SquadMateAI") as SquadMateAI
	ai.set_command(SquadMateAI.Command.INTERACT,crate.position,crate)
	actor.set_physics_process(true)
	ai.set_physics_process(true)
	await frames(480)
	check(ai.current_command==SquadMateAI.Command.FOLLOW and not crate.is_looted,"Unreachable interaction is abandoned rather than pushing indefinitely")

	ExpeditionManager.squad_manager = null
	ExpeditionManager.is_expedition_active = false
	lab.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.8).timeout
	print("Fight behavior: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
