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

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	var widget := (main.get_node("Hud") as HudController)._squad_widget
	check(not widget._card_nodes[0].has("key"), "No number on portrait")
	var base_attachments := get_tree().get_nodes_in_group("wall_attachments")
	check(not base_attachments.is_empty(), "Base wall-mounted mailboxes are bound")
	EconomyManager.add_resource("fuel", 30)
	check(ExpeditionManager.start_expedition("shallow", "RESIDENTIAL", [], true, "", "", false), "Residential expedition")
	await frames(40)
	var sector := ExpeditionManager.active_sector
	check(is_instance_valid(sector), "Expedition built")
	if not is_instance_valid(sector):
		get_tree().quit(1)
		return
	var sockets := 0
	for room: ModularRoom in sector._get_all_modular_rooms():
		for socket: RoomSocket in room.get_sockets():
			if socket.is_connected:
				sockets += 1
	var plates: Array[Node] = get_tree().get_nodes_in_group("wall_plaques").filter(func(p: Node): return p.has_meta("socket"))
	var valid := 0
	for p in plates:
		var socket: RoomSocket = p.get_meta("socket")
		var local := socket.to_local(p.global_position)
		var label := p.get_child(1) as Label3D
		if p.support is CSGBox3D and absf(local.x) >= 2.5 and absf(local.z) <= 0.4 and label != null and label.billboard == BaseMaterial3D.BILLBOARD_DISABLED and not label.text.is_empty() and label.visibility_range_end == p.get_child(0).visibility_range_end:
			valid += 1
	check(plates.size() == sockets and valid == sockets, "All connected passage sides have physical plaques (%d/%d)" % [valid, sockets])
	var papers := get_tree().get_nodes_in_group("wall_papers")
	check(not papers.is_empty(), "Residential papers have real supporting walls (%d)" % papers.size())
	if not plates.is_empty() and not papers.is_empty():
		for floor_: BuildingFloor in main.find_children("*", "BuildingFloor", true, false):
			floor_.set_process(false)
		sector.set_process(false)
		var camera := get_viewport().get_camera_3d()
		var direction := camera.global_basis.z
		for attachment in [plates[0], papers[0]]:
			var point: Vector3 = attachment.global_position + Vector3.UP * attachment.sample_height
			var wall: GeometryInstance3D = attachment.support
			var wall_height: float = (wall.material if wall is CSGBox3D else wall.material_override).get_shader_parameter("wall_height")
			var floor_y := wall.global_position.y - wall_height * 0.5
			var focus := Vector3(point.x, floor_y + 0.4, point.z)
			SURFACE.update_wall_fade(focus, direction)
			attachment._process(0.0)
			check(not attachment.visible, "Nearby mount is hidden")
			check(attachment.opacity_at(point) < 0.02, "Attachment fades with nearby wall")
			check(is_equal_approx(attachment.opacity_at(point, Vector2(0.01, 0.5)), attachment.opacity_at(point)), "Attachment unaffected by screen edge")
			SURFACE.update_wall_fade(focus + Vector3(50,0,50), direction)
			attachment._process(0.0)
			check(attachment.visible, "Distant mount restored immediately")
			check(attachment.opacity_at(point) > 0.98, "Attachment returns when wall restores")
		if DisplayServer.get_name() != "headless":
			var plaque: Node3D = plates[0]
			var fixed := Camera3D.new()
			fixed.projection = Camera3D.PROJECTION_ORTHOGONAL
			fixed.size = 9.0
			main.add_child(fixed)
			fixed.global_position = plaque.global_position + plaque.global_basis.z * 14 + Vector3.UP * 7
			fixed.look_at(plaque.global_position)
			fixed.make_current()
			var point := plaque.global_position
			SURFACE.update_wall_fade(point + Vector3(60,0,60), fixed.global_basis.z)
			await frames(3)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/passage_plaque_preview.png"))
			SURFACE.update_wall_fade(Vector3(point.x, plaque.support.global_position.y - plaque.support.size.y * 0.5 + 0.4, point.z), fixed.global_basis.z)
			await frames(3)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			check(not plaque.visible, "Plaque actually hidden in renderer")
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/passage_plaque_hidden.png"))
	print("WALL ATTACHMENT RESULT: ", failures)
	get_tree().quit(failures)
