class_name BuildingManager
extends Node3D

@export var camera_rig: IsoCameraRig

var _floors: Array[BuildingFloor] = []
var _last_floor: int = 0

func _ready() -> void:
	assert(camera_rig != null, "Не назначен IsoCameraRig в BuildingManager!")
	camera_rig.floor_changed.connect(_on_camera_floor_changed)
	
	# Автоматически нумеруем и выравниваем все дочерние этажи снизу вверх по порядку в дереве сцены
	var idx: int = 0
	for child: Node in get_children():
		if child is BuildingFloor:
			var floor_node: BuildingFloor = child as BuildingFloor
			floor_node.setup_floor(idx)
			if idx == 0:
				floor_node.name = "Floor_" + GameManager.current_floor_id
				floor_node.floor_display_name = "Этаж " + GameManager.current_floor_id
			_floors.append(floor_node)
			camera_rig.register_floor(idx, floor_node.global_position)
			idx += 1
	
	if not _floors.is_empty():
		camera_rig.configure_floors(0, _floors.size() - 1)

func _on_camera_floor_changed(new_floor_index: int) -> void:
	var in_expedition: bool = ExpeditionManager.is_expedition_active
	var descending: bool = new_floor_index < _last_floor
	_last_floor = new_floor_index
	for floor_node: BuildingFloor in _floors:
		if in_expedition:
			floor_node.set_floor_active(floor_node is ExpeditionSector and floor_node.floor_index == new_floor_index)
			continue
		if floor_node.floor_index <= new_floor_index:
			floor_node.update_visibility(new_floor_index)
		elif descending:
			# При спуске прячем верхний этаж в середине твина камеры, чтобы она «прошла» сквозь перекрытие.
			var captured: BuildingFloor = floor_node
			get_tree().create_timer(camera_rig.player_config.floor_transition_duration * 0.5).timeout.connect(func() -> void:
				if is_instance_valid(captured) and captured.floor_index > camera_rig.get_current_floor_index():
					captured.visible = false)
		else:
			floor_node.update_visibility(new_floor_index)

func register_expedition_sector(sector: BuildingFloor) -> void:
	var env := get_viewport().world_3d.environment
	if env != null:
		env.fog_enabled = true
	for f: BuildingFloor in _floors:
		f.set_floor_active(false)
	var idx: int = _floors.size()
	sector.setup_floor(idx)
	_floors.append(sector)
	camera_rig.register_floor(idx, sector.global_position)
	sector.set_floor_active(true)

func unregister_expedition_sector(sector: BuildingFloor) -> void:
	var env := get_viewport().world_3d.environment
	if env != null:
		env.fog_enabled = false
	_floors.erase(sector)
	for f: BuildingFloor in _floors:
		f.set_floor_active(true)
