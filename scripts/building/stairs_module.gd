class_name StairsModule
extends Node3D

@export var building_config: BuildingConfig
@export var camera_rig: IsoCameraRig
@onready var bottom_trigger: FloorTrigger = $BottomTrigger
@onready var top_trigger: FloorTrigger = $TopTrigger

func _ready() -> void:
	WallMaterialLibrary.paint(self, "wall_shared_concrete_panel")
	_bind_triggers.call_deferred()

func _bind_triggers() -> void:
	if not is_inside_tree() or building_config == null or building_config.floor_height <= 0:
		return
	if not is_instance_valid(camera_rig):
		camera_rig = get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if not is_instance_valid(camera_rig):
		var scene := get_tree().current_scene
		camera_rig = _find_camera_rig(scene if scene != null else get_tree().root)
	# The module can also be opened on its own for scene editing.
	if not is_instance_valid(camera_rig):
		return
	var base_floor := roundi(global_position.y / building_config.floor_height)
	bottom_trigger.setup(base_floor, camera_rig)
	top_trigger.setup(base_floor + 1, camera_rig)
	if not camera_rig.floor_changed.is_connected(_on_camera_floor_changed):
		camera_rig.floor_changed.connect(_on_camera_floor_changed)
	_on_camera_floor_changed(camera_rig.get_current_floor_index())

func _on_camera_floor_changed(active_floor: int) -> void:
	var base_floor := roundi(global_position.y / building_config.floor_height)
	visible = active_floor == base_floor or active_floor == base_floor + 1

func _find_camera_rig(node: Node) -> IsoCameraRig:
	if node == null:
		return null
	if node is IsoCameraRig:
		return node
	for child in node.get_children():
		var found := _find_camera_rig(child)
		if found != null:
			return found
	return null
