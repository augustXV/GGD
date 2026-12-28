extends Node

func _ready() -> void:
	call_deferred("_capture")

func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	var seed_text: String = args[0] if not args.is_empty() else "12345"
	GameManager.current_floor_id = seed_text
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in range(45):
		await get_tree().physics_frame
	var rig := get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if rig != null:
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/base_camera_near_" + seed_text + ".png"))
		rig.camera.size = 36
		rig._target_zoom_size = 36
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/base_camera_far_" + seed_text + ".png"))
		var floor_node := main.get_node("BuildingManager").get_child(0) as BuildingFloor
		var query := PhysicsRayQueryParameters3D.create(floor_node.to_global(Vector3(0, 1.8, 10.4)), floor_node.to_global(Vector3(0, 1.8, 11.4)))
		var hit: Dictionary = floor_node.get_world_3d().direct_space_state.intersect_ray(query)
		print("WALL COLLISION: ", not hit.is_empty())
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 26.0
	get_tree().root.add_child(camera)
	camera.global_position = Vector3(0, 30, 23)
	camera.look_at(Vector3.ZERO)
	camera.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/base_overview_" + seed_text + ".png"))
	var selected: ApartmentSlot = null
	for slot: ApartmentSlot in get_tree().get_nodes_in_group("apartment_slots"):
		if slot.layout_variant == ("Раздельные комнаты" if seed_text == "12345" else "Проходная кухня") and slot.layout_rooms >= 2:
			selected = slot
			break
	if selected == null:
		selected = get_tree().get_first_node_in_group("apartment_slots") as ApartmentSlot
	if selected != null:
		var target: Vector3 = selected.global_position
		camera.size = 13.0
		camera.global_position = target + Vector3(4, 12, 10)
		camera.look_at(target)
		camera.make_current()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/base_detail_" + seed_text + ".png"))
		print("BASE VISUAL: ",seed_text," ",selected.display_name)
	get_tree().quit()
