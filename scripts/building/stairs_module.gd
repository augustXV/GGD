class_name StairsModule
extends Node3D

@export var building_config: BuildingConfig
@export var camera_rig: IsoCameraRig

@onready var bottom_trigger: FloorTrigger = $BottomTrigger
@onready var top_trigger: FloorTrigger = $TopTrigger

func _ready() -> void:
	assert(building_config != null, "Не назначен BuildingConfig в StairsModule!")
	assert(bottom_trigger != null and top_trigger != null, "В StairsModule отсутствуют BottomTrigger или TopTrigger!")
	WallMaterialLibrary.paint(self, "wall_shared_concrete_panel")

	await get_tree().process_frame
	
	if camera_rig == null:
		camera_rig = get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if camera_rig == null:
		camera_rig = _find_camera_rig(get_tree().current_scene)
	assert(camera_rig != null, "Не найден IsoCameraRig для StairsModule!")
	
	var base_floor: int = roundi(global_position.y / building_config.floor_height)
	bottom_trigger.setup(base_floor, camera_rig)
	top_trigger.setup(base_floor + 1, camera_rig)
	camera_rig.floor_changed.connect(_on_camera_floor_changed)
	_on_camera_floor_changed(camera_rig.get_current_floor_index())

func _on_camera_floor_changed(active_floor: int) -> void:
	var base_floor: int = roundi(global_position.y / building_config.floor_height)
	visible = (active_floor == base_floor or active_floor == base_floor + 1)

func _find_camera_rig(node: Node) -> IsoCameraRig:
	if node is IsoCameraRig:
		return node as IsoCameraRig
	for child: Node in node.get_children():
		var found: IsoCameraRig = _find_camera_rig(child)
		if found != null:
			return found
	return null
