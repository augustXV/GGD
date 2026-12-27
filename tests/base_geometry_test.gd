extends Node
var failures: int = 0

func _ready() -> void:
	call_deferred("_run")

func _check(ok: bool, label_text: String) -> void:
	print("PASS: " if ok else "FAIL: ", label_text)
	if not ok:
		failures += 1

func _wait_frames(frames: int) -> void:
	for i in range(frames):
		await get_tree().physics_frame

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	GameManager.current_floor_id = args[0] if not args.is_empty() else "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await _wait_frames(45)
	var apartments: Array[Node] = get_tree().get_nodes_in_group("apartment_slots")
	var rooms: Array[Node] = get_tree().get_nodes_in_group("convertible_rooms")
	var count: int = apartments.size()
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var floor_node := apartments[0].get_floor() as BuildingFloor
	var resident0 := get_tree().get_first_node_in_group("residents") as ResidentController
	var nav_map: RID = resident0.nav_agent.get_navigation_map()
	print("MAPS ",nav_map," world ",player.get_world_3d().navigation_map," regions ",NavigationServer3D.map_get_regions(nav_map)," iteration ",NavigationServer3D.map_get_iteration_id(nav_map)," mesh polys ",floor_node._base_nav_region.navigation_mesh.get_polygon_count())
	NavigationServer3D.map_force_update(nav_map)
	var checks: int = 0
	while NavigationServer3D.map_get_closest_point(nav_map, resident0.home_position).is_zero_approx() and checks < 700:
		await get_tree().physics_frame
		checks += 1
	print("READY WAIT ",checks," frames")
	await get_tree().process_frame
	print("REGION ",floor_node._base_nav_region.enabled," map active ",NavigationServer3D.map_is_active(nav_map)," vertex ",floor_node._base_nav_region.navigation_mesh.vertices[0]," parent ",floor_node.global_position," current ",resident0.global_position," closest home ",NavigationServer3D.map_get_closest_point(nav_map,resident0.home_position))
	print("NAV READY ",NavigationServer3D.map_get_regions(nav_map)," iteration ",NavigationServer3D.map_get_iteration_id(nav_map))
	_check(count == 6, "Six starting apartments")
	_check(get_tree().get_nodes_in_group("technical_slots").size() == 1, "Independent technical bay")
	_check(load("res://scripts/building/rogue_base_builder.gd").CORRIDOR >= 3.0, "Main passage at least 3 m")
	var legal: bool = true
	var routed: int = 0
	var variants: Dictionary = {}
	for apartment: ApartmentSlot in apartments:
		var module := apartment.get_parent()
		var slots: int = 0
		for child: Node in module.get_children():
			if child is ApartmentSlot:
				slots += 1
		legal = legal and apartment.has_fixed_home and apartment.layout_rooms in [2, 3] and slots == apartment.layout_rooms - 1 and module.has_meta("fixed_service") and apartment.layout_area >= 60
		variants[module.get_meta("template_id")] = true
		var bed_path: PackedVector3Array = NavigationServer3D.map_get_path(nav_map, Vector3.ZERO, apartment.to_global(apartment.home_spawn(0)), true)
		legal = legal and bed_path.size() >= 2 and bed_path[-1].distance_to(apartment.to_global(apartment.home_spawn(0))) < 0.8
	_check(legal and variants.size() >= 2, "Fixed residential facilities and 1–2 truly independent rooms")
	for slot: ApartmentSlot in rooms:
		var route: PackedVector3Array = NavigationServer3D.map_get_path(nav_map, Vector3.ZERO, slot.global_position, true)
		if route.size() >= 2 and route[-1].distance_to(slot.global_position) < 0.7:
			routed += 1
		else:
			print("DISCONNECTED ", slot.display_name, " goal ",slot.global_position," path end ",route[-1] if not route.is_empty() else Vector3.ZERO," closest ",NavigationServer3D.map_get_closest_point(nav_map,slot.global_position))
	_check(routed == rooms.size(), "Navigation reaches each room %d/%d" % [routed, rooms.size()])
	var cam: Camera3D = get_viewport().get_camera_3d()
	_check(absf(rad_to_deg(asin(cam.global_basis.z.normalized().y)) - 35.3) < 0.2, "User-approved original isometric camera preserved (35.3 degrees)")
	# Existing occupied bedroom stays home while its convertible room changes purpose.
	var occupied: ApartmentSlot
	for slot: ApartmentSlot in apartments:
		if slot.built_type == "occupied":
			occupied = slot
			break
	var home_before: Vector3 = occupied.home_local if occupied != null else Vector3.ZERO
	_check(occupied != null and occupied.build("lounge", true) and occupied.home_local == home_before, "Occupied room converts without deleting bedroom")
	var useful: ApartmentSlot
	for slot: ApartmentSlot in rooms:
		if slot.room_can_build() and slot != occupied:
			useful = slot
			break
	_check(useful != null and useful.build("farm", true), "Farm fits designated room")
	if useful != null:
		var station := useful.find_children("*", "ProductionStation", true, false)[0] as ProductionStation
		var target: Vector3 = station.work_position()
		var route: PackedVector3Array = NavigationServer3D.map_get_path(nav_map, Vector3.ZERO, target, true)
		_check(route.size() >= 2 and route[-1].distance_to(target) < 0.8, "Production work point reachable")
		var worker := get_tree().get_first_node_in_group("residents") as ResidentController
		worker.global_position = Vector3(0, 0.1, 1.0)
		worker.set_work_specialty("farm")
		worker.last_work_day = -1
		station.claim(worker)
		worker.work_station = station
		EconomyManager.add_resource("fuel", 8)
		await _wait_frames(2200)
		print("WORKER ",worker.global_position," target ",target," claim ",station.worker_id," assigned ",worker.work_station," day ",worker.last_work_day," dist ",worker.global_position.distance_to(target))
		_check(station.pending, "Worker physically gets to workstation and queues production")
	for side: int in [-1, 1]:
		for stage: int in [1, 2]:
			var gate: Node
			for candidate: Node in get_tree().get_nodes_in_group("base_expansion_gates"):
				if candidate.side == side and candidate.stage == stage:
					gate = candidate
					break
			_check(is_instance_valid(gate), "Gate %d/%d" % [side, stage])
			if not is_instance_valid(gate):
				continue
			EconomyManager.add_bundle({"parts": 30, "fuel": 30})
			EconomyManager.add_module("mounting_kit")
			if stage == 1:
				if side == -1:
					_check(gate.get_prompt_text().is_empty() and not gate.begin_expansion(), "Hidden before repair")
				gate.target_floor.damage_system("power", 10)
				gate.target_floor.repair_system("power", 10)
			else:
				_check(gate.discovered, "Second gate revealed by cleared clue and certified upstream")
				for slot in get_tree().get_nodes_in_group("apartment_slots"):
					if slot.apartment_index >= 6 and slot.global_position.x * side > 0:
						for pile in slot.get_children():
							if pile is RubblePile:
								pile.interact(null)
			_check(gate.begin_expansion(), "Gate payment")
			_check(not gate.begin_expansion(), "No double charge")
			var old_count := get_tree().get_nodes_in_group("apartment_slots").size()
			var prev_revision: int = NavigationServer3D.map_get_iteration_id(nav_map)
			gate._on_new_day(GameManager.current_day)
			var waited: int = 0
			while NavigationServer3D.map_get_iteration_id(nav_map) == prev_revision and waited < 1200:
				await get_tree().physics_frame
				waited += 1
			print("EXPANSION NAV WAIT ",waited," revision ",NavigationServer3D.map_get_iteration_id(nav_map))
			await _wait_frames(4)
			await get_tree().process_frame
			var new_slots: Array[Node] = get_tree().get_nodes_in_group("apartment_slots")
			var good := new_slots.size() == old_count + 2
			for slot: ApartmentSlot in new_slots:
				if slot.apartment_index >= old_count:
					var path: PackedVector3Array = NavigationServer3D.map_get_path(nav_map, Vector3.ZERO, slot.global_position, true)
					if path.size() < 2 or path[-1].distance_to(slot.global_position) >= 1.0:
						print("EXPANDED DISCONNECTED ",slot.global_position," end ",path[-1] if not path.is_empty() else Vector3.ZERO)
						good = false
			_check(good, "Expansion opens two physical apartments and valid route")
			var service: Node = floor_node.home_wing_services.back()
			_check(not service.slots[0].room_can_build(), "Opened masonry alone cannot be built")
			_check(service.advance(), "Survey new wing")
			if stage == 1:
				for next_gate in get_tree().get_nodes_in_group("base_expansion_gates"):
					if next_gate.side == side and next_gate.stage == 2:
						_check(not next_gate.discovered and not next_gate.begin_expansion(), "Second gate hidden before rubble clue")
			for slot in service.slots:
				for pile in slot.get_children():
					if pile is RubblePile:
						pile.interact(null)
			_check(service.advance() and service.advance(), "Repair and start airtight test")
			await _wait_frames(5)
			_check(service.usable(), "Physical airtight test certifies wing")
			if stage == 2:
				var throat := floor_node.to_global(Vector3(service.seam, 1.1, service.seal_z))
				var cross := PhysicsRayQueryParameters3D.create(throat - Vector3.RIGHT * 0.6, throat + Vector3.RIGHT * 0.6, PhysicsManager.WORLD_LAYER)
				_check(player.get_world_3d().direct_space_state.intersect_ray(cross).is_empty(), "Hidden apartment passage is physically open")
				var blocked := floor_node.to_global(Vector3(service.seam, 1.1, 0))
				var bypass := PhysicsRayQueryParameters3D.create(blocked - Vector3.RIGHT * 0.6, blocked + Vector3.RIGHT * 0.6, PhysicsManager.WORLD_LAYER)
				_check(not player.get_world_3d().direct_space_state.intersect_ray(bypass).is_empty(), "Old corridor end cannot bypass hidden apartment")
	print("GEOMETRY RESULT: ", "OK" if failures == 0 else "FAIL", " (", failures, ")")
	get_tree().quit(failures)