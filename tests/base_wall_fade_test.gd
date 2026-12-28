extends Node

var failures: int = 0

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await _wait_frames(30)
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var wall: MeshInstance3D
	var other: MeshInstance3D
	var apartment_height_ok: bool = false
	for mesh: MeshInstance3D in get_tree().get_nodes_in_group("base_wall_visuals"):
		if is_equal_approx(mesh.global_position.z, 11.0) and absf(mesh.global_position.x) < 0.01:
			wall = mesh
		elif is_equal_approx(mesh.global_position.z, -11.0) and absf(mesh.global_position.x) < 0.01:
			other = mesh
		if mesh.get_parent() is StaticBody3D and is_equal_approx((mesh.get_meta("unclipped_box", mesh.mesh) as BoxMesh).size.y, 2.5):
			apartment_height_ok = true
	_check(wall != null and other != null and apartment_height_ok, "Full height apartment and hall walls")
	if wall == null or other == null:
		get_tree().quit(1)
		return
	var upper := Vector3(0, 1.8, 10.8)
	var top := Vector3(0, 2.65, 10.8)
	var low := Vector3(0, 0.12, 10.8)
	var camera := get_viewport().get_camera_3d()
	var direction := camera.global_basis.z
	var toward := Vector3(direction.x, 0.0, direction.z).normalized()
	var lateral := toward.cross(Vector3.UP)
	var surface := preload("res://scripts/building/base_surface.gd")

	player.global_position = Vector3(0, 0.4, 0.0)
	await _wait_frames(30)
	_check(is_equal_approx(wall.call("opacity_at", upper), 1.0), "Far wall opaque")
	_check(is_equal_approx(wall.call("opacity_at", upper, Vector2(0.5,0.99)),1.0), "Far wall remains opaque at bottom edge")

	player.global_position = Vector3(0, 0.4, 7.1)
	await _wait_frames(30)
	_check(wall.call("opacity_at", Vector3(0, 0.8, 10.8)) < 0.02, "Corner visible at 3.7 meters")
	_check(wall.call("opacity_at", low) > 0.95, "Wall base remains visible")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/wall_occlusion_corner.png"))

	player.global_position = Vector3(0, 0.4, 10.2)
	await _wait_frames(30)
	_check(wall.call("opacity_at", upper) < 0.02, "Near wall upper portion completely clears")
	_check(is_equal_approx(other.call("opacity_at", Vector3(0, 1.8, -10.8)), 1.0), "Distant wall remains opaque")
	_check(wall.call("opacity_at", low) > 0.98, "Foreground wall footing remains visible")
	_check(is_equal_approx(wall.call("opacity_at", upper, Vector2(0.01, 0.5)), wall.call("opacity_at", upper)), "Left screen edge does not affect wall opacity")
	_check(is_equal_approx(wall.call("opacity_at", upper, Vector2(0.5, 0.99)), wall.call("opacity_at", upper)), "Bottom screen edge does not affect near wall opacity")
	var query := PhysicsRayQueryParameters3D.create(Vector3(0, 1.8, 10.4), Vector3(0, 1.8, 11.4))
	query.exclude = [player.get_rid()]
	_check(not player.get_world_3d().direct_space_state.intersect_ray(query).is_empty(), "Full-height collision preserved")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/wall_occlusion_near.png"))

	player.global_position = Vector3(0, 0.4, -10.2)
	await _wait_frames(30)
	_check(other.call("opacity_at", Vector3(0, 2.1, -10.8)) < 0.02, "Nearby background wall clears as well")
	_check(is_equal_approx(wall.call("opacity_at", upper), 1.0), "Wall restores opacity")

	# Full circle, with additional reach for foreground obstruction.
	var foot := Vector3(0, 0.4, 10.8)
	for angle in range(0, 360, 45):
		var radial := Vector3(cos(deg_to_rad(angle)), 0.0, sin(deg_to_rad(angle)))
		surface.update_wall_fade(foot + radial * 3.7, direction)
		_check(wall.call("opacity_at", upper) < 0.02, "Full circle clears at %d degrees" % angle)
	surface.update_wall_fade(foot + toward * 7.0, direction)
	_check(is_equal_approx(wall.call("opacity_at", upper), 1.0), "Distant rear wall stays opaque")
	surface.update_wall_fade(foot - toward * 7.0, direction)
	_check(wall.call("opacity_at", upper) < 0.02, "Seven-meter foreground wall can actually obscure nearby objects")
	surface.update_wall_fade(foot - lateral * 3.0, direction)
	_check(wall.call("opacity_at", upper) < 0.02, "Nearby side corner opens even outside the central camera ray")
	surface.update_wall_fade(foot - lateral * 7.0, direction)
	_check(is_equal_approx(wall.call("opacity_at", upper), 1.0), "Same-distance side wall does not obscure the focus")
	surface.update_wall_fade(foot - toward * 9.4, direction)
	var partial: float = wall.call("opacity_at", top)
	_check(partial > 0.0 and partial < 1.0, "Projected outer edge transitions smoothly")
	_check(wall.call("opacity_at", low) > 0.98, "Transition always retains the footing")
	surface.update_wall_fade(foot - toward * 12.0, direction)
	_check(is_equal_approx(wall.call("opacity_at", top), 1.0), "Wall outside projected zone stays solid")
	surface.update_wall_fade(foot - toward * 2.0 + Vector3.UP * 4.0, direction)
	_check(is_equal_approx(wall.call("opacity_at", upper), 1.0), "Walls on another floor stay opaque")
	surface.update_wall_fade(foot - toward * 7.0, Vector3.UP.lerp(toward, 0.12).normalized())
	_check(is_equal_approx(wall.call("opacity_at", upper), 1.0), "Steep camera projects less obstruction")
	print("WALL FADE: ", "OK" if failures == 0 else "FAIL", " | failures=", failures)
	get_tree().quit(failures)

func _wait_frames(frames: int) -> void:
	for i in range(frames):
		await get_tree().physics_frame

func _check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1