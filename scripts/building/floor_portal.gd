class_name FloorPortal
extends Area3D

@export var target_floor_index: int = 0
@export var destination_point: Marker3D
@export var camera_rig: IsoCameraRig

func _ready() -> void:
	assert(destination_point != null, "Не назначен Marker3D (точка прибытия) в FloorPortal!")
	assert(camera_rig != null, "Не назначен IsoCameraRig в FloorPortal!")

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		var player: PlayerController = _find_player_in_zone()
		if player != null:
			_teleport_player(player)

func _find_player_in_zone() -> PlayerController:
	for body: Node3D in get_overlapping_bodies():
		if body is PlayerController:
			return body as PlayerController
	return null

func _teleport_player(player: PlayerController) -> void:
	player.global_position = destination_point.global_position
	
	# Вычисляем разницу этажей и переключаем камеру вслед за игроком
	var floor_diff: int = target_floor_index - camera_rig._current_floor_index
	if floor_diff != 0:
		camera_rig.change_floor(floor_diff, true)
	else:
		camera_rig.set_follow_player(true)
