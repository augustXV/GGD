class_name IsoCameraRig
extends Node3D

signal floor_changed(new_floor_index: int)

@export var building_config: BuildingConfig
@export var player_config: PlayerConfig
@export var target: Node3D

@onready var camera: Camera3D = $Camera3D

var _current_floor_index: int = 0
var _min_floor: int = 0
var _max_floor: int = 0
var _floor_centers: Dictionary = {} # Ключ: int (индекс этажа), Значение: Vector3 (центр этажа)
var _follow_player: bool = true
var _travel_return_floor: int = -1
var _y_tween: Tween = null
var _target_zoom_size: float = 14.0

func _ready() -> void:
	assert(building_config != null, "Не назначен BuildingConfig в IsoCameraRig!")
	assert(player_config != null, "Не назначен PlayerConfig в IsoCameraRig!")
	if camera != null:
		_target_zoom_size = clampf(camera.size, player_config.zoom_min_size, player_config.zoom_max_size)

func configure_floors(min_idx: int, max_idx: int) -> void:
	_min_floor = min_idx
	_max_floor = max_idx
	_current_floor_index = clampi(building_config.starting_floor_index, _min_floor, _max_floor)
	if _floor_centers.has(_current_floor_index):
		global_position.y = (_floor_centers[_current_floor_index] as Vector3).y
	floor_changed.emit(_current_floor_index)

func register_floor(floor_index: int, center_position: Vector3) -> void:
	_floor_centers[floor_index] = center_position

func _unhandled_input(event: InputEvent) -> void:
	if DialogueManager.is_dialogue_active:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			adjust_zoom(-player_config.zoom_step)
			return
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			adjust_zoom(player_config.zoom_step)
			return

	if _travel_return_floor >= 0:
		return
	if event.is_action_pressed("floor_up"):
		change_floor(1)
	elif event.is_action_pressed("floor_down"):
		change_floor(-1)

func adjust_zoom(delta_size: float) -> void:
	var step := delta_size * clampf(_target_zoom_size / 12.0, 0.35, 1.0)
	_target_zoom_size = clampf(_target_zoom_size + step, player_config.zoom_min_size, player_config.zoom_max_size)

func _physics_process(delta: float) -> void:
	if camera != null and not is_equal_approx(camera.size, _target_zoom_size):
		camera.size = lerpf(camera.size, _target_zoom_size, player_config.zoom_lerp_speed * delta)

	var target_pos: Vector3 = global_position
	
	if _follow_player and is_instance_valid(target):
		target_pos.x = target.global_position.x
		target_pos.z = target.global_position.z
	elif _floor_centers.has(_current_floor_index):
		var center: Vector3 = _floor_centers[_current_floor_index] as Vector3
		target_pos.x = center.x
		target_pos.z = center.z
	
	var tween_running: bool = _y_tween != null and _y_tween.is_valid() and _y_tween.is_running()
	if not tween_running and _follow_player and is_instance_valid(target) and _floor_centers.has(_current_floor_index):
		var center_y: float = (_floor_centers[_current_floor_index] as Vector3).y
		if absf(target.global_position.y - center_y) > 0.2 or absf(global_position.y - center_y) > 0.02:
			global_position.y = lerpf(global_position.y, target.global_position.y, player_config.camera_follow_speed * delta)
	global_position.x = lerpf(global_position.x, target_pos.x, player_config.camera_follow_speed * delta)
	global_position.z = lerpf(global_position.z, target_pos.z, player_config.camera_follow_speed * delta)

func _start_y_tween(target_y: float) -> void:
	if _y_tween != null and _y_tween.is_valid():
		_y_tween.kill()
	_y_tween = create_tween()
	_y_tween.tween_property(self, "global_position:y", target_y, player_config.floor_transition_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

func change_floor(direction: int, snap_to_player: bool = false) -> void:
	set_floor_by_index(_current_floor_index + direction, snap_to_player)

func set_floor_by_index(target_index: int, snap_to_player: bool = false) -> void:
	var next_floor: int = clampi(target_index, _min_floor, _max_floor)
	if next_floor != _current_floor_index:
		_current_floor_index = next_floor
		_follow_player = snap_to_player
		if _floor_centers.has(next_floor):
			_start_y_tween((_floor_centers[next_floor] as Vector3).y)
		floor_changed.emit(_current_floor_index)
	elif snap_to_player:
		_follow_player = true

func set_follow_player(enabled: bool) -> void:
	_follow_player = enabled

func travel_to_floor(floor_index: int) -> void:
	if not _floor_centers.has(floor_index):
		return
	_travel_return_floor = _current_floor_index
	_current_floor_index = floor_index
	_follow_player = true
	_start_y_tween((_floor_centers[floor_index] as Vector3).y)
	floor_changed.emit(_current_floor_index)

func return_from_travel() -> void:
	if _travel_return_floor < 0:
		return
	_current_floor_index = _travel_return_floor
	_travel_return_floor = -1
	_follow_player = true
	if _floor_centers.has(_current_floor_index):
		_start_y_tween((_floor_centers[_current_floor_index] as Vector3).y)
	floor_changed.emit(_current_floor_index)

func is_travelling() -> bool:
	return _travel_return_floor >= 0

func get_active_camera() -> Camera3D:
	return camera

func get_current_floor_index() -> int:
	return _current_floor_index
