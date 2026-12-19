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

func _ready() -> void:
	assert(building_config != null, "Не назначен BuildingConfig в IsoCameraRig!")
	assert(player_config != null, "Не назначен PlayerConfig в IsoCameraRig!")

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
	if event.is_action_pressed("floor_up"):
		change_floor(1)
	elif event.is_action_pressed("floor_down"):
		change_floor(-1)

func _physics_process(delta: float) -> void:
	var target_pos: Vector3 = global_position
	
	if _follow_player and is_instance_valid(target):
		target_pos.x = target.global_position.x
		target_pos.z = target.global_position.z
	elif _floor_centers.has(_current_floor_index):
		var center: Vector3 = _floor_centers[_current_floor_index] as Vector3
		target_pos.x = center.x
		target_pos.z = center.z
	
	var target_y: float = global_position.y
	if _floor_centers.has(_current_floor_index):
		target_y = (_floor_centers[_current_floor_index] as Vector3).y
	global_position.x = lerpf(global_position.x, target_pos.x, player_config.camera_follow_speed * delta)
	global_position.z = lerpf(global_position.z, target_pos.z, player_config.camera_follow_speed * delta)
	global_position.y = lerpf(global_position.y, target_y, player_config.floor_switch_speed * delta)

func change_floor(direction: int, snap_to_player: bool = false) -> void:
	set_floor_by_index(_current_floor_index + direction, snap_to_player)

func set_floor_by_index(target_index: int, snap_to_player: bool = false) -> void:
	var next_floor: int = clampi(target_index, _min_floor, _max_floor)
	if next_floor != _current_floor_index:
		_current_floor_index = next_floor
		_follow_player = snap_to_player
		floor_changed.emit(_current_floor_index)
	elif snap_to_player:
		_follow_player = true

func set_follow_player(enabled: bool) -> void:
	_follow_player = enabled

func get_active_camera() -> Camera3D:
	return camera

func get_current_floor_index() -> int:
	return _current_floor_index
