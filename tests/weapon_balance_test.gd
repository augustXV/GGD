extends Node

# Frozen F6 actors, real raycasts and armory. Only the shot clock is accelerated.
const LAB := preload("res://scenes/dev_fight.tscn")
const DISTANCES := [2, 4, 6, 8, 10, 12, 15, 18, 22, 28]
const STEP := 1.0 / 60.0
const DUMMY_HP := 10000
var lab: Node
var failures := 0

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	lab = LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test: await get_tree().process_frame
	for index in Armory.C.FAMILIES.size():
		await lab.rebuild({"weapon":index, "squad":1, "enemies":3, "ammo":30, "seed":54320})
		lab.panel.hide()
		var actor: PlayerController = lab.squad.members[0]
		actor.set_physics_process(false)
		actor.get_node("SquadMateAI").set_physics_process(false)
		for enemy: PossessedEnemy in lab.foes:
			enemy.set_physics_process(false)
		var fresh := Armory.weapon(actor).duplicate(true)
		for distance: int in DISTANCES:
			await _sample(actor, fresh, distance)
	ExpeditionManager.squad_manager = null
	ExpeditionManager.is_expedition_active = false
	lab.queue_free()
	await get_tree().create_timer(0.6).timeout
	print("Weapon balance: %d failures" % failures)
	get_tree().quit(1 if failures else 0)

func _sample(actor: PlayerController, fresh: Dictionary, distance: int) -> void:
	var axis := Vector3(12, 0, 10).normalized()
	var side := axis.cross(Vector3.UP)
	var midpoint := Vector3(0, 0.05, 0)
	actor.position = midpoint - axis * (distance * 0.5)
	actor.visual_pivot.rotation.y = atan2(-axis.x, -axis.z)
	actor._attack_cooldown = 0.0
	actor.velocity = Vector3.ZERO
	var target: PossessedEnemy = lab.foes[0]
	for i in lab.foes.size():
		var enemy: PossessedEnemy = lab.foes[i]
		enemy.position = midpoint + axis * (distance * 0.5) + side * [0.0, -0.9, 0.9][i]
		enemy.current_hp = DUMMY_HP
		enemy.velocity = Vector3.ZERO
	Armory.guns[fresh.id] = fresh.duplicate(true)
	var gun := Armory.weapon(actor)
	if gun.stats.ammo == "ammo":
		var old_cap := EconomyManager.base_storage_cap
		EconomyManager.base_storage_cap = 150
		EconomyManager.add_resource("ammo", 150 - EconomyManager.get_amount("ammo"))
		EconomyManager.base_storage_cap = old_cap
	else:
		Armory.ammo[gun.stats.ammo] = 150
	await get_tree().physics_frame
	await get_tree().physics_frame
	var frames := 0
	var first := 0
	var adjacent := 0
	var defeats := 0
	var first_frames := -1
	var first_shots := 0
	var first_cooling := 0
	var services := 0
	var cooling := 0
	while defeats < 3 and frames < 9000:
		if actor._attack_cooldown <= 0.0 and gun.wait <= 0.0 and not gun.hot:
			var result := actor.request_attack(PlayerController.AttackSource.PLAYER)
			if result == PlayerController.AttackResult.RANGED:
				if gun.shots == 1:
					first = DUMMY_HP - target.current_hp
					adjacent = 2 * DUMMY_HP - lab.foes[1].current_hp - lab.foes[2].current_hp
				if first == 0: break
				if DUMMY_HP - target.current_hp >= target.config.max_hp:
					defeats += 1
					if defeats == 1:
						first_frames = frames
						first_shots = gun.shots
						first_cooling = cooling
					target.current_hp = DUMMY_HP
					if defeats == 3: break
			elif gun.wait > 0.0:
				services += 1
			else:
				break
		if gun.hot: cooling += 1
		Armory.tick(actor, STEP)
		actor._attack_cooldown = maxf(0.0, actor._attack_cooldown - STEP)
		frames += 1
	var reached := defeats == 3
	var in_range: bool = distance <= gun.stats.reach
	var max_shots: int = gun.stats.capacity + (3 if gun.family == "powder" else 0)
	if reached != in_range or (not reached and first > 0) or first_cooling > 0 or first_shots > max_shots:
		failures += 1
		print("FAIL: ", gun.family, " at ", distance, " shots=", first_shots, " cooling frames=", first_cooling)
	print("BAL,%s,%d,%d,%d,%d,%.3f,%d,%.3f,%.3f" % [gun.family, distance, first, adjacent, first_shots, first_frames * STEP if reached else -1.0, services, cooling * STEP, frames * STEP if reached else -1.0])
