extends Node

const CLEAN := preload("res://scripts/building/coplanar_face_cleanup.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await _wait(30)
	var floor_ := (get_tree().get_first_node_in_group("apartment_slots") as ApartmentSlot).get_floor() as BuildingFloor
	_check(int(floor_.get_meta("coplanar_faces_removed", 0)) > 0, "Base duplicate faces removed: %d" % int(floor_.get_meta("coplanar_faces_removed", 0)))
	var mesh_count := 0
	for mesh: MeshInstance3D in floor_.find_children("*", "MeshInstance3D", true, false):
		if mesh.is_in_group("base_wall_visuals") and mesh.mesh is ArrayMesh:
			mesh_count += 1
	_check(mesh_count > 0, "Base uses clipped render meshes (%d)" % mesh_count)

	# Known overlap: the second box is twice as wide, half of its same-facing
	# surface survives exactly, with its physics collider left untouched.
	var probe := Node3D.new()
	get_tree().root.add_child(probe)
	probe.position = Vector3(5000, 0, 5000)
	var a := CSGBox3D.new()
	a.size = Vector3(2, 2, 0.4)
	a.use_collision = true
	probe.add_child(a)
	var b := CSGBox3D.new()
	b.size = Vector3(4, 2, 0.4)
	b.position.x = 1
	b.use_collision = true
	probe.add_child(b)
	var pair: Array[GeometryInstance3D] = [a, b]
	_check(CLEAN._clean(pair) == 5, "Partial overlap removes only five overlapping visible faces")
	var clipped := b.get_node_or_null("CleanRenderFaces") as MeshInstance3D
	_check(clipped != null and b.layers == 0 and b.size == Vector3(4, 2, 0.4) and b.use_collision, "Original size/collider retained; clipped Mesh replaces render only")
	if clipped != null:
		var arrays := clipped.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var area := 0.0
		for i in range(0, vertices.size(), 3):
			if normals[i].z > 0.9:
				area += (vertices[i + 1] - vertices[i]).cross(vertices[i + 2] - vertices[i]).length() * 0.5
		_check(is_equal_approx(area, 4.0), "Visible non-overlapping half has exact area (4m2)")
	if clipped != null:
		var repeated_a := CSGBox3D.new()
		repeated_a.size = a.size
		repeated_a.use_collision = true
		probe.add_child(repeated_a)
		var repeated_b := CSGBox3D.new()
		repeated_b.size = b.size
		repeated_b.position = b.position
		repeated_b.use_collision = true
		probe.add_child(repeated_b)
		var repeat_pair: Array[GeometryInstance3D] = [repeated_a, repeated_b]
		_check(CLEAN._clean(repeat_pair) == 5 and repeated_b.get_node("CleanRenderFaces").mesh == clipped.mesh, "Exact clipped resource reused with independent colliders")
	var part := preload("res://scripts/expedition/interior_parts.gd")
	var solid_a := part.solid(probe,Vector3.ZERO,Vector3(0.6,1.2,0.9))
	var solid_b := part.solid(probe,Vector3.RIGHT,Vector3(0.6,1.2,0.9))
	_check(solid_a.get_child(0).shape == solid_b.get_child(0).shape and solid_a.get_child(0) != solid_b.get_child(0), "Static shape resource shared, independent collision nodes kept")
	var wall_a := SURFACE.wall_visual(Vector3(1.2,2.7,0.2), "wall_shared_concrete_panel")
	var wall_b := SURFACE.wall_visual(Vector3(1.2,2.7,0.2), "wall_shared_concrete_panel")
	probe.add_child(wall_a)
	probe.add_child(wall_b)
	_check(wall_a.mesh == wall_b.mesh and wall_a.get_node("WallShadowCaster").mesh == wall_a.mesh, "Immutable identical wall and shadow box resources shared")
	probe.queue_free()
	# The acceleration structure must return exactly the same pieces as a
	# brute-force plane scan, including negative coordinates and bucket edges.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5520
	var planes := {}
	var prior: Array[Rect2] = []
	var identical := true
	var key := Vector3i(1, 1, 0)
	for i in range(160):
		var rect := Rect2(Vector2(rng.randi_range(-64,64),rng.randi_range(-64,64)), Vector2(rng.randi_range(1,32),rng.randi_range(1,32)))
		var expected: Array[Rect2] = [rect]
		for old: Rect2 in prior:
			var next: Array[Rect2] = []
			for piece: Rect2 in expected:
				next.append_array(CLEAN._subtract(piece, old))
			expected = next
			if expected.is_empty():
				break
		identical = identical and CLEAN._cover_face(planes, key, rect) == expected
		prior.append(rect)
	_check(identical, "Indexed clipping matches brute-force pieces on 160 deterministic negative/positive/boundary rectangles")

	if DisplayServer.get_name() != "headless":
		await _capture(floor_, Vector3(-3.2, 0, -5.6), "base")
	EconomyManager.add_resource("fuel", 30)
	var dest: Dictionary = ExpeditionManager.get_floor_destinations()[0]
	_check(ExpeditionManager.start_destination(str(dest.floor_number), [], true, false), "Start actual numbered expedition")
	await _wait(45)
	var sector := ExpeditionManager.active_sector
	if sector == null:
		get_tree().quit(1)
		return
	_check(int(sector.generation_stats.get("coplanar_faces_removed", 0)) > 0, "Expedition duplicate faces removed: %d" % int(sector.generation_stats.get("coplanar_faces_removed", 0)))
	var csg_count := 0
	var complete := true
	var attached_wall: CSGBox3D
	for room: ModularRoom in sector._get_all_modular_rooms():
		for wall: CSGBox3D in room.get_node("Walls").find_children("*", "CSGBox3D", true, false):
			if wall.layers == 0:
				csg_count += 1
				complete = complete and wall.use_collision
				if wall.has_node("CleanRenderFaces"):
					attached_wall = wall
	_check(csg_count > 0 and complete, "Duplicate render disabled but every original collider survives (%d)" % csg_count)
	if DisplayServer.get_name() != "headless" and attached_wall != null:
		await _capture(sector, attached_wall.global_position - Vector3.UP * attached_wall.global_position.y + Vector3.UP * sector.global_position.y, "expedition")
	print("COPLANAR CLEANUP: ", "OK" if failures == 0 else "FAIL")
	get_tree().quit(failures)

func _capture(floor_: BuildingFloor, target: Vector3, label: String) -> void:
	floor_.set_process(false)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 16
	get_tree().root.add_child(camera)
	for i in range(2):
		var direction := Vector3(1 if i == 0 else -1, 1.25, 1).normalized()
		camera.global_position = target + direction * 30.0
		camera.look_at(target)
		camera.make_current()
		SURFACE.update_wall_fade(target + Vector3(1000, 0, 1000), direction)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/coplanar_%s_%d.png" % [label, i]))
	camera.queue_free()
	floor_.set_process(true)

func _wait(frames: int) -> void:
	for i in range(frames):
		await get_tree().physics_frame

func _check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1