extends Node

var failures: int = 0
var player: PlayerController
var right: BlastDoor
var left: BlastDoor

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await _wait(40)
	player = get_tree().get_first_node_in_group("player") as PlayerController
	right = main.find_child("BlastDoorRight", true, false) as BlastDoor
	left = main.find_child("BlastDoorLeft", true, false) as BlastDoor
	_check(right != null and left != null, "Both doors exist")
	if right == null or left == null:
		get_tree().quit(1)
		return
	left.close()
	await _wait(20)
	_check(right.is_open and not _world_blocked(right), "Open right passage clear before raid")
	_check(not left.is_open and _world_blocked(left), "Closed left passage solid before raid")
	_check(not right.door_mesh.visible, "Open door no longer floats overhead")
	var decorative := right.door_mesh.get_node("CSGBox3D") as CSGBox3D
	_check(not decorative.use_collision, "Decorative leaf starts noncolliding")
	var camera := player.camera_rig.get_active_camera()
	_check(absf(camera.transform.basis.z.y - 0.5778576) < 0.001 and absf(camera.size - 14.0) < 0.1, "Original camera angle and zoom")
	var destinations := ExpeditionManager.get_floor_destinations()
	_check(ExpeditionManager.start_destination(str(destinations[0].floor_number), [], true, false), "Started real numbered raid")
	await _wait(30)
	while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
		await get_tree().process_frame
	ExpeditionManager.evacuate()
	await _wait(30)
	_check(not ExpeditionManager.is_expedition_active and player.get_floor_index() == 0, "Returned from real raid")
	_check(right.is_open and not _world_blocked(right), "Open right passage remains clear after raid")
	_check(not left.is_open and _world_blocked(left), "Closed left passage stays solid after raid")
	_check(right.collision_layer == PhysicsManager.TRIGGER_LAYER and not right.door_collider.disabled, "Open door is still interactive but non-solid")
	_check(not right.door_mesh.visible and not decorative.use_collision, "No floating leaf or invisible CSG collider after raid")
	var mask: int = player.collision_mask
	player.collision_mask = PhysicsManager.WORLD_LAYER
	player.global_position = right.global_position + Vector3(-1.3, 0.25, 0)
	player.velocity = Vector3.ZERO
	await _wait(3)
	player.move_and_collide(Vector3(2.6, 0, 0))
	_check(player.global_position.x > right.global_position.x + 0.65, "Player physically walks through open door")
	player.collision_mask = mask
	right.close()
	await _wait(20)
	_check(not right.is_open and right.door_mesh.visible and _world_blocked(right), "Open door can be closed again")
	right.open()
	await _wait(20)
	_check(right.is_open and not right.door_mesh.visible and not _world_blocked(right), "Reopening restores passage")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/door_return_camera.png"))
	print("DOOR RETURN RESULT: ", "OK" if failures == 0 else "FAIL", " (", failures, " failures)")
	get_tree().quit(failures)

func _world_blocked(door: BlastDoor) -> bool:
	var center: Vector3 = door.global_position + Vector3.UP
	var query := PhysicsRayQueryParameters3D.create(center - Vector3(0.9, 0, 0), center + Vector3(0.9, 0, 0), PhysicsManager.WORLD_LAYER, [player.get_rid()])
	return not player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _wait(frames: int) -> void:
	for i in range(frames):
		await get_tree().physics_frame

func _check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ", message)
	if not ok:
		failures += 1