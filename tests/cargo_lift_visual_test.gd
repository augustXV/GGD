extends Node

var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func inspect_mount(old: CSGBox3D, expected_size: Vector3, yaw: float) -> Node3D:
	var visual := old.find_child("Prop_custom_elevator", true, false) as Node3D
	check(visual != null and old.layers == 0, "Imported visual replaces original placeholder")
	check(old.size.is_equal_approx(expected_size), "Original elevator dimensions retained")
	if visual == null:
		return null
	check(is_equal_approx(visual.rotation.y, yaw), "Door faces accessible corridor")
	var meshes := visual.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() == 9, "Cargo lift uses nine grouped mesh/material surfaces")
	var textured := true
	var triangles := 0
	for mesh: MeshInstance3D in meshes:
		for i in mesh.mesh.get_surface_count():
			var mat := mesh.get_active_material(i) as StandardMaterial3D
			textured = textured and mat != null and mat.albedo_texture != null
			var arrays := mesh.mesh.surface_get_arrays(i)
			triangles += arrays[Mesh.ARRAY_INDEX].size() / 3
	check(textured, "All cargo lift materials have authored texture maps")
	check(triangles > 1000 and triangles < 4000, "Low-poly cargo lift triangle budget: %d" % triangles)
	return visual

func capture(lift: Node3D, front: Vector3, label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var target := lift.global_position + Vector3.UP * 1.2
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.8
	add_child(camera)
	camera.global_position = target + front * 7.0 + front.cross(Vector3.UP) * -3.0 + Vector3.UP * 4.0
	camera.look_at(target)
	camera.make_current()
	await frames(5)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	check(image.save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/" + label + ".png")) == OK, "Capture " + label)
	camera.queue_free()

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	var base_lift := main.find_child("ElevatorEntry", true, false) as StaticBody3D
	var cabin := base_lift.get_node("CabinMesh") as CSGBox3D
	inspect_mount(cabin, Vector3(2.2, 2.4, 2.2), 0.0)
	var collider := base_lift.get_node("CollisionShape3D") as CollisionShape3D
	check((collider.shape as BoxShape3D).size.is_equal_approx(Vector3(2.2, 2.4, 2.2)), "Base collision retained")
	var traveller := get_tree().get_first_node_in_group("player") as PlayerController
	traveller.global_position = base_lift.global_position + Vector3(0, 0.2, 2.2)
	await capture(base_lift, Vector3.BACK, "cargo_lift_base")
	EconomyManager.add_resource("fuel", 30)
	EconomyManager.add_resource("ammo", 8)
	check(ExpeditionManager.start_expedition("shallow", "RESIDENTIAL", [], true, "54320", "", false), "Expedition launch retained")
	await frames(25)
	var sector := ExpeditionManager.active_sector
	var exit := sector._entry_room.get_node("ElevatorExit") as StaticBody3D
	var lift := exit.get_node("LiftMesh") as CSGBox3D
	inspect_mount(lift, Vector3(2.2, 2.8, 2.2), PI * 0.5)
	check(lift.use_collision, "Expedition CSG collision retained")
	var leader := ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	leader.global_position = exit.global_position + Vector3(2.6, 0.2, 0)
	await capture(exit, Vector3.RIGHT, "cargo_lift_expedition")
	print("CARGO LIFT RESULT: %d failures" % failures)
	get_tree().quit(failures)
