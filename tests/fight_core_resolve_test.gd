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
	for foe: Node3D in lab.foes:
		foe.set_physics_process(false)

func orient(actor: PlayerController, at: Vector3) -> void:
	var direction := at-actor.global_position
	actor.visual_pivot.rotation.y = atan2(-direction.x,-direction.z)

func _run() -> void:
	lab = LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test: await get_tree().process_frame
	if DisplayServer.get_name()!="headless":
		for i: int in range(5): await RenderingServer.frame_post_draw
	var results: Array[int] = []
	for assisted: bool in [false,true]:
		await setup({"squad":2,"enemies":1,"ammo":10})
		var actor: PlayerController = lab.squad.members[0]
		var mate: PlayerController = lab.squad.members[1]
		var foe: PossessedEnemy = lab.foes[0]
		actor.position = Vector3(-3,0.05,0)
		mate.position = Vector3(-7,0.05,4)
		foe.position = Vector3(0,0.05,0)
		orient(actor,foe.position)
		if assisted: lab.squad.select_leader(1)
		await frames(2)
		var hp := foe.current_hp
		var stock := EconomyManager.get_amount("ammo")
		var action_id := actor.attack_action_id
		var source := PlayerController.AttackSource.SQUAD_AI if assisted else PlayerController.AttackSource.PLAYER
		var outcome := actor.request_attack(source,foe.position+Vector3.UP*0.9)
		results.append(hp-foe.current_hp)
		check(outcome==PlayerController.AttackResult.RANGED and EconomyManager.get_amount("ammo")==stock-1 and actor.attack_action_id==action_id+1,"One commit / one cost / one ID")
		check(actor.request_attack(source,foe.position+Vector3.UP*0.9)==PlayerController.AttackResult.COOLDOWN and actor.attack_action_id==action_id+1,"Duplicate intent cannot execute")
		check(lab.arena.get_children().any(func(node: Node): return str(node.name).begins_with("ShotEffects")),"Outcome presentation spawned")
	check(results[0]>0 and results[0]==results[1],"Same actor and target give equal player/AI result")
	await setup({"squad":2,"enemies":1,"ammo":10,"scenario":1})
	var actor: PlayerController = lab.squad.members[0]
	var mate: PlayerController = lab.squad.members[1]
	var foe: PossessedEnemy = lab.foes[0]
	actor.position = Vector3(-2,0.05,-3)
	mate.position = Vector3(-5,0.05,3)
	foe.position = Vector3(2,0.05,-3)
	lab.squad.select_leader(1)
	await frames(2)
	var stock := EconomyManager.get_amount("ammo")
	var hp := foe.current_hp
	var action_id := actor.attack_action_id
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,foe.position+Vector3.UP*0.9)==PlayerController.AttackResult.OBSTRUCTED and EconomyManager.get_amount("ammo")==stock and foe.current_hp==hp and actor.attack_action_id==action_id,"Closed LOS rejects AI before commit")
	foe.position = Vector3(-1,3.55,-3)
	await frames(2)
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,foe.position+Vector3.UP*0.9)==PlayerController.AttackResult.OBSTRUCTED and EconomyManager.get_amount("ammo")==stock,"Other floor rejects AI before commit")
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,actor.visual_pivot.global_position)==PlayerController.AttackResult.INVALID_AIM and EconomyManager.get_amount("ammo")==stock,"Zero intent rejects before commit")
	actor.position = Vector3(-2,0.05,1.65)
	foe.position = Vector3(2,0.05,1.65)
	lab.door.close()
	await frames(2)
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,foe.position+Vector3.UP*0.9)==PlayerController.AttackResult.OBSTRUCTED and EconomyManager.get_amount("ammo")==stock,"Closed real door rejects before commit")
	lab.door.open()
	await frames(2)
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,foe.position+Vector3.UP*0.9)==PlayerController.AttackResult.RANGED and EconomyManager.get_amount("ammo")==stock-1,"Opened real door restores action")
	await setup({"squad":2,"enemies":1,"ammo":10})
	actor = lab.squad.members[0]
	mate = lab.squad.members[1]
	foe = lab.foes[0]
	actor.position = Vector3(-3,0.05,0)
	mate.position = Vector3(-1.5,0.05,0)
	foe.position = Vector3(0,0.05,0)
	orient(actor,foe.position)
	await frames(2)
	hp = foe.current_hp
	var ally_hp := mate.current_hp
	stock = EconomyManager.get_amount("ammo")
	lab.squad.select_leader(1)
	check(actor.request_attack(PlayerController.AttackSource.SQUAD_AI,foe.position+Vector3.UP*0.9)==PlayerController.AttackResult.OBSTRUCTED and EconomyManager.get_amount("ammo")==stock,"Ally obstructs AI without cost")
	lab.squad.select_leader(0)
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.RANGED and foe.current_hp==hp and mate.current_hp==ally_hp and EconomyManager.get_amount("ammo")==stock-1,"Manual action stops at ally without friendly damage")
	await setup({"squad":1,"enemies":2,"ammo":0})
	actor = lab.squad.members[0]
	var far: PossessedEnemy = lab.foes[0]
	var near: PossessedEnemy = lab.foes[1]
	actor.position = Vector3(-3,0.05,0)
	far.position = Vector3(-1.4,0.05,0.4)
	near.position = Vector3(-2.2,0.05,0)
	orient(actor,near.position)
	await frames(2)
	var far_hp := far.current_hp
	var near_hp := near.current_hp
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.MELEE and near.current_hp<near_hp and far.current_hp==far_hp,"Melee chooses nearest accessible target independent of group order")
	await setup({"squad":1,"enemies":0,"ammo":10})
	actor = lab.squad.members[0]
	var gun := Armory.weapon(actor)
	gun.wait = 1.0
	stock = EconomyManager.get_amount("ammo")
	check(actor.request_attack(PlayerController.AttackSource.PLAYER)==PlayerController.AttackResult.UNAVAILABLE and actor.last_armory_result==Armory.PrepareResult.SERVICE and EconomyManager.get_amount("ammo")==stock and actor.attack_action_id==0,"Typed service refusal; no commit")
	ExpeditionManager.squad_manager = null
	ExpeditionManager.is_expedition_active = false
	lab.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	print("Fight resolve: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
