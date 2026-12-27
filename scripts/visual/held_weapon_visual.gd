extends Node3D

const PROP := preload("res://scripts/visual/prop_visual.gd")
var body: PlayerController
var skeleton: Skeleton3D
var hand := -1
var recoil := 0.0

func kick() -> void:
	recoil = 1.0

static func mount(actor: PlayerController, visual: Node3D, model: Node3D) -> Node3D:
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	var rig := skeletons[0] as Skeleton3D if not skeletons.is_empty() else null
	var bone := -1
	for candidate in ["Palm.R", "Wrist.R", "RightHand", "mixamorig_RightHand", "Middle1.R", "LowerArm.R"]:
		if not rig:
			break
		bone = rig.find_bone(candidate)
		if bone >= 0:
			break
	var item := new()
	item.name = "HeldWeaponVisual"
	item.body = actor
	item.skeleton = rig
	item.hand = bone
	visual.add_child(item)
	if PROP.mount_path(item, "res://assets/weapons/custom_samopal.glb", "custom_samopal", Vector3(0,0.055,-0.235), Vector3(0.12,0.22,0.72)) == null:
		item.queue_free()
		return null
	item.hide()
	return item

func _process(delta: float) -> void:
	recoil = move_toward(recoil, 0.0, delta * 7.0)
	if not is_instance_valid(body):
		hide()
		return
	var ai := body.get_node_or_null("SquadMateAI")
	visible = EconomyManager.get_amount("ammo") > 0 and not body.has_meta("archive_unarmed") and not body.is_carrying_heavy and body.current_hp > 0 and (ai == null or not bool(ai.get("is_downed")))
	if not visible:
		return
	# Cosmetic pose follows the animated hand, never the hit/ray origin.
	if hand >= 0 and is_instance_valid(skeleton):
		global_position = skeleton.to_global(skeleton.get_bone_global_pose(hand).origin)
	else:
		global_position = body.visual_pivot.to_global(Vector3(0.32,0.12,-0.24))
	global_basis = body.visual_pivot.global_basis.orthonormalized()
	global_position += global_basis.z * recoil * 0.12
	rotate_object_local(Vector3.RIGHT, recoil * 0.10)
