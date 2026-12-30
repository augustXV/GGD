extends Node
const C := preload("res://scripts/combat/armory_catalog.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ", message)
	if not ok:
		failures += 1

func frames(n: int = 4) -> void:
	for i in n:
		await get_tree().process_frame

func held(actor: PlayerController) -> Node3D:
	return actor.visual_pivot.get_node_or_null("ActorVisual/HeldWeaponVisual") as Node3D

func palm_contact(rig: Skeleton3D, side: String, inward: float) -> Vector3:
	var bone := rig.find_bone("Palm." + side)
	var pose := rig.get_bone_global_pose(bone)
	var rotation := pose.basis * rig.get_bone_global_rest(bone).basis.inverse()
	return rig.to_global(pose.origin + rotation * Vector3(inward, -0.061, 0))

func sample(family: String) -> Dictionary:
	var parts := {}
	for i in C.SLOTS.size():
		var slot: String = C.SLOTS[i]
		parts[slot] = Armory.make_part("%s_%s_%d" % [family, slot, i % 2], "Visual test artisan")
	return Armory._assemble(family, parts, "Display test", "Visual test artisan")

func capture(actor: PlayerController, filename: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var old := get_viewport().get_camera_3d()
	var camera := Camera3D.new()
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.8
	camera.global_position = actor.global_position + actor.visual_pivot.global_basis.x * 3.2 - actor.visual_pivot.global_basis.z * 2.8 + Vector3.UP * 2.4
	camera.look_at(actor.global_position + Vector3.UP * 0.9)
	camera.make_current()
	await frames(6)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/" + filename + ".png"))
	if is_instance_valid(old):
		old.make_current()
	camera.queue_free()

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25:
		await get_tree().physics_frame
	EconomyManager.add_resource("fuel", 30)
	var roster: Array[ResidentData] = []
	for npc in BaseEventManager.residents():
		if npc.can_join_expedition() and roster.size() < 2:
			roster.append(npc.data)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",roster,true,"54320","",false), "Actual squad expedition")
	for i in 35:
		await get_tree().physics_frame
	var manager := ExpeditionManager.squad_manager
	if manager == null or manager.members.is_empty():
		get_tree().quit(1)
		return
	var actor := manager.get_active_leader()
	var item := held(actor)
	check(item != null, "Shared model mounted on real player")
	if item == null:
		get_tree().quit(1)
		return
	var latest: Dictionary
	var contact := {"family": "", "error": INF}
	var rig: Skeleton3D = item.skeleton
	# Read final skinned transforms before the engine restores the underlying animation.
	var record := func():
		# Compare in the same frame, before the next physics tick turns VisualPivot.
		if item.visible and item.support != null:
			contact.family = item.grip_family
			contact.error = maxf(
				palm_contact(rig, "R", 0.033).distance_to(item.global_position),
				palm_contact(rig, "L", -0.033).distance_to(item.support.global_position))
	rig.skeleton_updated.connect(record)
	var supports := []
	for family: String in C.FAMILIES:
		latest = sample(family)
		check(Armory.assign(latest.id, Armory.owner_name(actor)), "Assign virtual " + family)
		await frames()
		var display := item.get_node("ArmoryDisplay")
		var slots: Dictionary = display.get("slot_nodes")
		var matches := slots.size() == C.SLOTS.size()
		for slot: String in C.SLOTS:
			matches = matches and slots.has(slot) and slots[slot].get_meta("visual_id") == latest.parts[slot].key
		check(matches and item.is_visible_in_tree(), "All 11 in-hand visual IDs match " + family)
		var grip := display.get_node("DisplayGrip") as Node3D
		check(grip.global_position.distance_to(item.global_position) < 0.001, "Display grip follows animated hand " + family)
		var support := display.get_node("DisplaySupport") as Node3D
		check(contact.family == family and contact.error < 0.002, "Both palms contact %s, error %.3f mm" % [family, contact.error * 1000])
		check(not supports.has(support.position), "Unique support point " + family)
		supports.append(support.position)
		var anchor = slots["frame"]
		await frames(8)
		check(is_instance_valid(anchor) and display.get("slot_nodes")["frame"] == anchor, "No rebuild per frame " + family)
	check(item.call("front_point").is_finite(), "Cosmetic display point valid")
	var before_move := item.global_position
	actor.global_position += Vector3(0.5,0,0)
	await frames()
	check(item.global_position.distance_to(before_move) > 0.2, "Model follows movement")
	var old: Node3D = item.get_node("ArmoryDisplay").get("slot_nodes")["stock"] as Node3D
	latest.parts.frame.hp = 12
	latest.stats = C.stats(latest)
	ExpeditionManager.collect_supplies({"parts": 4})
	Armory.service(actor,true)
	await frames()
	check(latest.parts.frame.get("field_repaired",false) and latest.parts.frame.hp == 42, "Field patch updates only decorative state and existing HP")
	var display := item.get_node("ArmoryDisplay")
	check(display.get("slot_nodes")["frame"].get_meta("patched") and display.get("slot_nodes")["stock"] == old, "Field repair refreshes one damaged slot")
	Armory.tick(actor, 4.0)
	contact.error = INF
	item.call("kick")
	await frames(2)
	check(item.get("recoil") > 0.0, "Cosmetic recoil triggered")
	check(contact.error < 0.002, "Both hands track recoil")
	rig.skeleton_updated.disconnect(record)
	await capture(actor, "held_armory_player")
	actor.is_carrying_heavy = true
	await frames()
	check(not item.visible, "Hidden when hands occupied")
	actor.is_carrying_heavy = false
	await frames()
	check(item.visible, "Restored after carrying")
	if manager.members.size() > 1:
		var mate: PlayerController = manager.members[1]
		var mate_item := held(mate)
		check(mate_item != null and mate_item.is_visible_in_tree(), "Companion uses same model")
		manager.select_leader(1)
		await frames()
		check(manager.get_active_leader() == mate and mate_item.visible, "Leader switch retains own model")
		await capture(mate, "held_armory_companion")
		manager.select_leader(0)
		var ai := mate.get_node("SquadMateAI") as SquadMateAI
		ai.enter_downed()
		await frames()
		check(not mate_item.visible, "Downed companion item hidden")
		var carrier := actor.get_node("SquadMateAI") as SquadMateAI
		check(carrier.pickup_downed_mate(mate), "Pick up injured companion")
		await frames()
		check(not item.visible, "Hands occupied by injured companion")
		carrier.drop_carried_mate()
		await frames()
		check(item.visible, "Releasing injured restores visual")
	else:
		check(false, "A companion was spawned")
	print("HELD ARMORY RESULT: ", failures)
	get_tree().quit(failures)
