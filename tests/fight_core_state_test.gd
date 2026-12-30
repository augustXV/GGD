extends Node
const LAB := preload("res://scenes/dev_fight.tscn")
const SENSE := preload("res://scripts/npc/monster_senses.gd")
var lab: Node
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func setup(preset: Dictionary) -> void:
	await lab.rebuild(preset)
	lab.panel.hide()
	for actor: PlayerController in lab.squad.members:
		actor.set_physics_process(false)
		(actor.get_node("SquadMateAI") as SquadMateAI).set_physics_process(false)

func _run() -> void:
	lab = LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test: await get_tree().process_frame
	if DisplayServer.get_name()!="headless":
		for i: int in range(5): await RenderingServer.frame_post_draw
	await setup({"squad":3,"enemies":0,"hp":70,"meds":3})
	var mgr: SquadManager = lab.squad
	var warden: PlayerController = mgr.members[0]
	var casualty: PlayerController = mgr.members[1]
	var carrier: PlayerController = mgr.members[2]
	var ai := casualty.get_node("SquadMateAI") as SquadMateAI
	var carrier_ai := carrier.get_node("SquadMateAI") as SquadMateAI
	var hp := casualty.current_hp
	casualty.take_damage(-999)
	check(casualty.current_hp==hp,"Negative damage is not healing or over-max HP")
	casualty.heal(-999)
	check(casualty.current_hp==hp,"Negative heal cannot underflow HP")
	casualty.heal(999)
	check(casualty.current_hp==casualty.weapon_config.max_hp,"Positive heal clamps to max")
	mgr.select_leader(1)
	var transitions: Array[bool] = []
	ai.downed_state_changed.connect(func(_member: PlayerController, down: bool): transitions.append(down))
	casualty.take_damage(999)
	check(casualty.current_hp==0 and ai.is_downed and ai.downed_timer==90.0 and mgr.get_active_leader()!=casualty,"Companion DOWNED at 0 HP transfers leader")
	casualty.take_damage(999)
	casualty.heal(999)
	check(casualty.current_hp==0 and ai.is_downed and transitions==[true],"Repeated damage and ordinary healing cannot duplicate or bypass DOWNED")
	var stock := EconomyManager.get_amount("meds")
	check(ai.try_stabilize(warden) and EconomyManager.get_amount("meds")==stock-1 and ai.downed_timer==150.0,"Stabilization consumes one resource and adds existing 60 seconds")
	check(not ai.try_stabilize(warden) and EconomyManager.get_amount("meds")==stock-1,"Repeated stabilization cannot consume twice")
	check(carrier_ai.pickup_downed_mate(casualty) and carrier_ai.carrying_target==casualty and ai.being_carried_by==carrier,"Carry establishes reciprocal references")
	check(not carrier_ai.pickup_downed_mate(casualty),"Duplicate pickup prevented")
	carrier.take_damage(999)
	check(ai.being_carried_by==null and carrier_ai.carrying_target==null and not carrier.is_carrying_heavy,"Downed carrier releases casualty")
	check(not carrier_ai.pickup_downed_mate(casualty),"Downed carrier cannot pick up")
	var deaths: Array[int] = []
	ai.member_died.connect(func(_member: PlayerController): deaths.append(1))
	ai._process_downed(200.0)
	check(deaths.size()==1 and casualty._is_dead and not mgr.members.has(casualty),"Expiry establishes death and removes member exactly once")
	ai._process_downed(200.0)
	check(deaths.size()==1,"Repeated timer tick cannot repeat death")
	await get_tree().process_frame
	await setup({"squad":1,"enemies":0,"hp":100})
	warden = lab.squad.members[0]
	var game_overs: Array[int] = []
	var callback := func(_reason: String): game_overs.append(1)
	GameManager.game_over.connect(callback)
	warden.take_damage(999)
	warden.take_damage(999)
	warden.heal(999)
	check(warden.current_hp==0 and warden._is_dead and GameManager.is_game_over and game_overs.size()==1 and not (warden.get_node("SquadMateAI") as SquadMateAI).is_downed,"Warden dies immediately, no DOWNED or repeated game over")
	GameManager.game_over.disconnect(callback)
	await setup({"squad":1,"enemies":0})
	warden = lab.squad.members[0]
	SENSE.temporary_lock(warden,"monster_stunned",0.15)
	SENSE.temporary_lock(warden,"monster_stunned",0.4)
	await get_tree().create_timer(0.2).timeout
	check(warden.has_meta("monster_stunned"),"Older timeout cannot remove newer lock")
	await get_tree().create_timer(0.3).timeout
	check(not warden.has_meta("monster_stunned"),"Lock expires")
	await setup({"squad":2,"enemies":0})
	warden = lab.squad.members[0]
	casualty = lab.squad.members[1]
	ai = casualty.get_node("SquadMateAI") as SquadMateAI
	casualty.position = Vector3(-2,0.05,0)
	casualty.set_flashlight_enabled(false)
	var fused := SrosshiesyaEnemy.new()
	lab.arena.add_child(fused)
	fused.position = casualty.position+Vector3.RIGHT
	fused.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(fused.try_grab(casualty) and casualty.has_meta("fused_grabbed_by"),"Existing grab establishes lock")
	casualty.current_hp = 1
	fused._damage_left = 0.0
	fused._physics_process(0.01)
	check(ai.is_downed and not fused.grabbed and not casualty.has_meta("fused_grabbed_by"),"Lethal grab releases synchronously without dangling victim")
	check(not fused.try_grab(casualty),"Unavailable actor cannot be grabbed")
	var rescue_ai := warden.get_node("SquadMateAI") as SquadMateAI
	check(rescue_ai.pickup_downed_mate(casualty),"Active carrier can rescue")
	check(casualty.mark_rescued() and casualty.get_life_state()==PlayerController.LifeState.RESCUED and not casualty.is_combat_available() and not warden.is_carrying_heavy,"Rescue is terminal for raid actor and releases both links")
	check(not casualty.mark_rescued() and not casualty.mark_dead(),"Duplicate rescue or death after rescue rejected")
	await setup({"squad":2,"enemies":0})
	warden = lab.squad.members[0]
	casualty = lab.squad.members[1]
	SENSE.temporary_lock(warden,"monster_stunned",0.15)
	lab.squad.select_leader(1)
	await get_tree().create_timer(0.25).timeout
	check(not warden.has_meta("monster_stunned") and warden.is_input_locked and lab.squad.get_active_leader()==casualty,"Temporary lock expiry never unlocks former leader")
	SENSE.temporary_lock(casualty,"flashlight_disabled",0.2)
	var previous_id := casualty.get_instance_id()
	await setup({"squad":1,"enemies":0})
	warden = lab.squad.members[0]
	await get_tree().create_timer(0.3).timeout
	check(not is_instance_id_valid(previous_id) and not warden.has_meta("flashlight_disabled") and warden.current_hp==100,"Immediate reset destroys old status timers with actor")
	await setup({"squad":1,"enemies":1,"ammo":0})
	warden = lab.squad.members[0]
	var enemy: PossessedEnemy = lab.foes[0]
	enemy.set_physics_process(false)
	warden.position = Vector3(-3,0.05,0)
	enemy.position = Vector3(-2,0.05,0)
	warden.visual_pivot.rotation.y = -PI/2
	await get_tree().physics_frame
	await get_tree().physics_frame
	warden.request_attack(PlayerController.AttackSource.PLAYER)
	check(not lab.arena.find_children("SlimeShard_*","RigidBody3D",true,false).is_empty(),"Actual attack produces short-lived shard effects")
	var arena_id: int = lab.arena.get_instance_id()
	await setup({"squad":1,"enemies":0})
	await get_tree().create_timer(3.1).timeout
	check(not is_instance_id_valid(arena_id) and lab.arena.find_children("SlimeShard_*","RigidBody3D",true,false).is_empty(),"Immediate reset releases shard timers without old events")

	ExpeditionManager.squad_manager = null
	ExpeditionManager.is_expedition_active = false
	lab.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(0.8).timeout
	print("Fight state: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
