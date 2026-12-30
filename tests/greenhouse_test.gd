extends "res://tests/expedition_layout_test.gd"

const CFG := preload("res://data/default_expedition_config.tres")
const LAYOUT := preload("res://scripts/expedition/greenhouse_layout.gd")
var seen := {}

func reaches(nav: RID, from: Vector3, goal: Vector3, tolerance := 2.5) -> bool:
	var query := NavigationPathQueryParameters3D.new()
	query.map = nav
	query.start_position = from
	query.target_position = goal
	query.path_search_max_polygons = ExpeditionSector.ROUTE_SEARCH_LIMIT
	var result := NavigationPathQueryResult3D.new()
	NavigationServer3D.query_path(query,result)
	return result.path.size()>1 and result.path[-1].distance_to(goal)<=tolerance

func _check_props(room: ModularRoom, blocked: Array[String]) -> void:
	var props := {}
	var inverse := room.global_transform.affine_inverse()
	var obstacles := {}
	for shape: CollisionShape3D in room.get_node("FunctionalInterior").find_children("*","CollisionShape3D",true,false):
		if shape.get_parent() is StaticBody3D and shape.shape is BoxShape3D:
			var size: Vector3 = shape.shape.size
			obstacles[shape.get_parent()] = inverse*shape.global_transform*AABB(-size/2,size)
	for node: Node3D in room.find_children("Prop_*","Node3D",true,false):
		var key := str(node.get_meta("prop_key",""))
		if not key.begins_with("greenhouse/"):
			continue
		key = key.trim_prefix("greenhouse/")
		seen[key] = true
		var local := LAYOUT.PROP._bounds(node,node.get_child(0))
		var bounds: AABB = inverse*node.global_transform*local
		if bounds.position.y < -0.02 or bounds.position.x < -20.72 or bounds.position.z < -20.72 or bounds.end.x>42*room.grid_size.x-21.28 or bounds.end.z>42*room.grid_size.y-21.28:
			blocked.append(key+" outside "+str(bounds))
		for other: AABB in props:
			if other.intersects(bounds.grow(-0.012)):
				blocked.append(key+" overlaps "+props[other]+" "+str(bounds.get_center()))
		for body: StaticBody3D in obstacles:
			if body != node.get_parent() and obstacles[body].intersects(bounds.grow(-0.012)):
				blocked.append(key+" vs "+str(body.get_parent().name)+" "+str(bounds.get_center()))
		props[bounds] = key

func _check_wing(room: ModularRoom, blocked: Array[String]) -> void:
	if not (room.has_meta("inner_zones") or room.has_meta("waiting_hall") or room.has_meta("gallery_axis")):
		return
	var floor_mat := room.get_node("Floor").material as ShaderMaterial
	if not floor_mat or not floor_mat.get_shader_parameter("footprint"):
		blocked.append("missing room contact map")
		return
	for child in room.get_children():
		if child is AnomalyZone and child.cold_damage_per_sec==0:
			var center := Vector2(child.position.x,child.position.z)
			var sensor := child.get_child(0) as CollisionShape3D
			if not sensor or not sensor.shape is BoxShape3D or sensor.shape.size!=Vector3(7,2,7):
				blocked.append("changed anomaly bounds")
			if center not in [floor_mat.get_shader_parameter("spore_center"),floor_mat.get_shader_parameter("shift_center")]:
				blocked.append("unmarked anomaly")
	var circuit: Array = room.get_meta("greenhouse_circuit",[])
	if circuit.size()!=2 or floor_mat not in circuit:
		blocked.append("wrong greenhouse circuit")
	for material: ShaderMaterial in circuit:
		if material.get_shader_parameter("powered")!=room.is_lit:
			blocked.append("wrong greenhouse lighting")
	for wall in room.get_node("Walls").get_children():
		if wall is CSGBox3D and not wall.material.get_shader_parameter("greenhouse_band"):
			blocked.append("missing wall band")
	for mesh in room.find_children("IrrigationPipes","MeshInstance3D",true,false):
		if not mesh.get_parent().is_in_group("wall_attachments") or mesh.get_child_count()!=0:
			blocked.append("unmounted pipes or extra geometry")

func _check_hall(room: ModularRoom, nav: RID, entry: Vector3, blocked: Array[String]) -> void:
	var center := room.get_node("FunctionalInterior/Landmark") as Node3D
	for name in ["OysterFans","RootNetwork"]:
		var art := center.get_node_or_null(name) as MeshInstance3D
		if not art or not art.mesh or art.mesh.get_surface_count()!=1:
			blocked.append("missing hall mesh "+name)
	# The report, two work areas, bedside aisle and gap behind pier 04.
	for point in [Vector2(-8,4),Vector2(-6.45,5.5),Vector2(12,-5),Vector2(-11.3,6.8),Vector2(6.5,8)]:
		if not reaches(nav,entry,center.to_global(Vector3(point.x,0.1,point.y)),0.85):
			blocked.append("hall "+str(point))
	# Check actual static volumes along both aisles, excluding interaction triggers.
	for shape: CollisionShape3D in center.find_children("*","CollisionShape3D",true,false):
		if shape.get_parent() is StaticBody3D and shape.shape is BoxShape3D:
			var size: Vector3 = shape.shape.size
			var bounds := center.global_transform.affine_inverse()*shape.global_transform*AABB(-size/2,size)
			if (bounds.position.x<2.6 and bounds.end.x> -2.6) or (bounds.position.z<2.6 and bounds.end.z> -2.6):
				blocked.append("narrow hub aisle "+str(bounds))

func _run() -> void:
	var seeds := [78533,54001,54006]
	if "--stress" in OS.get_cmdline_user_args():
		seeds.append_array([701,10612,54002,54003,54004,54005,54007,54008,54009,54010])
	for seed_value in seeds:
		var sector := ExpeditionSector.new()
		sector.building_config = load(ExpeditionManager.BUILDING_CONFIG_PATH)
		sector.systems_enabled = false
		sector.position = CFG.sector_offset
		add_child(sector)
		sector.build("deep",CFG,"GREENHOUSE",seed_value)
		var metrics := sector.generator.build_metrics
		print("GREENHOUSE ",seed_value," ",metrics)
		if FileAccess.file_exists("res://native/bin/greenhouse.dll") and OS.has_feature("windows"):
			check(metrics.planner=="rust","Rust planner")
		var nav := sector.nav_region.get_navigation_map()
		var entry := sector.get_entry_position()
		# The server may publish the map several frames after baking finishes.
		var deadline := Time.get_ticks_msec()+20000
		while not metrics.has("nav_bake_usec") or NavigationServer3D.map_get_closest_point(nav,entry).distance_to(entry)>5.0:
			if Time.get_ticks_msec()>deadline:
				check(false,"Navigation map unavailable for %d"%seed_value)
				get_tree().quit(1)
				return
			await get_tree().physics_frame
		var blocked: Array[String] = []
		if not reaches(nav,entry,sector.get_exit_position()):
			blocked.append("lift")
		_check_hall(sector._landmark,nav,entry,blocked)
		var cocoon := sector._landmark.get_node("FunctionalInterior/Landmark/Cocoon") as StaticBody3D
		for side in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
			var point := cocoon.to_global(side*1.72+Vector3.DOWN*1.43)
			if not reaches(nav,entry,point,0.8):
				blocked.append("cocoon "+str(side))
		for room in sector._get_all_modular_rooms():
			var label := str(room.get_meta("route_label"))
			var distance := int(room.get_meta("irrigation_distance",-1))
			var trails := 0
			for gate in room.get_sockets():
				if gate.has_node("Mycelium"):
					trails += 1
					if gate.get_node("Mycelium").material_override!=LAYOUT._fibres:
						blocked.append(label+" repainted trail")
					if not gate.connected_to or gate.connected_to.get_parent().get_parent().get_meta("irrigation_distance")!=distance-1:
						blocked.append(label+" wrong trail")
				if gate.connected_to and not reaches(nav,room.global_position,gate.global_position,1.25):
					blocked.append(label+" door "+str(gate.name))
			if distance<0 or trails!=int(room!=sector._landmark):
				blocked.append(label+" irrigation")
			if room.category==ModularRoom.RoomCategory.ENTRY_LIFT:
				continue
			_check_props(room,blocked)
			_check_wing(room,blocked)
			if not reaches(nav,entry,sector._get_room_spawn_point(room)):
				blocked.append(label+" room")
			for point in room.loot_spawn_points:
				if not reaches_interaction(nav,room.global_position,point.global_position):
					blocked.append(label+" loot")
			for panel in room.find_children("*","TechPanel",true,false):
				if not reaches(nav,entry,panel.global_position):
					blocked.append(label+" panel")
			for target in room.get_meta("inner_targets",[]):
				if not reaches(nav,room.global_position,room.to_global(target),1.05):
					blocked.append(label+" inner "+str(target))
			for patrol in room.get_meta("patrol_sites",[]):
				if not reaches(nav,room.global_position,room.to_global(patrol.position),0.95):
					blocked.append(label+" patrol "+str(patrol.position))
			for zone in room.get_meta("inner_zones",[]):
				check_zone(room,zone,blocked)
		for stall in get_tree().get_nodes_in_group("hall_stalls"):
			if sector.is_ancestor_of(stall):
				for offset in [Vector3(2.8,0,4.7),Vector3(3.6,0,-2.6)]:
					if not reaches(nav,entry,stall.to_global(offset),1.1):
						blocked.append("stall "+str(stall.get_meta("site")))
		for item in get_tree().get_nodes_in_group("field_supplies"):
			if sector.is_ancestor_of(item) and not reaches(nav,entry,item.global_position,2.1):
				blocked.append("supplies "+str(item.global_position))
		for logbook in get_tree().get_nodes_in_group("shift_logs"):
			if sector.is_ancestor_of(logbook):
				var front: Vector3 = logbook.get_parent().to_global(Vector3(logbook.position.x,0.1,1.15))
				if not reaches(nav,entry,front,0.85):
					blocked.append("desk "+str(front))
		for lamp in get_tree().get_nodes_in_group("raid_lamps"):
			if sector.is_ancestor_of(lamp) and lamp.phyto_material:
				seen["42_phytolamp"] = true
				lamp.fed = false
				lamp.refresh(2.0,false)
				if lamp.phyto_material.emission_energy_multiplier>0.0:
					blocked.append("unpowered phytolamp")
		check(blocked.is_empty(),"Access and zones "+str(blocked))
		sector.queue_free()
		await wait_frames(6)
	var missing := LAYOUT.SIZES.keys().filter(func(key): return not seen.has(key))
	check(missing.is_empty(),"Greenhouse GLBs mounted %d, missing %s"%[seen.size(),missing])
	get_tree().quit(1 if failures else 0)
