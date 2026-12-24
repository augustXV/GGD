class_name SrosshiesyaEnemy
extends CharacterBody3D

var grabbed: bool = false
var grab_target: PlayerController = null

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("fused_mines")

func _physics_process(delta: float) -> void:
	if grab_target == null or not is_instance_valid(grab_target):
		return
	var target_data: ResidentData = grab_target.resident_data
	if target_data != null and target_data.ignore_fused_mines:
		grab_target = null
		return
	grab_target.is_input_locked = true
	grab_target.add_contamination(2)
	grab_target.take_damage(1)

func try_grab(actor: PlayerController) -> bool:
	if grabbed or actor.flashlight.visible:
		return false
	var target_data: ResidentData = actor.resident_data
	if target_data != null and target_data.ignore_fused_mines:
		return false
	grabbed = true
	grab_target = actor
	return true
