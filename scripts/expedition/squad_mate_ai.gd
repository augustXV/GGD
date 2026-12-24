class_name SquadMateAI
extends Node

## ИИ бойца отряда вылазки (работает на узле PlayerController, когда боец не является активным Лидером).
## Поддерживает 4 команды (Z/X/C/V) и состояние DOWNED (90.0 с, стабилизация аптечкой +60.0 / +75.0 с).

signal downed_state_changed(member: PlayerController, is_downed: bool)
signal member_died(member: PlayerController)

enum Command {
	FOLLOW,     ## Z — «За мной» (плотное следование, синхронный свет в стелсе)
	HOLD,       ## X — «Держать позицию» (оборона точки с автоогнём)
	INTERACT,   ## C — «Взаимодействовать / Тащить» (взлом или тяжёлый груз HeavyCargo)
	RETREAT,    ## V — «Отход к лифту!» (спринт к точке эвакуации)
}

const DOWNED_BASE_TIME: float = 90.0
const STABILIZE_BONUS_DEFAULT: float = 60.0
const STABILIZE_BONUS_MARINA: float = 75.0
const FOLLOW_STOP_DIST: float = 2.6
const AUTO_FIRE_RANGE: float = 14.0

var body: PlayerController
var nav_agent: NavigationAgent3D
var is_leader: bool = false
var current_command: Command = Command.FOLLOW
var hold_position: Vector3 = Vector3.ZERO
var evac_position: Vector3 = Vector3.ZERO
var interact_target: Node3D = null

var is_downed: bool = false
var downed_timer: float = 0.0
var is_stabilized: bool = false
var being_carried_by: PlayerController = null

var _fire_timer: float = 0.0

func _ready() -> void:
	body = get_parent() as PlayerController
	assert(body != null, "SquadMateAI должен быть дочерним узлом PlayerController!")
	nav_agent = body.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if nav_agent == null:
		nav_agent = NavigationAgent3D.new()
		nav_agent.name = "NavigationAgent3D"
		nav_agent.path_desired_distance = 0.8
		nav_agent.target_desired_distance = 1.2
		body.add_child(nav_agent)

func set_leader_mode(active: bool) -> void:
	is_leader = active
	if body != null:
		body.is_input_locked = not active or is_downed
	if active:
		body.add_to_group("player")
	else:
		if body.is_in_group("player"):
			body.remove_from_group("player")

func set_command(cmd: Command, target_pos: Vector3 = Vector3.ZERO, target_node: Node3D = null) -> void:
	current_command = cmd
	if cmd == Command.HOLD:
		hold_position = target_pos if target_pos != Vector3.ZERO else body.global_position
	elif cmd == Command.RETREAT:
		evac_position = target_pos
	elif cmd == Command.INTERACT:
		interact_target = target_node

func enter_downed() -> void:
	if is_downed:
		return
	is_downed = true
	downed_timer = DOWNED_BASE_TIME
	is_stabilized = false
	body.is_input_locked = true
	body.velocity = Vector3.ZERO
	downed_state_changed.emit(body, true)
	EconomyManager.status_message.emit("%s без сознания! Осталось %d с до гибели — примените аптечку или несите в лифт!" % [
		_get_display_name(),
		roundi(downed_timer)
	])

func try_stabilize(medic: PlayerController) -> bool:
	if not is_downed or is_stabilized:
		return false
	if not EconomyManager.try_spend({"meds": 1}):
		EconomyManager.status_message.emit("Нет химии/аптечки для стабилизации бойца!")
		return false
	is_stabilized = true
	var bonus: float = STABILIZE_BONUS_DEFAULT
	if medic != null and medic.resident_data != null and medic.resident_data.resident_name.contains("Марина"):
		if GameManager.has_flag("field_surgery_done"):
			bonus = STABILIZE_BONUS_MARINA
	downed_timer += bonus
	EconomyManager.status_message.emit("%s стабилизирован (+%d с). Вынесите его к лифту!" % [
		_get_display_name(),
		roundi(bonus)
	])
	return true

func _physics_process(delta: float) -> void:
	if body == null or GameManager.is_game_over:
		return
	if is_downed:
		_process_downed(delta)
		return
	if is_leader:
		return
	_fire_timer = maxf(0.0, _fire_timer - delta)
	_process_ai_movement(delta)
	_process_ai_combat()

func _process_downed(delta: float) -> void:
	if being_carried_by != null and is_instance_valid(being_carried_by):
		body.global_position = being_carried_by.global_position + Vector3(0.0, 0.4, 0.0)
	downed_timer -= delta
	if downed_timer <= 0.0:
		is_downed = false
		downed_state_changed.emit(body, false)
		member_died.emit(body)

func _process_ai_movement(delta: float) -> void:
	var leader: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	var dest: Vector3 = body.global_position
	var want_sprint: bool = false

	match current_command:
		Command.FOLLOW:
			if leader != null:
				dest = leader.global_position
				want_sprint = leader.is_sprinting and body.global_position.distance_to(dest) > 4.5
				body.set_flashlight_enabled(leader.flashlight.visible)
		Command.HOLD:
			dest = hold_position
		Command.INTERACT:
			if is_instance_valid(interact_target):
				dest = interact_target.global_position
				if body.global_position.distance_to(dest) <= 2.0 and interact_target.has_method("interact"):
					interact_target.call("interact", body)
					current_command = Command.FOLLOW
		Command.RETREAT:
			dest = evac_position
			want_sprint = true

	if body.global_position.distance_to(dest) <= FOLLOW_STOP_DIST and current_command == Command.FOLLOW:
		body.velocity.x = move_toward(body.velocity.x, 0.0, body.config.acceleration * delta)
		body.velocity.z = move_toward(body.velocity.z, 0.0, body.config.acceleration * delta)
		body.move_and_slide()
		return

	nav_agent.target_position = dest
	if nav_agent.is_navigation_finished():
		return
	var next_pos: Vector3 = nav_agent.get_next_path_position()
	var dir: Vector3 = next_pos - body.global_position
	dir.y = 0.0
	if dir.length_squared() > 0.01:
		dir = dir.normalized()
		var spd: float = body.config.move_speed * (body.resident_data.raid_speed_mult if body.resident_data != null else 1.0)
		if want_sprint:
			spd *= body.config.sprint_speed_mult
		body.velocity.x = move_toward(body.velocity.x, dir.x * spd, body.config.acceleration * delta)
		body.velocity.z = move_toward(body.velocity.z, dir.z * spd, body.config.acceleration * delta)
		var target_yaw: float = atan2(-dir.x, -dir.z)
		body.visual_pivot.rotation.y = lerp_angle(body.visual_pivot.rotation.y, target_yaw, body.config.rotation_speed * delta)
	body.move_and_slide()

func _process_ai_combat() -> void:
	if _fire_timer > 0.0 or body.is_carrying_heavy:
		return
	if EconomyManager.get_amount("ammo") <= 0:
		return
	var target: Node3D = _find_nearest_enemy()
	if target == null:
		return
	var to_enemy: Vector3 = target.global_position - body.global_position
	to_enemy.y = 0.0
	if to_enemy.length() > AUTO_FIRE_RANGE:
		return
	if EconomyManager.try_spend({"ammo": 1}):
		_fire_timer = body.weapon_config.fire_cooldown * 1.4
		AudioManager.play_sfx("shot", -6.0)
		GameManager.emit_noise(body.global_position, ExpeditionManager.config.shot_noise_radius)
		if target.has_method("take_damage"):
			var mult: float = body.resident_data.raid_damage_mult if body.resident_data != null else 1.0
			target.call("take_damage", roundi(float(body.weapon_config.shot_damage) * mult))

func _find_nearest_enemy() -> Node3D:
	var best: Node3D = null
	var best_dist: float = INF
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var enemy: Node3D = node as Node3D
		if enemy == null or absf(enemy.global_position.y - body.global_position.y) > 2.0:
			continue
		var d: float = body.global_position.distance_to(enemy.global_position)
		if d < best_dist:
			best_dist = d
			best = enemy
	return best

func _get_display_name() -> String:
	if body != null and body.resident_data != null:
		return body.resident_data.resident_name
	return "Боец отряда"
