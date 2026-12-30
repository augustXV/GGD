class_name ResidentController
extends CharacterBody3D


const PANIC_ACT_RANGE: float = 1.6
const PANIC_SPEED_MULT: float = 1.4

@export var data: ResidentData
@export var building_config: BuildingConfig
@export var possessed_scene: PackedScene
@export var move_speed: float = 2.4
@export var patrol_points: Array[NodePath] = []
@export var wait_time_at_point: float = 3.0

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var interactable: ResidentInteractable = $ResidentInteractable
@onready var visual_mesh: Node3D = $MeshInstance3D

var hunger: int = 80
var sanity: int = 80
var contamination: int = 0
var current_dialogue_id: String = ""
var social_links: Dictionary = {}
var relationships: Dictionary = {}
var learned_skills: Dictionary = {}
var natural_specialty: String = "none"
var fatigue: int = 0
var rest_requested: bool = false
var recent_social_events: Array[String] = []
var on_expedition: bool = false
var work_station: ProductionStation = null
var _aux_target: Node3D = null
var last_work_day: int = -1
var _work_search_left: float = 0.0
var _idle_time_left: float = 0.0
var _idle_home: bool = true
var _idle_has_target: bool = false
var _idle_destination: Vector3 = Vector3.ZERO
var home_position: Vector3 = Vector3.ZERO

var _has_home: bool = false
var _going_home: bool = false

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _patrol_index: int = 0
var _wait_timer: float = 0.0
var _camera_rig: IsoCameraRig = null
var _is_panicking: bool = false
var _is_transformed: bool = false
var _panic_target: Node3D = null
var _sabotage_timer: float = 0.0
var _panic_repath_timer: float = 0.0


func _ready() -> void:
	add_to_group("residents")
	if bool(get_meta("recruitable", false)):
		# Baked expedition navmesh is 0.55m above the character origin.
		nav_agent.path_desired_distance = 0.85
		nav_agent.target_desired_distance = 0.9
	if data != null:
		data = data.duplicate() as ResidentData
		natural_specialty = data.work_specialty
		if natural_specialty != "none":
			learned_skills[natural_specialty] = 2
		hunger = data.start_hunger
		sanity = data.start_sanity
		contamination = data.start_contamination
		current_dialogue_id = data.default_dialogue_id
	var actor_visual = preload("res://scripts/visual/actor_visual.gd")
	var skin = actor_visual.mount(self, self, actor_visual.person(data))
	if skin != null:
		visual_mesh.hide()
		visual_mesh = skin
	if interactable != null:
		interactable.resident = self
		interactable._notify_prompt_updated()
	GameManager.phase_changed.connect(_on_phase_changed_home)
	GameManager.day_started.connect(_on_daily_needs)

	call_deferred("_init_patrol")
	call_deferred("_connect_camera_floor_tracking")

func _init_patrol() -> void:
	await get_tree().physics_frame
	if not patrol_points.is_empty():
		_go_to_next_patrol_point()

func _physics_process(delta: float) -> void:
	if has_meta("conscript"): return
	if _is_transformed:
		return
	if not is_on_floor():
		velocity.y -= _gravity * delta

	if DialogueManager.is_dialogue_active or GameManager.is_game_over:
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		move_and_slide()
		return


	if has_meta("supply_route"):
		_move_to_point(get_meta("supply_route"),delta,1.2)
		move_and_slide()
		return
	if bool(get_meta("recruitable", false)):
		var leader := ExpeditionManager.squad_manager.get_active_leader() if ExpeditionManager.squad_manager != null else null
		if has_meta("exit_gate"):
			var gate: Node3D=get_meta("exit_gate")
			var local:=gate.to_local(global_position)
			# Align with the gate before crossing its navigation link.
			var depth:= -1.7 if local.z < -1.5 and absf(local.x)>0.75 else 2.0
			var point:=gate.to_global(Vector3(0,-1.4,depth))
			_move_to_point(point,delta,0.35)
			if local.z>1.1:
				remove_meta("exit_gate")
				_panic_repath_timer=0
		elif bool(get_meta("recruit_accepted", false)) and is_instance_valid(leader):
			_move_to_point(leader.global_position, delta, 2.5)
		else:
			velocity.x = 0.0
			velocity.z = 0.0
		move_and_slide()
		if _camera_rig != null:
			_on_camera_floor_changed(_camera_rig.get_current_floor_index())
		return
	var home_floor := FloorLayout.get_floor_of(self)
	if home_floor != null and not on_expedition:
		var evacuation := home_floor.wing_evacuation_target(global_position, home_position if _has_home else Vector3.INF)
		if evacuation != Vector3.INF:
			_release_work_station()
			_move_to_point(evacuation, delta, 0.7)
			move_and_slide()
			return
		var assignment := home_floor.wing_work_target(self)
		if assignment != Vector3.INF and not _is_panicking and not _should_rest() and BaseEventManager.restricted_reason(self).is_empty():
			_release_work_station()
			_move_to_point(assignment, delta, 0.8)
			home_floor.complete_wing_work(self)
			move_and_slide()
			return
	if _is_panicking:
		_release_work_station()
		_process_panic(delta)
	elif _going_home and _has_home:
		_release_work_station()
		_move_to_point(home_position, delta)
	elif _should_rest():
		_release_work_station()
		_rest_at_housing(delta)
	elif not BaseEventManager.restricted_reason(self).is_empty() and _has_home:
		_release_work_station()
		_rest_at_housing(delta)
	elif BaseEventManager.is_training_busy(self):
		_release_work_station()
		var mentor := BaseEventManager.training_partner(self)
		if mentor != null:
			_move_to_point(mentor.home_position if mentor._has_home else mentor.global_position, delta, 1.1)
	elif _process_work(delta):
		pass
	elif patrol_points.is_empty():
		_process_daily_routine(delta)
	elif nav_agent.is_navigation_finished():
		_wait_timer -= delta
		velocity.x = 0.0
		velocity.z = 0.0
		if _wait_timer <= 0.0:
			_go_to_next_patrol_point()
	else:
		var next_pos: Vector3 = nav_agent.get_next_path_position()
		var dir: Vector3 = (next_pos - global_position)
		dir.y = 0.0
		if dir.length_squared() > 0.001:
			dir = dir.normalized()
			velocity.x = dir.x * move_speed
			velocity.z = dir.z * move_speed

	move_and_slide()
	AudioManager.movement_foley(self,delta)
	if _camera_rig != null:
		_on_camera_floor_changed(_camera_rig.get_current_floor_index())

func skill_level(role: String) -> int:
	return int(learned_skills.get(role, 0))

func set_work_specialty(specialty: String) -> void:
	if data != null and data.work_specialty != specialty and BaseEventManager.is_training_busy(self):
		BaseEventManager.cancel_training(self)
	_release_work_station()
	if data != null:
		data.work_specialty = specialty
	_work_search_left = 0.0

func can_join_expedition() -> bool:
	return not has_meta("armory_shift") and not on_expedition and not rest_requested and fatigue < 75 and not _is_panicking and not _is_transformed and not is_queued_for_deletion() and not BaseEventManager.is_training_busy(self) and BaseEventManager.restricted_reason(self).is_empty()

func set_rest_requested(active: bool) -> void:
	rest_requested = active
	if active:
		_release_work_station()
		BaseEventManager.cancel_training(self)

func set_on_expedition(active: bool) -> void:
	if not active and on_expedition:
		fatigue = mini(100, fatigue + (25 if BaseEventManager.has_room("gear") else 35))
	on_expedition = active
	_release_work_station()
	velocity = Vector3.ZERO
	visible = not active
	process_mode = Node.PROCESS_MODE_DISABLED if active else Node.PROCESS_MODE_INHERIT

func _release_work_station() -> void:
	if is_instance_valid(work_station):
		work_station.release(self)
	work_station = null
	_aux_target = null

func work_status() -> String:
	if on_expedition:
		return "На вылазке"
	if _is_panicking:
		return "Паника"
	if _going_home:
		return "Уходит домой"
	var restriction: String = BaseEventManager.restricted_reason(self)
	if not restriction.is_empty():
		return restriction
	if BaseEventManager.is_training_busy(self):
		return "Обучение"
	if _should_rest():
		return "Отдыхает"
	if is_instance_valid(work_station):
		if last_work_day == GameManager.current_day:
			return "Работает: " + work_station.display_name
		if global_position.distance_to(work_station.work_position()) <= 1.6:
			return "У станка: " + work_station.display_name
		return "Идёт к " + work_station.display_name
	if is_instance_valid(_aux_target):
		return "Выполняет наряд" if last_work_day == GameManager.current_day else "Идёт к рабочему месту"
	if data != null and data.work_specialty in ["farm", "workshop", "medbay", "technical", "accounting"]:
		return "Ожидает свободное рабочее место"
	return "Занимается повседневными делами"

func can_reach_work(point: Vector3) -> bool:
	if global_position.distance_to(point) <= 1.6:
		return true
	var map: RID = get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return false
	var path := NavigationServer3D.map_get_path(map, global_position, point, true)
	return path.size() >= 2 and path[0].distance_to(global_position) <= 1.7 and path[path.size() - 1].distance_to(point) <= 1.6

func settle_planned_work() -> void:
	if data == null or not can_join_expedition() or _should_rest() or last_work_day == GameManager.current_day:
		return
	if data.work_specialty in ["farm", "workshop", "medbay"]:
		var candidates: Array[ProductionStation] = []
		for node: Node in get_tree().get_nodes_in_group("production_stations"):
			var station := node as ProductionStation
			if is_instance_valid(station) and not station.pending and station.work_role() == data.work_specialty and FloorLayout.get_floor_of(station) == FloorLayout.get_floor_of(self):
				candidates.append(station)
		candidates.sort_custom(func(a: ProductionStation, b: ProductionStation) -> bool: return global_position.distance_squared_to(a.work_position()) < global_position.distance_squared_to(b.work_position()))
		for station: ProductionStation in candidates:
			if not can_reach_work(station.work_position()):
				continue
			if station != work_station:
				_release_work_station()
				if not station.claim(self):
					continue
				work_station = station
			if station.try_worker_shift(self, true):
				return
	elif data.work_specialty in ["technical", "accounting", "hall"]:
		var group_name: String = "system_panels" if data.work_specialty == "technical" else "warden_desks"
		var best: Node3D = null
		var best_score: float = -INF
		for node: Node in get_tree().get_nodes_in_group(group_name):
			var target := node as Node3D
			if not is_instance_valid(target) or FloorLayout.get_floor_of(target) != FloorLayout.get_floor_of(self):
				continue
			var point: Vector3 = target.global_position + target.global_transform.basis.z.normalized() * 1.2
			if not can_reach_work(point):
				continue
			var score: float = -global_position.distance_to(point) * 0.05
			if target is SystemPanel:
				score += 100.0 - target.target_floor.get_system_value(target.system_id)
			if score > best_score:
				best = target
				best_score = score
		if best != null:
			_perform_aux_shift(best)

func _process_work(delta: float) -> bool:
	if is_instance_valid(work_station):
		var floor_node := FloorLayout.get_floor_of(self)
		if floor_node != null and not floor_node.can_dispatch_to(work_station.work_position()):
			_release_work_station()
			return false
	if data != null and data.work_specialty in ["technical", "accounting", "hall"]:
		return _process_aux_work(delta)
	if data == null or not data.work_specialty in ["farm", "workshop", "medbay"]:
		_release_work_station()
		return false
	_work_search_left -= delta
	if not is_instance_valid(work_station):
		if _work_search_left > 0.0:
			return false
		_work_search_left = 1.0
		var best: ProductionStation = null
		var distance: float = INF
		for node: Node in get_tree().get_nodes_in_group("production_stations"):
			var station := node as ProductionStation
			if not is_instance_valid(station) or station.work_role() != data.work_specialty or FloorLayout.get_floor_of(station) != FloorLayout.get_floor_of(self):
				continue
			if station.worker_id != 0 and is_instance_id_valid(station.worker_id) and station.worker_id != get_instance_id():
				continue
			var d: float = global_position.distance_squared_to(station.work_position())
			if d < distance:
				best = station
				distance = d
		if best == null or not best.claim(self):
			return false
		work_station = best
	var point: Vector3 = work_station.work_position()
	_move_to_point(point, delta)
	if global_position.distance_to(point) <= 1.6:
		work_station.try_worker_shift(self)
	return true

func _process_aux_work(delta: float) -> bool:
	if is_instance_valid(work_station):
		work_station.release(self)
		work_station = null
	if not is_instance_valid(_aux_target):
		_work_search_left -= delta
		if _work_search_left > 0.0:
			return false
		_work_search_left = 1.0
		var group_name: String = "system_panels" if data.work_specialty == "technical" else "warden_desks"
		var best_score: float = -INF
		for node: Node in get_tree().get_nodes_in_group(group_name):
			var target := node as Node3D
			if not is_instance_valid(target) or FloorLayout.get_floor_of(target) != FloorLayout.get_floor_of(self):
				continue
			var score: float = -global_position.distance_to(target.global_position) * 0.05
			if target is SystemPanel:
				var panel := target as SystemPanel
				score += 100.0 - panel.target_floor.get_system_value(panel.system_id)
			if score > best_score:
				best_score = score
				_aux_target = target
		if not is_instance_valid(_aux_target):
			return false
	var point: Vector3 = _aux_target.global_position + _aux_target.global_transform.basis.z.normalized() * 1.2
	_move_to_point(point, delta, 0.8)
	if global_position.distance_to(point) <= 1.4 and last_work_day != GameManager.current_day:
		_perform_aux_shift(_aux_target)
	return true

func _perform_aux_shift(target: Node3D) -> void:
	if target is SystemPanel:
		var panel := target as SystemPanel
		var specialist: bool = skill_level("technical") > 0 or data.default_dialogue_id in ["semyonich_intro", "zhora_intro", "vitya_intro", "payalnik_intro", "demid_intro"]
		if panel.target_floor.is_system_failed(panel.system_id):
			if not EconomyManager.try_spend({"parts": 1}):
				return
			panel.target_floor.repair_system(panel.system_id, 15.0)
		else:
			panel.target_floor.repair_system(panel.system_id, 10.0 if specialist else 6.0)
		EconomyManager.status_message.emit("%s обслужил инженерный узел." % data.resident_name)
	else:
		var specialist: bool = skill_level("accounting") > 0 or data.default_dialogue_id in ["anya_intro", "shnyr_intro", "zolotov_misha_intro"]
		EconomyManager.accounting_bonus = maxi(EconomyManager.accounting_bonus, 2 if specialist else 1)
		EconomyManager.status_message.emit("%s закончил учёт. Следующая сдача Квоты эффективнее." % data.resident_name)
	last_work_day = GameManager.current_day

func _process_daily_routine(delta: float) -> void:
	if not _has_home:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	if not _idle_has_target:
		var floor_node := FloorLayout.get_floor_of(self)
		if floor_node == null:
			return
		_idle_home = not _idle_home
		var side: float = -1.0 if floor_node.to_local(home_position).x < 0.0 else 1.0
		_idle_destination = home_position if _idle_home else floor_node.to_global(Vector3(side * randf_range(2.7, 4.4), 0.0, randf_range(-2.5, 2.5)))
		_idle_time_left = randf_range(4.0, 8.0)
		_idle_has_target = true
	_move_to_point(_idle_destination, delta, 0.7)
	var diff: Vector3 = _idle_destination - global_position
	diff.y = 0.0
	if diff.length() <= 0.7 or (nav_agent.target_position.distance_squared_to(_idle_destination) < 0.01 and nav_agent.is_navigation_finished()):
		_idle_time_left -= delta
		if _idle_time_left <= 0.0:
			_idle_has_target = false

func _go_to_next_patrol_point() -> void:
	var target_node := get_node_or_null(patrol_points[_patrol_index]) as Node3D
	_patrol_index = (_patrol_index + 1) % patrol_points.size()
	if target_node != null:
		nav_agent.target_position = target_node.global_position
		_wait_timer = wait_time_at_point

func open_conversation() -> void:
	if DialogueManager.has_dialogue(current_dialogue_id):
		DialogueManager.start_dialogue(current_dialogue_id, self)
	else:
		EconomyManager.status_message.emit("У %s нет диалога в картотеке." % (
			data.resident_name if data != null else "этого персонажа"
		))

func _on_daily_needs(_day: int) -> void:
	if has_meta("conscript"): return
	if on_expedition or _is_transformed or data == null:
		return
	fatigue = maxi(0, fatigue - (35 if rest_requested or fatigue >= 75 else 14))
	if last_work_day == GameManager.current_day - 1 and not rest_requested:
		fatigue = mini(100, fatigue + 8)
	if hunger <= 0:
		apply_social_deltas(0, -5, 0)
	if data.contamination_per_tick != 0:
		apply_social_deltas(0, 0, data.contamination_per_tick * 2)
	if data.sanity_aura_per_tick != 0:
		_apply_sanity_aura()
	if _should_rest() and hunger > 0 and not _is_panicking:
		apply_social_deltas(0, 6, 0)

func remember_social_event(peer: String, kind: String, message: String) -> void:
	var change: int = -2 if kind == "conflict" else (2 if kind in ["ration", "support", "teamwork"] else 1)
	relationships[peer] = clampi(int(relationships.get(peer, 0)) + change, -10, 10)
	social_links[peer] = kind
	recent_social_events.push_front(message)
	if recent_social_events.size() > 3:
		recent_social_events.pop_back()

func apply_social_deltas(d_hunger: int, d_sanity: int, d_contam: int) -> void:
	hunger = clampi(hunger + d_hunger, 0, 100)
	sanity = clampi(sanity + d_sanity, 0, 100)
	contamination = clampi(contamination + d_contam, 0, 100)
	if interactable != null:
		interactable._notify_prompt_updated()
	_check_crises()

func get_floor_index() -> int:
	return _get_own_floor_index()

func set_home(pos: Vector3) -> void:
	home_position = pos
	_has_home = true

func _on_phase_changed_home(phase: int, _day: int) -> void:
	_going_home = phase != GameManager.Phase.DAY
	if _going_home:
		_release_work_station()
		_idle_has_target = false
	else:
		_work_search_left = 0.0
		_idle_has_target = false

func _should_rest() -> bool:
	if (rest_requested or fatigue >= 75) and _has_home:
		return true
	if hunger <= 20 and _has_home:
		return true
	if sanity >= 50:
		return false
	if _has_home:
		return true
	var floor_node: BuildingFloor = FloorLayout.get_floor_of(self)
	return floor_node != null and floor_node.has_housing()

func _rest_at_housing(delta: float) -> void:
	var rest_pos: Vector3 = home_position
	if not _has_home:
		var floor_node: BuildingFloor = FloorLayout.get_floor_of(self)
		if floor_node == null:
			return
		rest_pos = floor_node.get_housing_position()
	_move_to_point(rest_pos, delta)

func _move_to_point(point: Vector3, delta: float, stop_distance: float = 1.5) -> void:
	var to_point: Vector3 = point - global_position
	to_point.y = 0.0
	if to_point.length() <= stop_distance:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	_panic_repath_timer -= delta
	if _panic_repath_timer <= 0.0:
		_panic_repath_timer = 0.5
		if nav_agent.target_position.distance_squared_to(point) > 0.01 or (velocity.length_squared() < 0.02 and to_point.length() > stop_distance + 0.3):
			nav_agent.target_position = point
	if nav_agent.is_navigation_finished():
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var next_pos: Vector3 = nav_agent.get_next_path_position()
	var dir: Vector3 = next_pos - global_position
	dir.y = 0.0
	if dir.length_squared() > 0.001:
		dir = dir.normalized()
		velocity.x = dir.x * move_speed
		velocity.z = dir.z * move_speed

func _apply_sanity_aura() -> void:
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var other: ResidentController = node as ResidentController
		if other == null or other == self or other.on_expedition:
			continue
		if other.get_floor_index() != get_floor_index(): continue
		var diff: Vector3 = other.global_position - global_position
		diff.y = 0.0
		if diff.length() <= data.aura_radius:
			other.apply_social_deltas(0, data.sanity_aura_per_tick, 0)

func _check_crises() -> void:
	if _is_transformed:
		return
	var cycle: CycleConfig = GameManager.config
	if contamination >= cycle.contamination_transform_threshold:
		if possessed_scene != null:
			_transform_into_possessed()
		return
	if not _is_panicking and sanity <= cycle.sanity_panic_threshold:
		_start_panic()
	elif _is_panicking and sanity >= cycle.panic_recover_threshold:
		_stop_panic()

func _transform_into_possessed() -> void:
	_is_transformed = true
	var resident_name: String = data.resident_name if data != null else "Жилец"
	if DialogueManager.is_dialogue_active:
		DialogueManager.close_dialogue()
	EconomyManager.status_message.emit("КОШМАР: %s полностью заражён и превратился в Одержимого!" % resident_name)
	AudioManager.play_at("transform",global_position,-3.0,26.0)
	var enemy: PossessedEnemy = possessed_scene.instantiate() as PossessedEnemy
	get_parent().add_child(enemy)
	enemy.global_position = global_position
	queue_free()

func _start_panic() -> void:
	_is_panicking = true
	_panic_target = null
	_sabotage_timer = 0.0
	var resident_name: String = data.resident_name if data != null else "Жилец"
	EconomyManager.status_message.emit("ТРЕВОГА: %s впадает в панику!" % resident_name)

func _stop_panic() -> void:
	_is_panicking = false
	_panic_target = null
	if not patrol_points.is_empty():
		_go_to_next_patrol_point()

func _process_panic(delta: float) -> void:
	_sabotage_timer -= delta
	_panic_repath_timer -= delta

	if not is_instance_valid(_panic_target):
		_panic_target = null
	if _panic_target == null and _sabotage_timer <= 0.0:
		_panic_target = _choose_panic_target()

	if _panic_target == null:
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		return

	if _panic_repath_timer <= 0.0:
		_panic_repath_timer = 0.5
		nav_agent.target_position = _panic_target.global_position

	var to_target: Vector3 = _panic_target.global_position - global_position
	to_target.y = 0.0
	if to_target.length() <= PANIC_ACT_RANGE:
		velocity.x = 0.0
		velocity.z = 0.0
		if _sabotage_timer <= 0.0:
			_execute_panic_act(_panic_target)
			_sabotage_timer = GameManager.config.panic_sabotage_cooldown
			_panic_target = null
		return

	if nav_agent.is_navigation_finished():
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var next_pos: Vector3 = nav_agent.get_next_path_position()
	var dir: Vector3 = next_pos - global_position
	dir.y = 0.0
	if dir.length_squared() > 0.001:
		dir = dir.normalized()
		velocity.x = dir.x * move_speed * PANIC_SPEED_MULT
		velocity.z = dir.z * move_speed * PANIC_SPEED_MULT

func _choose_panic_target() -> Node3D:
	if GameManager.is_samosbor_active():
		var door: BlastDoor = _find_nearest_on_floor("blast_doors") as BlastDoor
		if door != null and not door.is_open and not door.is_welded:
			return door
	return _find_nearest_on_floor("system_panels")

func _execute_panic_act(target: Node3D) -> void:
	var resident_name: String = data.resident_name if data != null else "Жилец"
	if target is BlastDoor:
		var door: BlastDoor = target as BlastDoor
		if GameManager.is_samosbor_active() and not door.is_open and not door.is_welded:
			door.toggle_open()
			EconomyManager.status_message.emit("УЖАС: паникёр %s распахнул гермодверь во время Самосбора!" % resident_name)
	elif target is SystemPanel:
		var panel: SystemPanel = target as SystemPanel
		panel.sabotage(float(GameManager.config.panic_sabotage_power_damage))
		EconomyManager.status_message.emit("Паникёр %s крушит инженерный щиток!" % resident_name)
		AudioManager.play_at("door_hit",global_position,-7.0,25.0)

func _find_nearest_on_floor(group_name: String) -> Node3D:
	var best: Node3D = null
	var best_dist: float = INF
	for node: Node in get_tree().get_nodes_in_group(group_name):
		var body: Node3D = node as Node3D
		if body == null:
			continue
		var p: Node = body.get_parent()
		var node_floor: int = -1
		while p != null:
			if p is BuildingFloor:
				node_floor = (p as BuildingFloor).floor_index
				break
			p = p.get_parent()
		if node_floor != get_floor_index():
			continue
		var diff: Vector3 = body.global_position - global_position
		diff.y = 0.0
		if diff.length() < best_dist:
			best_dist = diff.length()
			best = body
	return best

func _connect_camera_floor_tracking() -> void:
	_camera_rig = get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if _camera_rig == null:
		_camera_rig = _find_camera_rig(get_tree().current_scene)
	if _camera_rig != null:
		_camera_rig.floor_changed.connect(_on_camera_floor_changed)
		_on_camera_floor_changed(_camera_rig.get_current_floor_index())

func _on_camera_floor_changed(active_camera_floor: int) -> void:
	if visual_mesh == null:
		return
	var my_floor: int = _get_own_floor_index()
	visual_mesh.visible = (my_floor == active_camera_floor)

func _get_own_floor_index() -> int:
	# 1. Если НПС лежит внутри узла BuildingFloor — берём его точный floor_index
	var p: Node = get_parent()
	while p != null:
		if p is BuildingFloor:
			return (p as BuildingFloor).floor_index
		p = p.get_parent()
	# 2. Если НПС лежит в корне сцены — вычисляем этаж по текущей высоте Y
	var h: float = building_config.floor_height if building_config != null else 3.5
	return roundi(global_position.y / h)

func _find_camera_rig(node: Node) -> IsoCameraRig:
	if node is IsoCameraRig:
		return node as IsoCameraRig
	for child: Node in node.get_children():
		var found: IsoCameraRig = _find_camera_rig(child)
		if found != null:
			return found
	return null
