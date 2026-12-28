extends Node

var failures := 0

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	GameManager.current_floor_id = args[0] if not args.is_empty() else "54321"
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await _wait(40)
	var floor_ := (get_tree().get_first_node_in_group("apartment_slots") as ApartmentSlot).get_floor()
	var gate: Node
	for node in get_tree().get_nodes_in_group("base_expansion_gates"):
		if node.side == 1 and node.stage == 1:
			gate = node
			break
	_check(gate != null and not gate.begin_expansion(), "Masonry unavailable before clue")
	floor_.damage_system("power", 10)
	floor_.repair_system("power", 10)
	# Initial repair reveals one side; the opposite is obtainable by another repair.
	floor_.damage_system("pipes", 10)
	floor_.repair_system("pipes", 10)
	EconomyManager.add_bundle({"parts": 50, "fuel": 50})
	_check(gate.begin_expansion(), "Order discovered masonry opened")
	gate._on_new_day(GameManager.current_day)
	await _wait(100)
	var service: Node = floor_.home_wing_services[0]
	_check(service.state == 0 and not service.slots[0].build("housing"), "Opening gives neither housing nor certificate")
	_check(service.advance() and not service.advance(), "Survey required; rubble blocks repair")
	for slot in service.slots:
		for node in slot.get_children():
			if node is RubblePile:
				node.interact(null)
	_check(service.advance() and service.work_accessible() and not service.usable(), "Repaired external pump accessible before rooms are admitted")
	service.door.interact(null)
	await _wait(5)
	_check(service.usable(), "Physical airtight test and certification")
	var available: ApartmentSlot
	for slot in service.slots:
		if slot.room_can_build():
			available = slot
			break
	_check(available != null and available.build("housing"), "Assign certified housing")
	var housed := false
	for child in available.get_children():
		if child is ResidentController:
			housed = true
	_check(housed, "Resident actually settled in new bedroom")
	if DisplayServer.get_name() != "headless" and args.has("visual"):
		var observer := get_tree().get_first_node_in_group("player") as PlayerController
		observer.global_position = service.work_position() + Vector3.UP * 0.3
		await _wait(60)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/home_wing_visual.png"))
		get_tree().quit(failures)
		return
	for person in get_tree().get_nodes_in_group("residents"):
		person.last_work_day = -1
		person.set_rest_requested(false)
	var nav_map := floor_._base_nav_region.get_navigation_map()
	var limit := 0
	while NavigationServer3D.map_get_closest_point(nav_map, service.work_position()).distance_to(service.work_position()) > 1.5 and limit < 1000:
		limit += 1
		await _wait(1)
	_check(floor_.can_dispatch_to(service.work_position()), "Certified pump dispatch allowed")
	_check(service.request_worker(), "Worker assigned to actual pump")
	var selected := instance_from_id(service.worker_id) as ResidentController if service.worker_id != 0 else null
	var reached := false
	for i in range(3000):
		await get_tree().physics_frame
		if selected != null and not service.maintenance_requested and selected.last_work_day == GameManager.current_day:
			reached = true
			break
	_check(reached, "Worker physically reaches and maintains pump")
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	player.global_position = floor_.to_global(Vector3(0, 0.2, 0))
	_check(service.isolate(true) and not floor_.can_start_wing_patrol(), "Fault stops new outings")
	var elapsed := 0
	while not service.route_closed and elapsed < 3600:
		await get_tree().physics_frame
		elapsed += 1
	_check(service.route_closed and not service.door.is_open and service.door.collision_layer == PhysicsManager.WORLD_LAYER, "Evacuation completes and physical route closes")
	await _wait(120)
	var goal: Vector3 = available.global_position
	var path := NavigationServer3D.map_get_path(nav_map, floor_.global_position, goal, true)
	_check(path.is_empty() or path[-1].distance_to(goal) > 2.0, "Closed gate also blocks navigation")
	_check(service.reopen() and floor_.can_start_wing_patrol() and service.usable(), "Repair restores route and preserved housing")
	await _wait(120)
	path = NavigationServer3D.map_get_path(nav_map, floor_.global_position, goal, true)
	_check(path.size() >= 2 and path[-1].distance_to(goal) < 1.0, "Reopened route physically navigable")
	_check(available.built_type == "housing", "Settled room survives accident and repair")
	EconomyManager.add_resource("fuel", 15)
	var destination: Dictionary = ExpeditionManager.get_floor_destinations()[0]
	_check(ExpeditionManager.start_destination(str(destination.floor_number), [], true, false), "Leave the settled home on a real expedition")
	await _wait(15)
	ExpeditionManager.evacuate()
	await _wait(30)
	_check(not ExpeditionManager.is_expedition_active and is_instance_valid(service) and service.state == 3 and not service.failure and available.built_type == "housing", "Return keeps certified wing, repair and housing")
	print("HOME WING: ", "OK" if failures == 0 else "FAIL", " | ", failures)
	get_tree().quit(failures)

func _wait(frames: int) -> void:
	for i in range(frames):
		await get_tree().physics_frame

func _check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1