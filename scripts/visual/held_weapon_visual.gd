extends Node3D

const MODEL := preload("res://scripts/visual/armory_weapon_model.gd")
var body: PlayerController
var skeleton: Skeleton3D
var hand := -1
var palm_tip := -1
var recoil := 0.0
var display: Node3D
var front: Node3D
var drive: Node3D
var cooler: Node3D
var drive_home := Vector3.ZERO
var cooler_home := Vector3.ONE
var displayed_id := -1
var displayed_revision := -1
var displayed_shots := -1
var displayed_compact := false
var service_total := 0.0
var previous_wait := 0.0

func kick() -> void:
	recoil = 1.0

func front_point() -> Vector3:
	return front.global_position if is_instance_valid(front) else to_global(Vector3(0.0,0.055,-0.595))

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
	if rig != null and bone >= 0:
		# Wrist/Palm rigs have a separate knuckle marker: centre the prop on the palm, not the wrist.
		for name_ in ["MiddleHand.R", "Middle1.R", "Index1.R", "RightHandIndex1"]:
			var tip := rig.find_bone(name_)
			if tip >= 0 and tip != bone and rig.get_bone_parent(tip) == bone:
				item.palm_tip = tip
				break
	visual.add_child(item)
	item.display = MODEL.new()
	item.display.name = "ArmoryDisplay"
	item.add_child(item.display)
	item.hide()
	return item

func _refresh_display(gun: Dictionary, compact: bool) -> void:
	display.call("set_weapon", gun, compact)
	# At ordinary isometric zoom all slots remain, but tiny cosmetic pieces
	# do not add separate shadow submissions to the fourteen local lights.
	for mesh: MeshInstance3D in display.find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if compact else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	displayed_id = int(gun.get("id", -1))
	displayed_revision = Armory.revision
	displayed_shots = int(gun.get("shots", -1))
	displayed_compact = compact
	var grip := display.get_node_or_null("DisplayGrip") as Node3D
	display.position = -grip.position if is_instance_valid(grip) else Vector3.ZERO
	front = display.get_node_or_null("DisplayFront") as Node3D
	var slots: Dictionary = display.get("slot_nodes")
	drive = slots.get("drive") as Node3D
	cooler = slots.get("cooler") as Node3D
	if is_instance_valid(drive):
		drive_home = drive.position
	if is_instance_valid(cooler):
		cooler_home = cooler.scale

func _process(delta: float) -> void:
	recoil = move_toward(recoil, 0.0, delta * 7.0)
	if not is_instance_valid(body):
		hide()
		return
	var gun := Armory.weapon(body)
	var ai := body.get_node_or_null("SquadMateAI")
	visible = not gun.is_empty() and not body.has_meta("archive_unarmed") and not body.is_carrying_heavy and body.current_hp > 0 and (ai == null or not bool(ai.get("is_downed")))
	if gun.is_empty():
		if displayed_id >= 0:
			_refresh_display({}, false)
		return
	if not visible:
		return
	var camera := get_viewport().get_camera_3d()
	var compact := camera != null and (camera.size >= 12.0 or camera.global_position.distance_squared_to(body.global_position) > 1225.0)
	var changed_weapon := displayed_id != int(gun.get("id", -1))
	if changed_weapon or displayed_revision != Armory.revision or displayed_shots != int(gun.get("shots", -1)) or displayed_compact != compact:
		# Reset temporary animated offsets before reading any surviving marker's rest pose.
		if is_instance_valid(drive): drive.position = drive_home
		if is_instance_valid(cooler): cooler.scale = cooler_home
		_refresh_display(gun, compact)
		if changed_weapon:
			service_total = 0.0
			previous_wait = 0.0
	# Purely cosmetic model follows the animated hand. Gameplay rays remain unchanged.
	if hand >= 0 and is_instance_valid(skeleton):
		var palm := skeleton.get_bone_global_pose(hand).origin
		if palm_tip >= 0:
			palm = palm.lerp(skeleton.get_bone_global_pose(palm_tip).origin, 0.5)
		global_position = skeleton.to_global(palm)
	else:
		global_position = body.visual_pivot.to_global(Vector3(0.32,0.12,-0.24))
	global_basis = body.visual_pivot.global_basis.orthonormalized()
	var family := str(gun.get("family", "powder"))
	var wait := float(gun.get("wait", 0.0))
	if wait > previous_wait + 0.01:
		service_total = wait
	previous_wait = wait
	var service_pose := sin(PI * clampf(wait / maxf(service_total, 0.01), 0.0, 1.0)) if wait > 0.0 else 0.0
	var wave := sin(Time.get_ticks_msec() * 0.012)
	var jam_pose := wave * 0.018 if gun.get("jam", false) else 0.0
	var hot_pose := wave * 0.012 if gun.get("hot", false) else 0.0
	var family_pose := 1.25 if family in ["industrial","gauss"] else (0.75 if family in ["air","lab"] else 1.0)
	global_position += global_basis.z * recoil * 0.12 * family_pose
	rotate_object_local(Vector3.RIGHT, recoil * 0.10 * family_pose + service_pose * 0.35 + jam_pose)
	rotate_object_local(Vector3.FORWARD, service_pose * 0.18 + hot_pose)
	if is_instance_valid(drive):
		var animated := drive_home + Vector3.UP * (recoil * 0.012 + service_pose * 0.018)
		if drive.position != animated:
			drive.position = animated
	if is_instance_valid(cooler):
		var animated := cooler_home * (1.0 + hot_pose * 1.8)
		if cooler.scale != animated:
			cooler.scale = animated
