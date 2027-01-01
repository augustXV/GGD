extends Node
const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, title: String) -> void:
	print("PASS: " if ok else "FAIL: ", title)
	if not ok:
		failures += 1

func frames(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame

func _numbers(card: Control) -> int:
	var count := 0
	for node: Node in card.find_children("*", "Label", true, false):
		var label := node as Label
		if label.is_visible_in_tree() and label.text.strip_edges().is_valid_int():
			count += 1
	return count

func _supported(plate: Node3D) -> bool:
	var wall := plate.get("support") as GeometryInstance3D
	var label := plate.get_child(1) as Label3D if plate.get_child_count() > 1 else null
	if not is_instance_valid(wall) or label == null or label.text.is_empty() or label.billboard != BaseMaterial3D.BILLBOARD_DISABLED:
		return false
	var size := wall.get_aabb().size
	var axis := 0 if size.x < size.z else 2
	var local := wall.to_local(plate.global_position)
	var normal := (wall.global_basis.inverse() * plate.global_basis.z).normalized()
	return absf(absf(local[axis]) - size[axis] * 0.5) < 0.07 and absf(normal[axis]) > 0.99 and local[axis] * normal[axis] > 0.0

func _fade_mount(mount: Node3D, name_: String) -> void:
	var wall := mount.get("support") as GeometryInstance3D
	if not is_instance_valid(wall):
		check(false, name_ + " has a wall")
		return
	var mat := (wall.material if wall is CSGBox3D else wall.material_override) as ShaderMaterial
	var normal := mount.global_basis.z.normalized()
	var direction := (-normal + Vector3.UP).normalized()
	var focus := mount.global_position + normal * 0.8
	focus.y = wall.global_position.y - float(mat.get_shader_parameter("wall_height")) * 0.5 + 0.4
	SURFACE.update_wall_fade(focus, direction)
	mount.call("_process", 0.0)
	check(not mount.visible and float(mount.call("opacity_at", mount.global_position)) < 0.95, name_ + " hidden with its support")
	SURFACE.update_wall_fade(focus + Vector3(50, 0, 50), direction)
	mount.call("_process", 0.0)
	check(mount.visible and float(mount.call("opacity_at", mount.global_position)) > 0.98, name_ + " restored with its support")

func _capture(plate: Node3D, name_: String) -> void:
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	get_tree().current_scene.add_child(camera)
	var previous := get_viewport().get_camera_3d()
	var normal := plate.global_basis.z.normalized()
	var side := plate.global_basis.x.normalized()
	for zoom: int in [6, 14]:
		camera.size = zoom
		for angle in [-1.0, 1.0]:
			camera.global_position = plate.global_position + normal * 8.0 + side * 3.0 * angle + Vector3.UP * 3.0
			camera.look_at(plate.global_position)
			camera.make_current()
			SURFACE.update_wall_fade(plate.global_position + Vector3(60, 0, 60), camera.global_basis.z)
			await frames(2)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/%s_%s_%d.png" % [name_, "left" if angle < 0 else "right", zoom]))
	if is_instance_valid(previous):
		previous.make_current()
	camera.queue_free()

func _run() -> void:
	GameManager.current_floor_id = "54317"
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	var widget := (main.get_node("Hud") as HudController)._squad_widget
	check(_numbers(widget._card_nodes[0].card) == 0, "Base portrait has no visible number")
	check(not get_tree().get_nodes_in_group("wall_attachments").is_empty(), "Base mounts have support")
	EconomyManager.add_resource("fuel", 30)
	check(ExpeditionManager.start_expedition("shallow", "RESIDENTIAL", [], true, "54320", "", true, 54320), "Residential seed 54320")
	await frames(40)
	var sector := ExpeditionManager.active_sector
	if not is_instance_valid(sector):
		check(false, "Expedition built")
		get_tree().quit(1)
		return
	var squad := ExpeditionManager.squad_manager
	check(squad.members.size() >= 2, "Squad available for portrait switching")
	for i in squad.members.size():
		check(_numbers(widget._card_nodes[i].card) == 0, "Healthy raid portrait has no visible number %d" % i)
	if squad.members.size() >= 2:
		var key := InputEventKey.new()
		key.keycode = KEY_2
		key.physical_keycode = KEY_2
		key.pressed = true
		squad._unhandled_input(key)
		check(squad.leader_index == 1, "Number key still selects second fighter")
		key.keycode = KEY_1
		key.physical_keycode = KEY_1
		squad._unhandled_input(key)
		var injured := squad.members[squad.members.size() - 1]
		injured.take_damage(10000)
		await frames(2)
		var ai := injured.get_node("SquadMateAI") as SquadMateAI
		var timer: Label = widget._card_nodes[squad.members.size() - 1].key
		check(ai.is_downed and timer.is_visible_in_tree() and timer.text.ends_with(" с"), "Downed portrait shows its timer")
	var plaques: Array[Node] = get_tree().get_nodes_in_group("wall_plaques")
	var socket_count := 0
	var socket_valid := 0
	var passages := {}
	for node: Node in plaques:
		var plate := node as Node3D
		if plate == null:
			continue
		if plate.has_meta("socket"):
			socket_count += 1
			var socket := plate.get_meta("socket") as RoomSocket
			var local := socket.to_local(plate.global_position)
			if _supported(plate) and absf(local.x) >= 2.5 and absf(local.z) <= 0.4 and plate.global_basis.z.dot(-socket.get_outward_direction()) > 0.99:
				socket_valid += 1
		elif plate.has_meta("passage_sign"):
			var id := str(plate.get_parent().name)
			if id in ["Passage3", "Passage17"]:
				passages[id] = plate
	check(socket_count > 0 and socket_valid == socket_count, "Selective socket plaques supported and oriented (%d/%d)" % [socket_valid, socket_count])
	check(passages.size() == 2, "Seed 54320 has both reported passage plaques")
	for floor_: BuildingFloor in main.find_children("*", "BuildingFloor", true, false):
		floor_.set_process(false)
	sector.set_process(false)
	for id: String in passages:
		var plate: Node3D = passages[id]
		check(_supported(plate), id + " plaque sits on the side wall and faces inward")
		var board := plate.get_child(0) as MeshInstance3D
		var label := plate.get_child(1) as Label3D
		var board_size := (board.mesh as BoxMesh).size
		var text_size := label.get_aabb().size
		check(text_size.x <= board_size.x + 0.04 and text_size.y <= board_size.y + 0.04, id + " text fits its plaque")
		_fade_mount(plate, id)
		if DisplayServer.get_name() != "headless":
			await _capture(plate, id)
	var papers := get_tree().get_nodes_in_group("wall_papers")
	check(not papers.is_empty(), "Residential papers have real supporting walls")
	if not papers.is_empty():
		_fade_mount(papers[0] as Node3D, "Paper")
	print("WALL ATTACHMENT RESULT: ", failures)
	get_tree().quit(failures)
