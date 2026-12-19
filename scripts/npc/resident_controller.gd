class_name ResidentController
extends CharacterBody3D

@export var data: ResidentData
@export var building_config: BuildingConfig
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

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _patrol_index: int = 0
var _wait_timer: float = 0.0
var _camera_rig: IsoCameraRig = null

func _ready() -> void:
	if data != null:
		hunger = data.start_hunger
		sanity = data.start_sanity
		contamination = data.start_contamination
		current_dialogue_id = data.default_dialogue_id
	if interactable != null:
		interactable.resident = self

	call_deferred("_init_patrol")
	call_deferred("_connect_camera_floor_tracking")

func _init_patrol() -> void:
	await get_tree().physics_frame
	if not patrol_points.is_empty():
		_go_to_next_patrol_point()

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

	if DialogueManager.is_dialogue_active or patrol_points.is_empty():
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		move_and_slide()
		return

	if nav_agent.is_navigation_finished():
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
	if not current_dialogue_id.is_empty():
		DialogueManager.start_dialogue(current_dialogue_id, self)

func apply_social_deltas(d_hunger: int, d_sanity: int, d_contam: int) -> void:
	hunger = clampi(hunger + d_hunger, 0, 100)
	sanity = clampi(sanity + d_sanity, 0, 100)
	contamination = clampi(contamination + d_contam, 0, 100)
	if interactable != null:
		interactable._notify_prompt_updated()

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
