extends SceneTree

const BAKER := preload("res://scripts/expedition/navigation_baker.gd")
var failed := false

func _initialize() -> void:
	call_deferred("_run")

func _box(parent: Node3D, size: Vector3, pos: Vector3) -> void:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.position = pos
	body.add_child(collision)
	parent.add_child(body)

func _run() -> void:
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.cell_size = 0.25
	mesh.cell_height = 0.25
	mesh.agent_radius = 0.25
	region.navigation_mesh = mesh
	root.add_child(region)
	_box(region, Vector3(20, 0.2, 20), Vector3(0, -0.1, 0))
	var wall := CSGBox3D.new()
	wall.size = Vector3(0.5, 3, 6)
	wall.position.y = 1.5
	wall.use_collision = true
	region.add_child(wall)
	BAKER.bake(region)
	var deadline := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		await physics_frame
		OS.delay_msec(3)
		if not region.is_baking() and region.navigation_mesh.get_polygon_count() > 0:
			break
	var map := region.get_navigation_map()
	var ready_by := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < ready_by:
		await physics_frame
		if NavigationServer3D.map_get_closest_point(map, Vector3(-4, 0, 0)).distance_to(Vector3(-4, 0, 0)) < 1.0:
			break
		OS.delay_msec(5)
	var path := NavigationServer3D.map_get_path(region.get_navigation_map(), Vector3(-4, 0.2, 0), Vector3(4, 0.2, 0), true)
	var detour := false
	for p in path:
		if absf(p.z) > 3.0: detour = true
	if not detour:
		print("FAIL: path crosses CSG wall or navigation is empty: ", path)
		failed = true
	region.queue_free()
	for i in 3: await process_frame
	print("NAV_COLLISION_TEST ", "FAIL" if failed else "OK")
	quit(1 if failed else 0)
