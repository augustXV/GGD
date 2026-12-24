class_name ResidentController
extends CharacterBody3D

const CRISIS_TICK: float = 5.0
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
var _crisis_accumulator: float = 0.0

func _ready() -> void:
	add_to_group("residents")
	if data != null:
		hunger = data.start_hunger
		sanity = data.start_sanity
		contamination = data.start_contamination
		current_dialogue_id = data.default_dialogue_id
	if interactable != null:
		interactable.resident = self
		interactable._notify_prompt_updated()
	GameManager.phase_changed.connect(_on_phase_changed_home)

	call_deferred("_init_patrol")
	call_deferred("_connect_camera_floor_tracking")

func _init_patrol() -> void:
	await get_tree().physics_frame
	if not patrol_points.is_empty():
		_go_to_next_patrol_point()

func _physics_process(delta: float) -> void:
	if _is_transformed:
		return
	if not is_on_floor():
		velocity.y -= _gravity * delta

	if DialogueManager.is_dialogue_active or GameManager.is_game_over:
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		move_and_slide()
		return

	_crisis_accumulator += delta
	if _crisis_accumulator >= CRISIS_TICK:
		_crisis_accumulator -= CRISIS_TICK
		if hunger <= 0:
			apply_social_deltas(0, -roundi(GameManager.config.starving_sanity_per_sec * CRISIS_TICK), 0)
		if data != null:
			if data.contamination_per_tick != 0:
				apply_social_deltas(0, 0, data.contamination_per_tick)
			if data.sanity_aura_per_tick != 0:
				_apply_sanity_aura()
		_check_crises()

	if _is_panicking:
		_process_panic(delta)
	elif _going_home and _has_home:
		_move_to_point(home_position, delta)
	elif _should_rest():
		_rest_at_housing(delta)
	elif patrol_points.is_empty():
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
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
	if _camera_rig != null:
		_on_camera_floor_changed(_camera_rig.get_current_floor_index())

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

func _should_rest() -> bool:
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

func _move_to_point(point: Vector3, delta: float) -> void:
	var to_point: Vector3 = point - global_position
	to_point.y = 0.0
	if to_point.length() <= 1.5:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	_panic_repath_timer -= delta
	if _panic_repath_timer <= 0.0:
		_panic_repath_timer = 0.5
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
		if other == null or other == self:
			continue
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
	AudioManager.play_sfx("transform", -2.0)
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
		AudioManager.play_sfx("door_hit", -6.0)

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
