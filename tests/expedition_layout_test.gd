extends Node

const PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func wait_frames(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame

# Use the same search budget as the live squad on long routes.
func route(nav: RID, start: Vector3, end: Vector3) -> PackedVector3Array:
	var query := NavigationPathQueryParameters3D.new()
	query.map = nav
	query.start_position = start
	query.target_position = end
	query.path_search_max_polygons = ExpeditionSector.ROUTE_SEARCH_LIMIT
	var result := NavigationPathQueryResult3D.new()
	NavigationServer3D.query_path(query,result)
	return result.path

func reaches(nav: RID, from: Vector3, goal: Vector3, tolerance := 2.5) -> bool:
	var path := route(nav,from,goal)
	return path.size() >= 2 and path[-1].distance_to(goal) <= tolerance

func reaches_interaction(nav: RID, from: Vector3, goal: Vector3) -> bool:
	# The crate collider is solid: use the real interaction zone (1.6m ahead
	# plus 0.8m half-width of the crate), not nav on top of the crate.
	for direction: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var sample := goal + direction * 1.85
		var path := route(nav,from,sample)
		if path.size() >= 2 and path[-1].distance_to(sample) < 1.0 and Vector2(path[-1].x - goal.x, path[-1].z - goal.z).length() <= 2.35:
			return true
	return false

func geometry_signature(room: ModularRoom) -> String:
	var result: Array[String] = []
	var interior := room.get_node_or_null("FunctionalInterior")
	if interior != null:
		for body: StaticBody3D in interior.find_children("*", "StaticBody3D", true, false):
			var shape := body.get_child(0) as CollisionShape3D
			if shape != null and shape.shape is BoxShape3D:
				var size := (shape.shape as BoxShape3D).size
				if is_equal_approx(size.y, 2.5):
					result.append(str(room.to_local(body.global_position).snapped(Vector3.ONE * 0.01)) + str(size.snapped(Vector3.ONE * 0.01)))
	result.sort()
	return str(result)

func check_zone(room: ModularRoom, zone: Dictionary, blocked: Array[String]) -> void:
	var groups := [0,0]
	for item: Node3D in room.get_node("FunctionalInterior").get_children():
		if item.is_in_group("passage_furniture") or not (item.is_in_group("room_equipment") or item.is_in_group("raid_worksites")):
			continue
		var p: Vector2 = Vector2(item.position.x,item.position.z)*zone.side
		if p.x<zone.start.x or p.y<zone.start.y or (p.x<zone.start.x+zone.step.x and p.y<zone.start.y+zone.step.y):
			continue
		var annex: bool = p.x>zone.side_cut or p.y>zone.cut
		groups[int(annex)] += 1
		if item.get_meta("activity")!=(zone.profile.annex if annex else zone.activity):
			blocked.append("mixed furnishings "+str(room.get_center_cell()))
	var space: float = (zone.side_cut-zone.start.x)*(zone.cut-zone.start.y)-zone.step.x*zone.step.y
	if groups[0]==0 or groups[0]>maxi(2,ceili(space/24.0)) or ((zone.cut<20 or zone.side_cut<20) and groups[1]==0):
		blocked.append("furniture density %s %s %s" % [room.get_center_cell(),zone.side,groups])

func _run() -> void:
	var parts := preload("res://scripts/expedition/interior_parts.gd")
	var widths := {}
	for line in 6:
		var size := Vector3(3.25,2.5,0.15)
		var left := parts.wall_size(Vector3(-2,1.25,line),size,"wallpaper")
		var right := parts.wall_size(Vector3(2,1.25,line),size,"wallpaper")
		widths[left.z] = true
		check(left==right and left.x==size.x and left.z<=size.z,"Panel span and doorway clearance")
	check(widths.size()==3,"Three partition thicknesses")
	var cfg := ExpeditionConfig.new()
	# Keep the fixture's legacy numeric defaults but use the actual authored scene/recruit pools.
	var authored := preload("res://data/default_expedition_config.tres")
	cfg.standard_room_paths = authored.standard_room_paths.duplicate()
	cfg.unique_room_paths = authored.unique_room_paths.duplicate()
	cfg.recruit_data_pool = authored.recruit_data_pool.duplicate()
	cfg.entry_room_path = authored.entry_room_path
	cfg.nina_data_path = authored.nina_data_path
	var visited := {}
	var galleries := 0
	var profiles: Array = PROFILE.ORDINARY + PROFILE.SPECIAL
	var indices := [0,2,4,6,8,10,1,3,5,7,9,0,0]
	var signatures := {}
	var suites := 0
	var stepped := 0
	var annexes := 0
	var waiting_halls := 0
	var links := 0
	var joins := {"direct": 0, "vestibule": 0, "corridor": 0, "long": 0}
	var corridors := 0
	var furnished := 0
	var equipment := 0
	var wings:=0
	var groups:=0
	var patrols := 0
	var first_shape := ""
	var same_shape := ""
	for i: int in range(indices.size()):
		var biome: String = profiles[indices[i]]
		var seed: int = 701 if i == 11 else (1701 if i == 12 else (701 + i * 991 if i < 6 else 702 + i * 991))
		var sector := ExpeditionSector.new()
		sector.building_config = load(ExpeditionManager.BUILDING_CONFIG_PATH) as BuildingConfig
		sector.systems_enabled = false
		sector.position = Vector3(1500, 0, 1500)
		add_child(sector)
		if i == 0 or i == 11:
			sector.floor_memory = {"has_service": true, "used": {}, "rescued": {}}
		sector.build("shallow", cfg, biome, seed)
		check(sector.visible and sector.is_visible_in_tree(), "Complete sector is visible before the first frame")
		await wait_frames(10)
		var start := Time.get_ticks_msec()
		while sector.nav_region.is_baking() and Time.get_ticks_msec() - start < 16000:
			await get_tree().process_frame
		await wait_frames(5)
		var nav_map := sector.nav_region.get_navigation_map()
		while NavigationServer3D.map_get_closest_point(nav_map, sector.get_entry_position()).distance_to(sector.get_entry_position()) > 5.0 and Time.get_ticks_msec() - start < 16000:
			OS.delay_msec(20)
			await get_tree().physics_frame
		var stats: Dictionary = sector.generation_stats
		var rooms: Array[ModularRoom] = sector._get_all_modular_rooms()
		var keys := {}
		var signature: Array[String] = []
		var geometry: Array[String] = []
		var apart_geometry: Array[String] = []
		for room: ModularRoom in rooms:
			keys[room.get_meta("route_label", "")] = true
			for tile: Vector2i in room.occupied_cells:
				signature.append(str(tile))
			var shape := geometry_signature(room)
			geometry.append(str(room.get_center_cell()) + str(room.get_meta("room_style", "")) + shape)
			if room.get_meta("room_style", "") == "apartments" and room.grid_size == Vector2i.ONE:
				apart_geometry.append(shape)
		signature.sort()
		geometry.sort()
		apart_geometry.sort()
		visited[str(signature)] = true
		var geometry_key := str(signature) + str(geometry)
		if i == 0:
			first_shape = str(apart_geometry)
			signatures["first"] = geometry_key
		if i == 11:
			check(geometry_key == signatures.first, "Repeat seed preserves actual room geometry")
		if i == 12:
			same_shape = str(apart_geometry)
		var label := "%s seed %d: %d cells/%d rooms; %d loops, %d branches, depth %d" % [biome, seed, stats.cells_count, rooms.size(), stats.route_loops, stats.route_branches, stats.route_depth]
		check(stats.cells_count >= 21 and stats.cells_count <= 35 and signature.size() == stats.cells_count, label)
		check(stats.route_loops >= 1 and stats.route_depth >= 3 and stats.route_branches >= 1 and keys.size() == rooms.size(), "Readable connected route graph")
		check(stats.room_styles.size() >= 3, "Distinct room functions")
		var unreachable: Array[String] = []
		var flats := 0
		var blocked: Array[String] = []
		groups+=int(stats.get("patrol_groups",0))
		for bounds:Rect2 in sector.wing_bounds:
			wings+=1
			var owner_room:ModularRoom=sector.wing_bounds[bounds]
			var center:=Vector3(bounds.get_center().x,owner_room.global_position.y,bounds.get_center().y)
			if sector._room_at(center)!=owner_room or not reaches(nav_map,owner_room.global_position,center,1.5):
				blocked.append("wing "+str(bounds))
			for bridge:Rect2 in sector.passages:
				if bridge.intersects(bounds): blocked.append("overlap "+str(bounds))
		links += int(stats.get("shifted_links",0))
		patrols += int(stats.get("indoor_patrols",0))
		for module in rooms:
			if module.has_meta("waiting_hall"):
				waiting_halls += 1
				if module.has_meta("inner_zones") or module.find_children("Prop_custom_bench*","",true,false).size()<4:
					blocked.append("missing waiting area")
			equipment += int(module.get_meta("floor_fixtures",0))
			for route: Rect2 in module.get_meta("inner_corridors",[]):
				corridors += 1
				var mid := route.get_center()
				var clear := Rect2(route.position.x,mid.y-1.2,route.size.x,2.4)
				var has_unit := false
				for item in module.get_node("FunctionalInterior").get_children():
					if not item.is_in_group("passage_furniture") or not route.has_point(Vector2(item.position.x,item.position.z)):
						continue
					has_unit = true
					for collider in item.find_children("*","CollisionShape3D",true,false):
						var box := collider.shape as BoxShape3D
						var bounds: AABB = module.global_transform.affine_inverse()*collider.global_transform*AABB(-box.size/2,box.size)
						if clear.intersects(Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z)):
							blocked.append("narrow passage "+str(module.get_center_cell()))
				furnished += int(has_unit)
				if not reaches(nav_map,module.global_position,module.to_global(Vector3(mid.x,0.1,mid.y)),0.9):
					blocked.append("corridor "+str(module.get_center_cell()))
			for site: Dictionary in module.get_meta("patrol_sites",[]):
				if not reaches(nav_map,module.global_position,module.to_global(site.position),0.95):
					blocked.append("enemy "+str(module.get_center_cell())+" "+str(site.position))
			for gate: RoomSocket in module.get_sockets():
				var peer := gate.connected_to
				if not gate.is_connected or peer == null or gate.get_instance_id() > peer.get_instance_id():
					continue
				var span := peer.global_position - gate.global_position
				var length := span.length()
				var kind := "direct" if length < 2.0 else ("vestibule" if length < 6.0 else ("long" if length > 13.0 else "corridor"))
				joins[kind] += 1
				var aligned := absf(span.dot(gate.global_basis.x)) <= 0.05 and absf(span.y) <= 0.05
				var opposed := gate.get_outward_direction().dot(peer.get_outward_direction()) < -0.99
				var forward := gate.global_position - gate.get_outward_direction() * 0.4
				var back := peer.global_position - peer.get_outward_direction() * 0.4
				forward.y = module.global_position.y
				back.y = module.global_position.y
				var mid := (forward + back) * 0.5
				var traversable := reaches(nav_map, forward, back, 1.1) and reaches(nav_map, back, forward, 1.1)
				if length >= 2.0:
					traversable = traversable and reaches(nav_map, forward, mid, 1.1) and reaches(nav_map, mid, back, 1.1) and reaches(nav_map, back, mid, 1.1) and reaches(nav_map, mid, forward, 1.1)
				var valid_span := (length < 2.0 and (not gate.has_meta("offset") or length <= 0.05)) or (length >= 2.0 and gate.has_meta("passage") and span.normalized().dot(gate.get_outward_direction()) > 0.99)
				if peer.connected_to != gate or not aligned or not opposed or not traversable or not valid_span:
					blocked.append("connection %s %s %.2f" % [module.get_center_cell(), kind, length])
			for zone: Dictionary in module.get_meta("inner_zones",[]):
				check_zone(module,zone,blocked)
				suites += 1
				stepped += int(zone.step.x>0)
				annexes += int(zone.cut<20 or zone.side_cut<20)
			for local: Vector3 in module.get_meta("inner_targets",[]):
				if not reaches(nav_map,module.global_position,module.to_global(local),1.05):
					blocked.append("inner %s %s" % [module.get_center_cell(),local])
			if module.has_meta("gallery_axis"):
				galleries += 1
				var axis: Vector3 = module.get_meta("gallery_axis")
				var across := Vector3.UP.cross(axis)
				for offset in [axis * 17, -axis * 17, across * 12, -across * 12]:
					var point := module.to_global(offset)
					if not reaches(nav_map,module.global_position,point,1.2) or not reaches(nav_map,point,module.global_position,1.2):
						blocked.append("gallery " + str(module.get_center_cell()))
			for socket: RoomSocket in module.get_sockets():
				if not socket.connected_to:
					continue
				var other: Node = socket.connected_to.get_parent()
				while other and not other is ModularRoom:
					other = other.get_parent()
				if other and not PROFILE.compatible(module.get_meta("room_style",""),other.get_meta("room_style","")):
					blocked.append("incompatible neighbors")
			if biome == "BETONVOROT_BIOME" and module.get_meta("room_style","") == "mold":
				blocked.append("mold in concrete")
			if not module.has_meta("flat_count"):
				continue
			var count := int(module.get_meta("flat_count"))
			if count < 4 or count > 6:
				blocked.append("flat count")
			flats += count
			for p: Vector3 in module.get_meta("walk_targets"):
				var goal := module.to_global(p)
				if not reaches(nav_map, module.global_position,goal,1.16) or not reaches(nav_map,goal,module.global_position,1.5):
					blocked.append("%s %s" % [module.get_meta("route_label"), p.snapped(Vector3.ONE*0.1)])
		check(blocked.is_empty(), "%s %d flats, two-way access: %d failures %s" % [biome,flats,blocked.size(),blocked.slice(0,6)])
		for room: ModularRoom in sector._get_non_entry_rooms():
			var goal := sector._get_room_spawn_point(room)
			if not reaches(nav_map, sector.get_entry_position(), goal):
				unreachable.append(str(room.get_center_cell()))
			for marker: Marker3D in room.loot_spawn_points:
				if not reaches_interaction(nav_map, sector.get_entry_position(), marker.global_position):
					unreachable.append("loot %s %s %s" % [room.get_center_cell(), room.get_meta("room_style", ""), room.to_local(marker.global_position)])
			for panel in room.find_children("*", "TechPanel", true, false):
				if not reaches(nav_map, sector.get_entry_position(), panel.global_position):
					unreachable.append("panel " + str(room.get_center_cell()))
		for stall in get_tree().get_nodes_in_group("hall_stalls"):
			if not sector.is_ancestor_of(stall):
				continue
			for point in [Vector3(2.8,0,4.7),Vector3(3.6,0,-2.6)]:
				var access: Vector3 = stall.to_global(point)
				if not reaches(nav_map,sector.get_entry_position(),access,1.1):
					unreachable.append("stall " + str(stall.get_meta("site")))
		if not reaches(nav_map, sector.get_entry_position(), sector.get_exit_position()) or not reaches(nav_map, sector.get_exit_position(), sector.get_entry_position()):
			unreachable.append("exit/return")
		if i == 0 or i == 11:
			for code in sector.service.posts:
				var post: Node3D = sector.service.posts[code]
				if not reaches(nav_map, sector.get_entry_position(), post.global_position, 3.0):
					unreachable.append("service " + code)
		check(unreachable.is_empty(), "Physical navigation to rooms, loot, posts and lift: " + str(unreachable))
		sector.queue_free()
		await wait_frames(10)
	check(joins.direct > 0 and joins.vestibule > 0 and joins.corridor > 0 and joins.long > 0, "All connection types: %s" % joins)
	check(wings>0 and groups>0,"Side wings %d and patrol groups %d"%[wings,groups])
	check(suites>stepped and stepped>0 and annexes>0 and waiting_halls>0 and waiting_halls*10<suites,"Interior rooms %d, L-shaped %d, back rooms %d, waiting halls %d" % [suites,stepped,annexes,waiting_halls])
	check(furnished>0,"Furnished corridors with 2.4m clearance %d/%d" % [furnished,corridors])
	check(links>0 and corridors>0 and equipment>suites and patrols>0,"Offset joins %d, corridors %d, equipment %d, indoor patrols %d" % [links,corridors,equipment,patrols])
	check(galleries > 0, "Through galleries tested: %d" % galleries)
	check(visited.size() >= 11, "Distinct deterministic layouts across all profiles")
	check(first_shape != "[]" and same_shape != "[]" and first_shape != same_shape, "Same profile different seed changes inside walls")
	print("LEVEL DESIGN TEST: ", failures, " failures")
	get_tree().quit(1 if failures > 0 else 0)
