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
	DRIVE,
	GUARD,
	CARRY_DUO,  ## Позади ведущего при переносе HeavyCargoDuo
}

const DOWNED_BASE_TIME: float = 90.0
const STABILIZE_BONUS_DEFAULT: float = 60.0
const STABILIZE_BONUS_MARINA: float = 75.0
const SLOT_ARRIVE_DIST: float = 0.75
const SPRINT_CATCHUP_DIST: float = 3.6
var _regrouping := false
const AUTO_FIRE_RANGE: float = 12.5
const LIGHT_SUPPRESS_RANGE: float = 11.0

var body: PlayerController
var nav_agent: NavigationAgent3D
var is_leader: bool = false
var formation_slot: int = 1 # 1 = левый фланг / второй в колонне, 2 = правый фланг / замыкающий тыл
var current_command: Command = Command.FOLLOW
var hold_position: Vector3 = Vector3.ZERO
var evac_position: Vector3 = Vector3.ZERO
var search_origin := Vector3.INF
var task_left := 0.0
var interact_target: Node3D = null

var is_downed: bool = false
var downed_timer: float = 0.0
var is_stabilized: bool = false
var being_carried_by: PlayerController = null
var carrying_target: PlayerController = null

var awareness:=preload("res://scripts/expedition/squad_awareness.gd").new()
var work_time:=0.0
var aid_time:=0.0
var _fire_timer: float = 0.0
var _travel_sample := Vector3.ZERO
var _travel_heading := Vector3.ZERO
var _travel_time := 0.0
var _last_nav_target: Vector3 = Vector3(INF, INF, INF)
var _stuck_timer: float = 0.0
var _blocked_retries := 0
var _retry_wait := 0.0
var _blocked_dest := Vector3.INF
var _last_check_pos: Vector3 = Vector3.ZERO
var _cached_cover_pos: Vector3 = Vector3.ZERO
var _has_cover: bool = false
var _last_leader_move_dir: Vector3 = Vector3.FORWARD
var _flashlight_dodge_delay: float = 0.0
var _dodge_cooldown := 0.0
var _clearing_beam := false
var _anchored_follow_pos: Vector3 = Vector3.ZERO
var _has_anchored_pos: bool = false

func _ready() -> void:
	body = get_parent() as PlayerController
	awareness.setup(body)
	GameManager.noise_made.connect(_hear_noise)
	assert(body != null, "SquadMateAI должен быть дочерним узлом PlayerController!")
	nav_agent = body.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if nav_agent == null:
		nav_agent = NavigationAgent3D.new()
		nav_agent.name = "NavigationAgent3D"
		body.add_child(nav_agent)
	nav_agent.path_search_max_polygons = ExpeditionSector.ROUTE_SEARCH_LIMIT
	nav_agent.path_desired_distance = 0.85
	nav_agent.target_desired_distance = 0.85
	nav_agent.path_max_distance = 2.0
	nav_agent.avoidance_enabled = false
	_last_check_pos = body.global_position

func _hear_noise(at: Vector3, radius: float) -> void:
	if not is_leader and not is_downed: awareness.noise(at,radius,body)

func set_leader_mode(active: bool) -> void:
	_regrouping=false
	is_leader = active
	_last_nav_target = Vector3(INF, INF, INF)
	_stuck_timer = 0.0
	_blocked_retries = 0
	_retry_wait = 0.0
	_blocked_dest = Vector3.INF
	_has_anchored_pos = false
	_clearing_beam = false
	_dodge_cooldown = 0.0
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
	interact_target = null
	search_origin = Vector3.INF
	task_left = 25.0
	work_time=0
	_regrouping=false
	current_command = cmd
	_clearing_beam = false
	_dodge_cooldown = 0
	_flashlight_dodge_delay = 0
	_has_cover = false
	_last_nav_target = Vector3(INF, INF, INF)
	_stuck_timer = 0.0
	_blocked_retries = 0
	_retry_wait = 0.0
	_blocked_dest = Vector3.INF
	if cmd in [Command.HOLD, Command.GUARD, Command.DRIVE]:
		hold_position = target_pos if target_pos != Vector3.ZERO else body.global_position
		if cmd == Command.GUARD:
			_find_tactical_cover(hold_position)
	elif cmd == Command.RETREAT:
		evac_position = target_pos
	elif cmd == Command.INTERACT:
		interact_target = target_node

func enter_downed() -> void:
	if is_downed or body._is_dead or body.get_life_state()==PlayerController.LifeState.RESCUED or body.is_queued_for_deletion():
		return
	is_downed = true
	body.current_hp = 0
	body.clear_combat_transients()
	set_command(Command.FOLLOW)
	AudioManager.play_sfx("downed",-6.0)
	for cargo in get_tree().get_nodes_in_group("heavy_cargo"):
		cargo.drop_if_carrier(body)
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
	if not is_downed or is_stabilized or body.get_life_state()!=PlayerController.LifeState.DOWNED or not is_instance_valid(medic) or not medic._can_act() or medic.is_carrying_heavy:
		return false
	is_stabilized = true
	if not EconomyManager.try_spend({"meds": 1}):
		is_stabilized = false
		EconomyManager.status_message.emit("Нет химии/аптечки для стабилизации бойца!")
		return false
	AudioManager.play_at("stabilize",body.global_position,-8.0,14.0)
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
	if not is_instance_valid(target_mate) or target_mate == body or not body._can_act() or carrying_target != null or body.is_carrying_heavy:
		return false
	if body.resident_data != null and not body.resident_data.can_carry_heavy:
		return false
	var target_ai: SquadMateAI = target_mate.get_node_or_null("SquadMateAI") as SquadMateAI
	if target_ai == null or target_mate.get_life_state()!=PlayerController.LifeState.DOWNED or target_mate.is_queued_for_deletion() or target_ai.being_carried_by != null:
		return false
	target_ai.being_carried_by = body
	_reset_heading()
	carrying_target = target_mate
	AudioManager.play_at("pickup",body.global_position,-10.0,12.0)
	body.is_carrying_heavy = true
	EconomyManager.status_message.emit("%s взвалил раненого (%s) на плечо!" % [
		_get_display_name(),
		target_ai._get_display_name()
	])
	return true

func drop_carried_mate() -> void:
	if carrying_target != null and is_instance_valid(carrying_target):
		carrying_target.global_position = body.global_position + body.visual_pivot.global_basis.z * 0.9
		var target_ai: SquadMateAI = carrying_target.get_node_or_null("SquadMateAI") as SquadMateAI
		if target_ai != null:
			target_ai.being_carried_by = null
	carrying_target = null
	if body != null:
		body.is_carrying_heavy = false

func release_carry_links() -> void:
	if is_instance_valid(being_carried_by):
		var carrier_ai := being_carried_by.get_node_or_null("SquadMateAI") as SquadMateAI
		if carrier_ai != null and carrier_ai.carrying_target==body:
			carrier_ai.drop_carried_mate()
	being_carried_by = null
	if is_instance_valid(carrying_target):
		drop_carried_mate()

func _physics_process(delta: float) -> void:
	_fire_timer = maxf(0.0,_fire_timer-delta)
	if body == null or body.is_queued_for_deletion() or GameManager.is_game_over or body.get_life_state() in [PlayerController.LifeState.DEAD, PlayerController.LifeState.RESCUED]:
		return
	if is_downed:
		_process_downed(delta)
		return
	if current_command == Command.CARRY_DUO and not body.is_carrying_heavy:
		set_command(Command.FOLLOW)
	if is_leader:
		return
	if DialogueManager.is_dialogue_active or body.has_meta("monster_stunned") or body.has_meta("fused_grabbed_by"):
		body.velocity = Vector3.ZERO
		return

	var threat: Node3D = _find_nearest_enemy()
	awareness.track(body,threat,delta)
	aid_time=maxf(0,aid_time-delta)
	var lampovik: Node3D = _find_nearest_in_group("lampoviki", 14.0)
	var parasite: Node3D = _find_demid_parasite_target()

	_update_tactical_flashlight(lampovik, threat)
	if current_command in [Command.FOLLOW,Command.RETREAT,Command.HOLD,Command.GUARD]:
		_process_medic_and_rescue_ai(threat)
	_process_tactical_movement(delta, threat, parasite)
	AudioManager.movement_foley(body,delta)
	_process_tactical_aim_and_combat(threat, parasite)

func _process_downed(delta: float) -> void:
	if not is_downed or body.get_life_state()!=PlayerController.LifeState.DOWNED or body.is_queued_for_deletion(): return
	if being_carried_by != null and is_instance_valid(being_carried_by):
		# The downed clip extends from the feet along local +Z. Centre it across the shoulders.
		var pivot := being_carried_by.visual_pivot
		body.visual_pivot.global_rotation.y = pivot.global_rotation.y + PI / 2
		body.global_position = being_carried_by.global_position + Vector3.UP * 1.24 - pivot.global_basis.x * 0.82 + pivot.global_basis.z * 0.16
	downed_timer = maxf(0.0,downed_timer-delta)
	if downed_timer <= 0.0 and body.mark_dead():
		is_downed = false
		downed_state_changed.emit(body, false)
		member_died.emit(body)
func _update_tactical_flashlight(lampovik: Node3D, threat: Node3D) -> void:
	var leader: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	if lampovik != null:
		body.set_flashlight_enabled(false)
		return
	if threat != null and body.global_position.distance_to(threat.global_position) <= LIGHT_SUPPRESS_RANGE:
		body.set_flashlight_enabled(not threat in get_tree().get_nodes_in_group("slimeneeks"))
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
			if body.is_carrying_heavy:
				continue
			if not m_ai.is_stabilized and m_ai.try_stabilize(body):
				aid_time=1.5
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

	if parasite != null and current_command == Command.FOLLOW and not body.is_carrying_heavy:
		dest = parasite.global_position
		want_sprint = true
	else:
		match current_command:
			Command.FOLLOW:
				var rescue_target: PlayerController = _find_unattended_downed_mate()
				if rescue_target != null and threat == null and not body.is_carrying_heavy:
					dest = rescue_target.global_position
					want_sprint = true
				elif leader != null:
					var dist_to_leader: float = _flat_dist(body.global_position, leader.global_position)
					# Regain line of sight before trying to take a flank around a corner.
					if dist_to_leader>5.2 or (dist_to_leader>3.8 and not _has_clear_reach(leader.global_position)):
						_regrouping=true
					elif dist_to_leader<3.35 and _has_clear_reach(leader.global_position):
						_regrouping=false
					if _regrouping:
						_clearing_beam=false
						_has_anchored_pos=false
						dest=leader.global_position
					else:
						dest = _compute_formation_slot_position(leader, delta)
					var dist_to_slot: float = _flat_dist(body.global_position, dest)
					want_sprint = (_regrouping or leader.is_sprinting or dist_to_slot > SPRINT_CATCHUP_DIST) and not body.is_carrying_heavy
			Command.DRIVE, Command.HOLD:
				dest = hold_position
			Command.GUARD:
				if threat != null and not _has_cover:
					_find_tactical_cover(hold_position, threat.global_position)
				dest = _cached_cover_pos if _has_cover else hold_position
				want_sprint = _flat_dist(body.global_position, dest) > 4.0
			Command.INTERACT:
				task_left -= delta
				if not is_instance_valid(interact_target) or interact_target.is_queued_for_deletion() or task_left <= 0:
					set_command(Command.FOLLOW)
					EconomyManager.status_message.emit("Цель недоступна. Возвращаюсь.")
				else:
					dest = interact_target.global_position
					want_sprint = _flat_dist(body.global_position, dest) > 3.5
					if body.global_position.distance_to(dest) <= 2.2 and _has_clear_reach(dest):
						work_time+=delta
						dest=body.global_position
						if work_time>=(1.6 if interact_target is TechPanel else 0.85): _complete_task()
					else: work_time=0
			Command.CARRY_DUO:
				for cargo: HeavyCargo in get_tree().get_nodes_in_group("heavy_cargo"):
					if cargo.carrier_rear != body or not is_instance_valid(cargo.carrier_front):
						continue
					var front := cargo.carrier_front
					var forward := front.velocity
					forward.y = 0.0
					if forward.length() < 0.2:
						forward = front.global_position - body.global_position
						forward.y = 0.0
					if forward.length_squared() > 0.001:
						dest = front.global_position - forward.normalized() * 1.65
					else:
						dest = front.global_position
					break
			Command.RETREAT:
				dest = evac_position
				want_sprint = not body.is_carrying_heavy

	# Keep orders intact; only step away from contact/spore range when free to move.
	if not body.is_carrying_heavy and current_command in [Command.FOLLOW,Command.GUARD] and is_instance_valid(threat):
		if threat is PossessedEnemy and current_command==Command.FOLLOW and Armory.ready_rounds(body)==0 and leader and leader.global_position.distance_to(threat.global_position)<2.5 and _has_clear_reach(threat.global_position):
			dest=threat.global_position
			want_sprint=true
		var range_limit := 2.8 if threat is SlimeneekEnemy else (8.5 if threat is MushroomMatriarchEnemy else 0.0)
		var away := body.global_position-threat.global_position
		away.y = 0.0
		if range_limit > 0.0 and away.length() < range_limit and away.length_squared()>0.01:
			var safe := body.global_position+away.normalized()*minf(3.0,range_limit-away.length()+0.5)
			if _has_clear_reach(safe):
				dest = safe
				want_sprint = true
	var sep_vec: Vector3 = _compute_squad_separation()
	var dist_to_dest: float = _flat_dist(body.global_position, dest)
	var stepping_out := _clearing_beam and dest.is_equal_approx(_anchored_follow_pos)
	var arrived := dist_to_dest <= (0.22 if stepping_out else SLOT_ARRIVE_DIST)
	if arrived and sep_vec.length_squared() < 0.01:
		_reset_heading()
		body.is_sprinting = false
		_stuck_timer = 0.0
		body.velocity.x = move_toward(body.velocity.x, 0.0, body.config.acceleration * 1.5 * delta)
		body.velocity.z = move_toward(body.velocity.z, 0.0, body.config.acceleration * 1.5 * delta)
		body.move_and_slide()
		return

	# Пересчитываем путь только если цель заметно сдвинулась (> 1.1 м) — убирает дергание каждый кадр
	if _flat_dist(_last_nav_target, dest) > (0.65 if _regrouping else 1.1):
		if GameManager.combat_profile_enabled: GameManager.combat_nav_requests += 1
		nav_agent.target_position = dest
		_last_nav_target = dest

	var next_pos: Vector3 = dest
	var clear := _has_clear_reach(dest)
	var direct := (stepping_out or (current_command == Command.FOLLOW and dist_to_dest < 4.0)) and clear
	if _flat_dist(_blocked_dest,dest)>1.1:
		_retry_wait = 0.0
		_blocked_retries = 0
		_blocked_dest = dest
	if _retry_wait>0.0:
		_retry_wait = maxf(0.0,_retry_wait-delta)
		if not clear:
			_stop_route()
			body.move_and_slide()
			return
	if not direct:
		if NavigationServer3D.map_get_iteration_id(nav_agent.get_navigation_map())==0:
			if not clear:
				_stop_route()
				body.move_and_slide()
				return
		elif not nav_agent.is_navigation_finished():
			var candidate_pos: Vector3 = nav_agent.get_next_path_position()
			if _flat_dist(candidate_pos, body.global_position) > 0.25:
				next_pos = candidate_pos
			elif not clear:
				_stop_route()
				body.move_and_slide()
				_monitor_stuck(delta,dest)
				return
		elif not clear:
			# Finished partial route is not permission to steer through a wall.
			_stop_route()
			body.move_and_slide()
			_monitor_stuck(delta,dest)
			return
	var dir := Vector3(next_pos.x - body.global_position.x, 0.0, next_pos.z - body.global_position.z)
	if dir.length_squared() < 0.001:
		dir = Vector3(dest.x - body.global_position.x, 0.0, dest.z - body.global_position.z)

	if dir.length_squared() > 0.001 or sep_vec.length_squared() > 0.001:
		var base_dir: Vector3 = dir.normalized() if dir.length_squared() > 0.001 else Vector3.ZERO
		if arrived:
			# Only separate here. Pulling back towards an occupied slot produces an orbit.
			dir = (sep_vec*1.4).limit_length(0.65)
		else:
			# Avoid reversing when separation cancels forward motion.
			var steering := base_dir + sep_vec * 1.4
			if steering.dot(base_dir) < 0.0:
				steering = steering.slide(base_dir)
			dir = _apply_doorway_whiskers(steering.normalized()) * minf(1.0, steering.length())
		var char_mult: float = body.resident_data.raid_speed_mult if body.resident_data != null else 1.0
		var heavy_mult: float = 0.85 if current_command == Command.CARRY_DUO else (0.65 if body.is_carrying_heavy else 1.0)
		var stance_mult: float = body.config.sprint_speed_mult if want_sprint else (body.config.crouch_speed_mult if body.is_crouching else 1.0)
		# Небольшой бонус +8% при догоне слота, чтобы ведомые не отставали от Лидера
		var catchup_mult: float = 1.08 if current_command == Command.FOLLOW else 1.0
		var spd: float = Armory.mobility(body) * body.config.move_speed * char_mult * heavy_mult * stance_mult * catchup_mult
		if carrying_target != null and current_command == Command.FOLLOW and direct and not arrived:
			# Ease into the following distance without alternating full speed and braking.
			spd = minf(spd, (dist_to_dest - SLOT_ARRIVE_DIST) * 3.0)
		if stepping_out:
			spd = minf(spd,dist_to_dest/maxf(_dodge_cooldown,delta))
		body.is_sprinting = want_sprint

		var accel: float = body.config.acceleration * 1.6
		body.velocity.x = move_toward(body.velocity.x, dir.x * spd, accel * delta)
		body.velocity.z = move_toward(body.velocity.z, dir.z * spd, accel * delta)

	var before := body.global_position
	body.move_and_slide()
	var combat_facing := current_command in [Command.FOLLOW,Command.HOLD,Command.GUARD] and not body.is_carrying_heavy and (threat!=null or parasite!=null)
	if arrived or combat_facing:
		_reset_heading()
	else:
		_face_travel(body.global_position-before,delta)
	_monitor_stuck(delta, dest)

func _reset_heading() -> void:
	_travel_sample = Vector3.ZERO
	_travel_heading = Vector3.ZERO
	_travel_time = 0.0

func _face_travel(motion: Vector3, delta: float) -> void:
	motion.y = 0
	_travel_sample += motion
	_travel_time += delta
	if _travel_time>=0.12:
		# Travel after collisions, not the alternating avoidance requests.
		_travel_heading = _travel_sample.normalized() if _travel_sample.length()>0.105 else Vector3.ZERO
		_travel_sample = Vector3.ZERO
		_travel_time = 0.0
	if not _travel_heading.is_zero_approx():
		var yaw := atan2(-_travel_heading.x,-_travel_heading.z)
		var turn_rate := minf(body.config.rotation_speed, 4.0) if carrying_target != null else body.config.rotation_speed
		body.visual_pivot.rotation.y = rotate_toward(body.visual_pivot.rotation.y,yaw,turn_rate*delta)

func _has_clear_reach(dest: Vector3) -> bool:
	var start := body.global_position + Vector3.UP
	var ray := PhysicsRayQueryParameters3D.create(start, Vector3(dest.x, start.y, dest.z), PhysicsManager.WORLD_LAYER)
	if GameManager.combat_profile_enabled: GameManager.combat_ray_queries += 1
	var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or hit.collider == interact_target

func _complete_task() -> void:
	var target := interact_target
	var origin := search_origin
	set_command(Command.FOLLOW)
	if target is PlayerController:
		var injured := target.get_node_or_null("SquadMateAI") as SquadMateAI
		if injured != null and injured.is_downed:
			injured.try_stabilize(body)
			pickup_downed_mate(target)
	elif target.has_method("hold_drive"):
		target.hold_drive(body)
	elif target is HeavyCargo and target.carrier_front == null:
		target.pickup_solo(body)
	elif target is LootContainer or target is TechPanel or target.is_in_group("field_supplies"):
		target.interact(body)
		if (target is LootContainer and target.is_looted or target.is_queued_for_deletion()) and origin.is_finite() and ExpeditionManager.squad_manager != null:
			ExpeditionManager.squad_manager.next_container(self, origin)

func _apply_doorway_whiskers(forward_dir: Vector3) -> Vector3:
	# Боковые лучи-усы помогают напарникам не цепляться за косяки дверей 3.6 м
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	var origin: Vector3 = body.global_position + Vector3.UP * 0.9
	var left_dir: Vector3 = forward_dir.rotated(Vector3.UP, deg_to_rad(32.0))
	var right_dir: Vector3 = forward_dir.rotated(Vector3.UP, deg_to_rad(-32.0))

	if GameManager.combat_profile_enabled: GameManager.combat_ray_queries += 1
	var hit_left: bool = not space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + left_dir * 1.35, 1, [body.get_rid()])).is_empty()
	if GameManager.combat_profile_enabled: GameManager.combat_ray_queries += 1
	var hit_right: bool = not space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, origin + right_dir * 1.35, 1, [body.get_rid()])).is_empty()

	if hit_left and not hit_right:
		return (forward_dir + right_dir * 0.65).normalized()
	if hit_right and not hit_left:
		return (forward_dir + left_dir * 0.65).normalized()
	return forward_dir

func _stop_route() -> void:
	body.velocity.x = 0.0
	body.velocity.z = 0.0
	body.is_sprinting = false

func _monitor_stuck(delta: float, dest: Vector3) -> void:
	if _flat_dist(body.global_position, _last_check_pos) < 0.15:
		_stuck_timer += delta
		if _stuck_timer >= 1.2:
			_stuck_timer = 0.0
			_blocked_retries += 1
			if _blocked_retries>=3:
				_blocked_retries = 0
				_retry_wait = 1.2
				_stop_route()
				if current_command==Command.INTERACT:
					set_command(Command.FOLLOW)
					EconomyManager.status_message.emit("Путь к заданию недоступен. Возвращаюсь.")
					return
				if current_command==Command.FOLLOW:
					_has_anchored_pos = false
			_last_nav_target = Vector3.INF
			if GameManager.combat_profile_enabled: GameManager.combat_nav_requests += 1
			nav_agent.target_position = dest
	else:
		_stuck_timer = 0.0
		_blocked_retries = 0
		_last_check_pos = body.global_position

func _flat_dist(a: Vector3, b: Vector3) -> float:
	var dx: float = a.x - b.x
	var dz: float = a.z - b.z
	return sqrt(dx * dx + dz * dz)

func _compute_formation_slot_position(leader: PlayerController, delta: float) -> Vector3:
	var leader_vel := Vector3(leader.velocity.x, 0.0, leader.velocity.z)
	var leader_moving: bool = leader_vel.length_squared() > 0.35

	# A rescuer trails the leader without switching flanks when the leader turns.
	if carrying_target != null:
		_clearing_beam = false
		if _has_clear_reach(leader.global_position):
			var gap := _flat_dist(body.global_position, leader.global_position)
			if gap <= 1.7:
				return body.global_position
			return leader.global_position.lerp(body.global_position, 0.95 / gap)
		return leader.global_position

	if _clearing_beam:
		if not body.is_carrying_heavy and _dodge_cooldown>0:
			_dodge_cooldown -= delta
			return _anchored_follow_pos
		_clearing_beam = false
		_dodge_cooldown = 0.22
	if leader_moving:
		_last_leader_move_dir = leader_vel.normalized()
		var forward: Vector3 = _last_leader_move_dir
		var right: Vector3 = Vector3(-forward.z, 0.0, forward.x)
		var is_wide_space: bool = _is_open_hall_around(leader.global_position)
		var side_sign: float = -1.0 if formation_slot == 1 else 1.0

		if is_wide_space:
			_anchored_follow_pos = leader.global_position - forward * 1.9 + right * (2.3 * side_sign)
		elif formation_slot == 1:
			_anchored_follow_pos = leader.global_position - forward * 1.9 - right * 1.15
		else:
			_anchored_follow_pos = leader.global_position - forward * 3.2 + right * 1.15
		# A side slot across a partition routes the follower into a different
		# room. Follow in single file until there is room to spread again.
		if not is_wide_space:
			var origin := leader.global_position + Vector3.UP
			var space := body.get_world_3d().direct_space_state
			var lane := PhysicsRayQueryParameters3D.create(origin,_anchored_follow_pos+Vector3.UP,PhysicsManager.WORLD_LAYER)
			if not space.intersect_ray(lane).is_empty():
				var gap := 1.65 if formation_slot==1 else 3.15
				lane.to = origin-forward*gap
				var obstacle := space.intersect_ray(lane)
				if not obstacle.is_empty():
					gap = maxf(0.0,origin.distance_to(obstacle.position)-0.55)
				_anchored_follow_pos = leader.global_position-forward*gap
		_has_anchored_pos = true
		_try_shift_anchor_from_flashlight(leader, delta)
		return _anchored_follow_pos

	# At rest, keep a clear nearby position instead of crossing the squad to reclaim a slot.
	if _flat_dist(body.global_position, leader.global_position) <= 3.5 and _has_clear_reach(leader.global_position):
		_anchored_follow_pos = body.global_position
		_has_anchored_pos = true
	elif not _has_anchored_pos or _flat_dist(_anchored_follow_pos, leader.global_position) > 4.5:
		var forward: Vector3 = _last_leader_move_dir
		var right: Vector3 = Vector3(-forward.z, 0.0, forward.x)
		var side_sign: float = -1.0 if formation_slot == 1 else 1.0
		_anchored_follow_pos = leader.global_position - forward * 2.0 + right * (1.8 * side_sign)
		_has_anchored_pos = true

	_try_shift_anchor_from_flashlight(leader, delta)
	return _anchored_follow_pos

func _try_shift_anchor_from_flashlight(leader: PlayerController, delta: float) -> void:
	_dodge_cooldown = maxf(0,_dodge_cooldown-delta)
	var senses := preload("res://scripts/npc/monster_senses.gd")
	if body.is_carrying_heavy or _dodge_cooldown>0 or not senses.beam_hits(body,leader,body.global_position+Vector3.UP*1.2):
		_flashlight_dodge_delay = 0
		return
	_flashlight_dodge_delay += delta
	if _flashlight_dodge_delay<0.24:
		return
	_flashlight_dodge_delay = 0
	var side := leader.flashlight.global_basis.x
	side.y = 0
	side = side.normalized()
	var lateral := side.dot(body.global_position-leader.global_position)
	if lateral < -0.08 or (absf(lateral)<=0.08 and formation_slot==1):
		side = -side
	# Commit to one flank outside the beam, keeping a full shoulder of clearance.
	var forward := -leader.flashlight.global_basis.z
	forward.y = 0
	forward = forward.normalized()
	var depth := maxf(0,(body.global_position-leader.global_position).dot(forward))
	var width := tan(deg_to_rad(leader.flashlight.spot_angle))
	for z in [minf(depth,3.2),1.0,-0.6]:
		for signum in [1,-1]:
			var point: Vector3 = leader.global_position+forward*z+side*signum*maxf(1.7,z*width+0.85)
			if _flat_dist(point,body.global_position)<1.15:
				continue
			if not _has_clear_reach(point+side*0.4*signum):
				continue
			var map := body.get_world_3d().navigation_map
			if NavigationServer3D.map_get_iteration_id(map)>0:
				var nav_point := NavigationServer3D.map_get_closest_point(map,point)
				if nav_point.distance_to(point)>0.8:
					continue
				point = nav_point
			if senses.beam_hits(body,leader,point+Vector3.UP*1.2):
				continue
			_anchored_follow_pos = point
			_has_anchored_pos = true
			_clearing_beam = true
			_dodge_cooldown = GameManager.combat_rng.randf_range(0.7,1.5)
			return

func _is_open_hall_around(pos: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	var angles: Array[float] = [0.0, 90.0, 180.0, 270.0]
	for angle_deg: float in angles:
		var rad: float = deg_to_rad(angle_deg)
		var ray_dir := Vector3(cos(rad), 0.0, sin(rad))
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.0, pos + Vector3.UP * 1.0 + ray_dir * 7.5, 1, [body.get_rid()])
		if GameManager.combat_profile_enabled: GameManager.combat_ray_queries += 1
		if not space.intersect_ray(q).is_empty():
			return false
	return true

func _compute_squad_separation() -> Vector3:
	var push := Vector3.ZERO
	var min_spacing: float = 1.55
	for node: Node in get_tree().get_nodes_in_group("squad_members"):
		var other: PlayerController = node as PlayerController
		if other == null or other == body or other == carrying_target:
			continue
		var other_ai := other.get_node_or_null("SquadMateAI") as SquadMateAI
		if other_ai and is_instance_valid(other_ai.being_carried_by):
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
			if GameManager.combat_profile_enabled: GameManager.combat_ray_queries += 1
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
	# Explicit travel/work orders outrank autonomous attacks. Hold/guard still defend.
	if current_command not in [Command.FOLLOW,Command.HOLD,Command.GUARD]: return
	var target: Node3D = parasite if parasite != null and current_command==Command.FOLLOW else threat
	if not is_instance_valid(target) or target.is_queued_for_deletion() or body.is_carrying_heavy or carrying_target != null or work_time>0 or aid_time>0 or body.has_meta("weapon_pinned") or _fire_timer>0:
		return

	var to_target: Vector3 = target.global_position - body.global_position
	to_target.y = 0.0
	var dist: float = to_target.length()
	if dist > 0.05:
		var look_dir: Vector3 = to_target / dist
		var yaw: float = atan2(-look_dir.x, -look_dir.z)
		body.visual_pivot.rotation.y = rotate_toward(body.visual_pivot.rotation.y,yaw,get_physics_process_delta_time()*(4.5+awareness.handling*3))
		if absf(angle_difference(body.visual_pivot.rotation.y,yaw))>0.14 or awareness.recognition>0: return

	if body.attack_block_reason(PlayerController.AttackSource.SQUAD_AI) != PlayerController.AttackResult.READY or dist > minf(AUTO_FIRE_RANGE,Armory.weapon(body).get("stats",{}).get("reach",0.0)):
		return
	if target.has_method("blocks_shot_from") and target.blocks_shot_from(body.global_position):
		return
	# Don't spend the squad's ammunition on light-feeders, dormant traps or bulletproof slime.
	if target is SlimeneekEnemy or (target is LampovikEnemy and target.target == null) or (target is SrosshiesyaEnemy and not target.grabbed) or (target is MushroomMatriarchEnemy and dist <= 8.5):
		return
	if not preload("res://scripts/combat/combat_rules.gd").same_floor(body,target):
		return
	if body.has_meta("archive_unarmed") or Armory.ready_rounds(body) <= 0:
		if dist<=body.weapon_config.melee_range and body._attack_cooldown<=0:
			body._melee_strike()
			_fire_timer=body.weapon_config.melee_cooldown+0.35
		return
	var aim := target.global_position + Vector3.UP * 0.9
	var sway:=0.038*(1-awareness.handling)*dist+maxf(0,3-dist)*0.14*(1-awareness.nerve)
	aim+=body.visual_pivot.global_basis.x*randf_range(-sway,sway)
	body.request_attack(PlayerController.AttackSource.SQUAD_AI, aim)
	_fire_timer = awareness.delay(body.weapon_config.fire_cooldown,dist)

func _find_unattended_downed_mate() -> PlayerController:
	for node: Node in get_tree().get_nodes_in_group("squad_members"):
		var mate: PlayerController = node as PlayerController
		if mate == null or mate == body:
			continue
		var m_ai: SquadMateAI = mate.get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai != null and m_ai.is_downed and not m_ai.is_stabilized and not is_instance_valid(m_ai.being_carried_by):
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
	var senses := preload("res://scripts/npc/monster_senses.gd")
	var nearest: Node3D
	var best := 16.0
	var threats := get_tree().get_nodes_in_group("enemies")
	threats.append_array(get_tree().get_nodes_in_group("attacking_workers"))
	for node in threats:
		var target := node as Node3D
		if not is_instance_valid(target) or target.is_queued_for_deletion() or absf(target.global_position.y-body.global_position.y)>2.2: continue
		var distance := target.global_position.distance_to(body.global_position)
		if target is SrosshiesyaEnemy and target.grabbed and distance < 14.0 and senses.clear(body,body.global_position+Vector3.UP,target.global_position+Vector3.UP):
			return target
		if distance < best and (is_leader or awareness.detect(body,target,distance)) and senses.clear(body,body.global_position+Vector3.UP,target.global_position+Vector3.UP):
			nearest = target
			best = distance
	return nearest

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
