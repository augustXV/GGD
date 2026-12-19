class_name BuildingManager
extends Node3D

@export var camera_rig: IsoCameraRig

var _floors: Array[BuildingFloor] = []

func _ready() -> void:
	assert(camera_rig != null, "Не назначен IsoCameraRig в BuildingManager!")
	camera_rig.floor_changed.connect(_on_camera_floor_changed)
	
	# Автоматически нумеруем и выравниваем все дочерние этажи снизу вверх по порядку в дереве сцены
	var idx: int = 0
	for child: Node in get_children():
		if child is BuildingFloor:
			var floor_node: BuildingFloor = child as BuildingFloor
			floor_node.setup_floor(idx)
			_floors.append(floor_node)
			camera_rig.register_floor(idx, floor_node.global_position)
			idx += 1
	
	if not _floors.is_empty():
		camera_rig.configure_floors(0, _floors.size() - 1)

func _on_camera_floor_changed(new_floor_index: int) -> void:
	for floor_node: BuildingFloor in _floors:
		floor_node.update_visibility(new_floor_index)
