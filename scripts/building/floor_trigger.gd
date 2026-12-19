class_name FloorTrigger
extends Area3D

var target_floor_index: int = 0
var _camera_rig: IsoCameraRig

func setup(floor_idx: int, cam_rig: IsoCameraRig) -> void:
	target_floor_index = floor_idx
	_camera_rig = cam_rig
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	if body is PlayerController and is_instance_valid(_camera_rig):
		_camera_rig.set_floor_by_index(target_floor_index, true)
