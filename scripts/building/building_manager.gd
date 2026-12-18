class_name BuildingManager
extends Node3D

@export var camera_rig: IsoCameraRig

var _floors: Array[BuildingFloor] = []

func _ready() -> void:
	assert(camera_rig != null, "Не назначен IsoCameraRig в BuildingManager!")
	
	# Автоматически собираем все дочерние узлы типа BuildingFloor и регистрируем их координаты в камере
	for child: Node in get_children():
		if child is BuildingFloor:
			var floor_node: BuildingFloor = child as BuildingFloor
			_floors.append(floor_node)
			camera_rig.register_floor(floor_node.floor_index, floor_node.global_position)
	
	camera_rig.floor_changed.connect(_on_camera_floor_changed)
	# Синхронизируем видимость при старте сцены
	_on_camera_floor_changed(camera_rig._current_floor_index)

func _on_camera_floor_changed(new_floor_index: int) -> void:
	for floor_node: BuildingFloor in _floors:
		floor_node.update_visibility(new_floor_index)
