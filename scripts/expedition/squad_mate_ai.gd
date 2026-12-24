class_name SquadMateAI
extends Node

## Тактический и лорный ИИ ведомого бойца отряда вылазки (Godot 4.8, канон v19.0).
## Адаптивная скорость, плавная навигация без рывков, обход косяков дверей (whisker-сенсоры),
## формации (клин / тыловое прикрытие), световой протокол (Одержимые / Ламповики) и спасение DOWNED.

signal downed_state_changed(member: PlayerController, is_downed: bool)
signal member_died(member: PlayerController)

enum Command {
	FOLLOW,     ## Z — «За мной» (формация клин / тыловое прикрытие, синхронный стелс)
	HOLD,       ## X — «Держать позицию» (занятие ближайшего укрытия, круговая оборона)
	INTERACT,   ## C — «Взаимодействовать / Тащить» (профильный специалист или носильщик)
	RETREAT,    ## V — «Отход к лифту!» (спринт к эвакуации с выносом раненых)
	CARRY_DUO,  ## Позади ведущего при переносе HeavyCargoDuo
}

const DOWNED_BASE_TIME: float = 90.0
const STABILIZE_BONUS_DEFAULT: float = 60.0
const STABILIZE_BONUS_MARINA: float = 75.0
const SLOT_ARRIVE_DIST: float = 0.75
const SPRINT_CATCHUP_DIST: float = 3.6
const TELEPORT_RECOVER_DIST: float = 40.0
const AUTO_FIRE_RANGE: float = 12.5
const LIGHT_SUPPRESS_RANGE: float = 11.0

var body: PlayerController
var nav_agent: NavigationAgent3D
var is_leader: bool = false
var formation_slot: int = 1 # 1 = левый фланг / второй в колонне, 2 = правый фланг / замыкающий тыл
var current_command: Command = Command.FOLLOW
var hold_position: Vector3 = Vector3.ZERO
var evac_position: Vector3 = Vector3.ZERO
var interact_target: Node3D = null

var is_downed: bool = false
var downed_timer: float = 0.0
var is_stabilized: bool = false
var being_carried_by: PlayerController = null
var carrying_target: PlayerController = null

var _fire_timer: float = 0.0
var _rear_scan_phase: float = 0.0
var _last_nav_target: Vector3 = Vector3(INF, INF, INF)
var _stuck_timer: float = 0.0
var _last_check_pos: Vector3 = Vector3.ZERO
var _cached_cover_pos: Vector3 = Vector3.ZERO
var _has_cover: bool = false
var _last_leader_move_dir: Vector3 = Vector3.FORWARD
var _flashlight_dodge_delay: float = 0.0
var _current_dodge_threshold: float = 0.9
var _dodge_side_sign: float = 1.0
var _anchored_follow_pos: Vector3 = Vector3.ZERO
var _has_anchored_pos: bool = false

func _ready() -> void:
	body = get_parent() as PlayerController
	assert(body != null, "SquadMateAI должен быть дочерним узлом PlayerController!")
	nav_agent = body.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if nav_agent == null:
		nav_agent = NavigationAgent3D.new()
		nav_agent.name = "NavigationAgent3D"
		body.add_child(nav_agent)
	nav_agent.path_desired_distance = 0.85
	nav_agent.target_desired_distance = 0.85
	nav_agent.path_max_distance = 2.0
	nav_agent.avoidance_enabled = false
	_last_check_pos = body.global_position

func set_leader_mode(active: bool) -> void:
	is_leader = active
	_last_nav_target = Vector3(INF, INF, INF)
	_stuck_timer = 0.0
	_has_anchored_pos = false
	_flashlight_dodge_delay = 0.0
	if body != null:
		body.is_input_locked = not active or is_downed
		body.is_sprinting = false
	if active:
		body.add_to_group("player")
	else:
		if body.is_in_group("player"):
			body.remove_from_group("player")

func set_command(cmd: Command, target_pos: Vector3 = Vector3.ZERO, target_node: Node3D = null) -> void:
	current_command = cmd
	_has_cover = false
	_last_nav_target = Vector3(INF, INF, INF)
	_stuck_timer = 0.0
	if cmd == Command.HOLD:
		hold_position = target_pos if target_pos != Vector3.ZERO else body.global_position
		_find_tactical_cover(hold_position)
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
	drop_carried_mate()
	body.is_input_locked = true
	body.is_sprinting = false
	body.velocity = Vector3.ZERO
	downed_state_changed.emit(body, true)
	EconomyManager.status_message.emit("%s без сознания! %d с до гибели — стабилизируйте аптечкой или несите в лифт!" % [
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
	EconomyManager.status_message.emit("%s стабилизирован (+%d с). Вынесите его в лифт!" % [
		_get_display_name(),
		roundi(bonus)
	])
	return true

func pickup_downed_mate(target_mate: PlayerController) -> bool:
	if target_mate == null or target_mate == body or carrying_target != null:
		return false
	if body.resident_data != null and not body.resident_data.can_carry_heavy:
		return false
	var target_ai: SquadMateAI = target_mate.get_node_or_null("SquadMateAI") as SquadMateAI
	if target_ai == null or not target_ai.is_downed or target_ai.being_carried_by != null:
		return false
	target_ai.being_carried_by = body
	carrying_target = target_mate
	body.is_carrying_heavy = true
	EconomyManager.status_message.emit("%s взвалил раненого (%s) на плечо!" % [
		_get_display_name(),
		target_ai._get_display_name()
	])
	return true

func drop_carried_mate() -> void:
	if carrying_target != null and is_instance_valid(carrying_target):
		var target_ai: SquadMateAI = carrying_target.get_node_or_null("SquadMateAI") as SquadMateAI
		if target_ai != null:
			target_ai.being_carried_by = null
	carrying_target = null
	if body != null:
		body.is_carrying_heavy = false

func _physics_process(delta: float) -> void:
	if body == null or GameManager.is_game_over:
		return
	if is_downed:
		_process_downed(delta)
		return
	if is_leader:
		return

	_fire_timer = maxf(0.0, _fire_timer - delta)
	_rear_scan_phase += delta * 2.2

	var threat: Node3D = _find_nearest_enemy()
	var lampovik: Node3D = _find_nearest_in_group("lampoviki", 14.0)
	var parasite: Node3D = _find_demid_parasite_target()

	_update_tactical_flashlight(lampovik, threat)
	_process_medic_and_rescue_ai(threat)
	_process_tactical_movement(delta, threat, parasite)
	_process_tactical_aim_and_combat(threat, parasite)

func _process_downed(delta: float) -> void:
	if being_carried_by != null and is_instance_valid(being_carried_by):
		var back_dir: Vector3 = being_carried_by.visual_pivot.global_transform.basis.z.normalized()
		body.global_position = being_carried_by.global_position + back_dir * 0.7 + Vector3(0.0, 0.35, 0.0)
	downed_timer -= delta
	if downed_timer <= 0.0:
		is_downed = false
		if being_carried_by != null and is_instance_valid(being_carried_by):
			var carrier_ai: SquadMateAI = being_carried_by.get_node_or_null("SquadMateAI") as SquadMateAI
			if carrier_ai != null:
				carrier_ai.drop_carried_mate()
		downed_state_changed.emit(body, false)
		member_died.emit(body)
func _update_tactical_flashlight(lampovik: Node3D, threat: Node3D) -> void:
	var leader: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	if lampovik != null:
		body.set_flashlight_enabled(false)
		return
	if threat != null and body.global_position.distance_to(threat.global_position) <= LIGHT_SUPPRESS_RANGE:
		body.set_flashlight_enabled(true)
		return
	if leader != null and current_command == Command.FOLLOW:
		body.set_flashlight_enabled(leader.flashlight.visible)

func _process_medic_and_rescue_ai(threat: Node3D) -> void:
	for node: Node in get_tree().get_nodes_in_group("squad_members"):
		var mate: PlayerController = node as PlayerController
		if mate == null or mate == body:
			continue
		var m_ai: SquadMateAI = mate.get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai == null or not m_ai.is_downed:
			continue
		if body.global_position.distance_to(mate.global_position) <= 2.2:
			if not m_ai.is_stabilized:
				m_ai.try_stabilize(body)
			if current_command == Command.RETREAT and carrying_target == null and threat == null:
				pickup_downed_mate(mate)
			return

func _process_tactical_movement(delta: float, threat: Node3D, parasite: Node3D) -> void:
	if not body.is_on_floor():
		body.velocity.y -= 18.0 * delta

	var leader: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	if leader != null and current_command == Command.FOLLOW:
		body.set_crouching(leader.is_crouching)
	elif current_command == Command.RETREAT:
		body.set_crouching(false)

	var dest: Vector3 = body.global_position
	var want_sprint: bool = false

	if parasite != null and current_command != Command.RETREAT:
		dest = parasite.global_position
		want_sprint = true
	else:
		match current_command:
			Command.FOLLOW:
				var rescue_target: PlayerController = _find_unattended_downed_mate()
				if rescue_target != null and threat == null:
					dest = rescue_target.global_position
					want_sprint = true
				elif leader != null:
					var dist_to_leader: float = _flat_dist(body.global_position, leader.global_position)
					# Защита от застревания в другом крыле сектора при глубоком разрыве
					if dist_to_leader > TELEPORT_RECOVER_DIST:
						body.global_position = leader.global_position - (-leader.visual_pivot.global_transform.basis.z).normalized() * 2.0
						_last_nav_target = Vector3(INF, INF, INF)
						return
					dest = _compute_formation_slot_position(leader, delta)
					var dist_to_slot: float = _flat_dist(body.global_position, dest)
					want_sprint = (leader.is_sprinting or dist_to_slot > SPRINT_CATCHUP_DIST) and not body.is_carrying_heavy
			Command.HOLD:
				if threat != null and not _has_cover:
					_find_tactical_cover(hold_position, threat.global_position)
				dest = _cached_cover_pos if _has_cover else hold_position
				want_sprint = _flat_dist(body.global_position, dest) > 4.0
			Command.INTERACT:
				if is_instance_valid(interact_target):
					dest = interact_target.global_position
					want_sprint = _flat_dist(body.global_position, dest) > 3.5
					if _flat_dist(body.global_position, dest) <= 2.1 and interact_target.has_method("interact"):
						interact_target.call("interact", body)
						current_command = Command.FOLLOW
			Command.CARRY_DUO:
				var duo_leader: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
				if duo_leader != null:
					var forward: Vector3 = -duo_leader.visual_pivot.global_transform.basis.z
					forward.y = 0.0
					if forward.length_squared() > 0.001:
						dest = duo_leader.global_position - forward.normalized() * 1.6
					else:
						dest = duo_leader.global_position
			Command.RETREAT:
				dest = evac_position
				want_sprint = not body.is_carrying_heavy

	var sep_vec: Vector3 = _compute_squad_separation()
	var dist_to_dest: float = _flat_dist(body.global_position, dest)
	if dist_to_dest <= SLOT_ARRIVE_DIST and sep_vec.length_squared() < 0.01:
		body.is_sprinting = false
		_stuck_timer = 0.0
		body.velocity.x = move_toward(body.velocity.x, 0.0, body.config.acceleration * 1.5 * delta)
		body.velocity.z = move_toward(body.velocity.z, 0.0, body.config.acceleration * 1.5 * delta)
		body.move_and_slide()
		return

	# Пересчитываем путь только если цель заметно сдвинулась (> 1.1 м) — убирает дергание каждый кадр
	if _flat_dist(_last_nav_target, dest) > 1.1:
		nav_agent.target_position = dest
		_last_nav_target = dest

	var next_pos: Vector3 = dest
	if not nav_agent.is_navigation_finished():
		var candidate_pos: Vector3 = nav_agent.get_next_path_position()
		if _flat_dist(candidate_pos, body.global_position) > 0.25:
			next_pos = candidate_pos

	var dir := Vector3(next_pos.x - body.global_position.x, 0.0, next_pos.z - body.global_position.z)
	if dir.length_squared() < 0.001:
		dir = Vector3(dest.x - body.global_position.x, 0.0, dest.z - body.global_position.z)

	if dir.length_squared() > 0.001 or sep_vec.length_squared() > 0.001:
		var base_dir: Vector3 = dir.normalized() if dir.length_squared() > 0.001 else Vector3.ZERO
		dir = _apply_doorway_whiskers((base_dir + sep_vec * 1.4).normalized())
		var char_mult: float = body.resident_data.raid_speed_mult if body.resident_data != null else 1.0
		var heavy_mult: float = 0.50 if current_command == Command.CARRY_DUO else (0.65 if body.is_carrying_heavy else 1.0)
		var stance_mult: float = body.config.sprint_speed_mult if want_sprint else (body.config.crouch_speed_mult if body.is_crouching else 1.0)
		# Небольшой бонус +8% при догоне слота, чтобы ведомые не отставали от Лидера
		var catchup_mult: float = 1.08 if current_command == Command.FOLLOW else 1.0
		var spd: float = body.config.move_speed * char_mult * heavy_mult * stance_mult * catchup_mult
		body.is_sprinting = want_sprint

		var accel: float = body.config.acceleration * 1.6
		body.velocity.x = move_toward(body.velocity.x, dir.x * spd, accel * delta)
		body.velocity.z = move_toward(body.velocity.z, dir.z * spd, accel * delta)

		if threat == null and parasite == null:
			var look_dir: Vector3 = dir
			if formation_slot == 2 and current_command == Command.FOLLOW and sin(_rear_scan_phase) > 0.45:
				look_dir = -dir
			var target_yaw: float = atan2(-look_dir.x, -look_dir.z)
			body.visual_pivot.rotation.y = lerp_angle(body.visual_pivot.rotation.y, target_yaw, body.config.rotation_speed * delta)

	body.move_and_slide()
	_monitor_stuck(delta, dest)

func _apply_doorway_whiskers(forward_dir: Vector3) -> Vector3:
	# Боковые лучи-усы помогают напарникам не цепляться за косяки дверей 3.6 м
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	var origin: Vector3 = body.global_position + Vector3.UP * 0.9
	var left_dir: Vector3 = forward_dir.rotated(Vector3.UP, deg_to_rad(32.0))
	var right_dir: Vector3 = forward_dir.rotated(Vector3.UP, deg_to_rad(-32.0))

	var hit_left: bool = not space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + left_dir * 1.35, 1, [body.get_rid()])).is_empty()
	var hit_right: bool = not space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + right_dir * 1.35, 1, [body.get_rid()])).is_empty()

	if hit_left and not hit_right:
		return (forward_dir + right_dir * 0.65).normalized()
	if hit_right and not hit_left:
		return (forward_dir + left_dir * 0.65).normalized()
	return forward_dir

func _monitor_stuck(delta: float, dest: Vector3) -> void:
	if _flat_dist(body.global_position, _last_check_pos) < 0.15:
		_stuck_timer += delta
		if _stuck_timer >= 1.2:
			_stuck_timer = 0.0
			_last_nav_target = Vector3(INF, INF, INF)
			nav_agent.target_position = dest
	else:
		_stuck_timer = 0.0
	_last_check_pos = body.global_position

func _flat_dist(a: Vector3, b: Vector3) -> float:
	var dx: float = a.x - b.x
	var dz: float = a.z - b.z
	return sqrt(dx * dx + dz * dz)

func _compute_formation_slot_position(leader: PlayerController, delta: float) -> Vector3:
	var leader_vel := Vector3(leader.velocity.x, 0.0, leader.velocity.z)
	var leader_moving: bool = leader_vel.length_squared() > 0.35

	if leader_moving:
		_last_leader_move_dir = leader_vel.normalized()
		var forward: Vector3 = _last_leader_move_dir
		var right: Vector3 = Vector3(-forward.z, 0.0, forward.x)
		var is_wide_space: bool = _is_open_hall_around(leader.global_position)
		var side_sign: float = -1.0 if formation_slot == 1 else 1.0

		if is_wide_space:
			_anchored_follow_pos = leader.global_position - forward * 1.9 + right * (2.3 * side_sign)
		elif formation_slot == 1:
			_anchored_follow_pos = leader.global_position - forward * 1.9 + right * 1.15
		else:
			_anchored_follow_pos = leader.global_position - forward * 3.2 - right * 1.15
		_has_anchored_pos = true
		_flashlight_dodge_delay = 0.0
		return _anchored_follow_pos

	if not _has_anchored_pos:
		var forward: Vector3 = _last_leader_move_dir
		var right: Vector3 = Vector3(-forward.z, 0.0, forward.x)
		var side_sign: float = -1.0 if formation_slot == 1 else 1.0
		_anchored_follow_pos = leader.global_position - forward * 2.0 + right * (1.8 * side_sign)
		_has_anchored_pos = true

	# Если Лидер стоит и светит фонариком прямо на напарника — после задержки 0.38 с сдвигаем якорь в сторону
	_try_shift_anchor_from_flashlight(leader, delta)
	return _anchored_follow_pos

func _try_shift_anchor_from_flashlight(leader: PlayerController, delta: float) -> void:
	if leader == null or leader.flashlight == null or not leader.flashlight.visible:
		_flashlight_dodge_delay = 0.0
		return

	var light_pos: Vector3 = leader.flashlight.global_position
	var light_dir: Vector3 = -leader.flashlight.global_transform.basis.z
	light_dir.y = 0.0
	if light_dir.length_squared() < 0.001:
		return
	light_dir = light_dir.normalized()

	var to_mate := Vector3(body.global_position.x - light_pos.x, 0.0, body.global_position.z - light_pos.z)
	var dist: float = to_mate.length()
	if dist < 0.2 or dist > 10.5:
		_flashlight_dodge_delay = 0.0
		return

	var cos_angle: float = light_dir.dot(to_mate / dist)
	if cos_angle > 0.90:
		if _flashlight_dodge_delay == 0.0:
			var side_cross: float = light_dir.x * to_mate.z - light_dir.z * to_mate.x
			_dodge_side_sign = 1.0 if side_cross >= 0.0 else -1.0
			_current_dodge_threshold = randf_range(0.5, 1.5)
		_flashlight_dodge_delay += delta
		if _flashlight_dodge_delay >= _current_dodge_threshold:
			var beam_right := Vector3(-light_dir.z, 0.0, light_dir.x)
			var flank_target: Vector3 = leader.global_position + beam_right * (_dodge_side_sign * 3.0) - light_dir * 0.4
			var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
			var q := PhysicsRayQueryParameters3D.create(
				leader.global_position + Vector3.UP * 0.9,
				flank_target + Vector3.UP * 0.9,
				1,
				[leader.get_rid(), body.get_rid()]
			)
			var hit: Dictionary = space.intersect_ray(q)
			if hit.is_empty():
				_anchored_follow_pos = flank_target
			else:
				_anchored_follow_pos = body.global_position + beam_right * (_dodge_side_sign * 3.8)
			_flashlight_dodge_delay = 0.0
	else:
		_flashlight_dodge_delay = 0.0


func _is_open_hall_around(pos: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	var angles: Array[float] = [0.0, 90.0, 180.0, 270.0]
	for angle_deg: float in angles:
		var rad: float = deg_to_rad(angle_deg)
		var ray_dir := Vector3(cos(rad), 0.0, sin(rad))
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.0, pos + Vector3.UP * 1.0 + ray_dir * 7.5, 1, [body.get_rid()])
		if not space.intersect_ray(q).is_empty():
			return false
	return true

func _compute_squad_separation() -> Vector3:
	var push := Vector3.ZERO
	var min_spacing: float = 1.55
	for node: Node in get_tree().get_nodes_in_group("squad_members"):
		var other: PlayerController = node as PlayerController
		if other == null or other == body:
			continue
		var diff := Vector3(body.global_position.x - other.global_position.x, 0.0, body.global_position.z - other.global_position.z)
		var dist: float = diff.length()
		if dist < min_spacing:
			if dist < 0.05:
				var side: float = -1.0 if formation_slot == 1 else 1.0
				push += Vector3(side, 0.0, 0.5).normalized()
			else:
				push += (diff / dist) * ((min_spacing - dist) / min_spacing)
	return push

func _find_tactical_cover(anchor: Vector3, threat_pos: Vector3 = Vector3.ZERO) -> void:
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	var side_offset := Vector3((-2.4 if formation_slot == 1 else 2.4), 0.0, 0.0)
	var best_pos: Vector3 = anchor + side_offset
	var best_score: float = -INF

	# Собираем позиции, которые уже заняли другие члены отряда
	var taken_positions: Array[Vector3] = []
	for node: Node in get_tree().get_nodes_in_group("squad_members"):
		var mate: PlayerController = node as PlayerController
		if mate == null or mate == body:
			continue
		var m_ai: SquadMateAI = mate.get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai != null and m_ai._has_cover:
			taken_positions.append(m_ai._cached_cover_pos)
		else:
			taken_positions.append(mate.global_position)

	for i: int in range(12):
		var angle: float = float(i) * (TAU / 12.0) + (0.25 if formation_slot == 2 else 0.0)
		var radius: float = 3.2 if formation_slot == 1 else 4.4
		var probe: Vector3 = anchor + Vector3(cos(angle), 0.0, sin(angle)) * radius

		# Штрафуем точки ближе 2.4 м к позиции или укрытию напарника
		var crowded: bool = false
		for taken: Vector3 in taken_positions:
			if _flat_dist(probe, taken) < 2.4:
				crowded = true
				break
		if crowded:
			continue

		var score: float = 0.0
		if threat_pos != Vector3.ZERO:
			var q := PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 0.9, threat_pos + Vector3.UP * 0.9, 1, [body.get_rid()])
			var hit: Dictionary = space.intersect_ray(q)
			score = 12.0 if not hit.is_empty() else -probe.distance_to(threat_pos)
		else:
			score = -absf(probe.x - (anchor.x + side_offset.x))

		if score > best_score:
			best_score = score
			best_pos = probe

	_cached_cover_pos = best_pos
	_has_cover = true

func _process_tactical_aim_and_combat(threat: Node3D, parasite: Node3D) -> void:
	var target: Node3D = parasite if parasite != null else threat
	if target == null:
		return

	var to_target: Vector3 = target.global_position - body.global_position
	to_target.y = 0.0
	var dist: float = to_target.length()
	if dist > 0.05:
		var look_dir: Vector3 = to_target / dist
		var yaw: float = atan2(-look_dir.x, -look_dir.z)
		body.visual_pivot.rotation.y = yaw

	if _fire_timer > 0.0 or body.is_carrying_heavy or dist > AUTO_FIRE_RANGE:
		return
	if EconomyManager.get_amount("ammo") <= 1:
		return
	if EconomyManager.try_spend({"ammo": 1}):
		_fire_timer = body.weapon_config.fire_cooldown * 1.45
		AudioManager.play_sfx("shot", -6.0)
		GameManager.emit_noise(body.global_position, ExpeditionManager.config.shot_noise_radius)
		if target.has_method("take_damage"):
			var mult: float = body.resident_data.raid_damage_mult if body.resident_data != null else 1.0
			target.call("take_damage", roundi(float(body.weapon_config.shot_damage) * mult))

func _find_unattended_downed_mate() -> PlayerController:
	for node: Node in get_tree().get_nodes_in_group("squad_members"):
		var mate: PlayerController = node as PlayerController
		if mate == null or mate == body:
			continue
		var m_ai: SquadMateAI = mate.get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai != null and m_ai.is_downed and not m_ai.is_stabilized:
			return mate
	return null

func _find_demid_parasite_target() -> Node3D:
	if body.resident_data == null or not body.resident_data.ignore_fused_mines:
		return null
	var betonoed: Node3D = _find_nearest_in_group("betonoeds", 16.0)
	if betonoed != null:
		return betonoed
	return _find_nearest_in_group("ironeaters", 16.0)

func _find_nearest_enemy() -> Node3D:
	return _find_nearest_in_group("enemies", 16.0)

func _find_nearest_in_group(group_name: String, max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_dist: float = max_dist
	for node: Node in get_tree().get_nodes_in_group(group_name):
		var target: Node3D = node as Node3D
		if target == null or absf(target.global_position.y - body.global_position.y) > 2.2:
			continue
		var d: float = body.global_position.distance_to(target.global_position)
		if d < best_dist:
			best_dist = d
			best = target
	return best

func _get_display_name() -> String:
	if body != null and body.resident_data != null:
		return body.resident_data.resident_name
	return "Боец отряда"
