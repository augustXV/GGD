extends Node

const PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
const FAUNA := preload("res://scripts/expedition/floor_fauna.gd")
const DIST := preload("res://scripts/expedition/patrol_distribution.gd")
const CFG := preload("res://data/default_expedition_config.tres")
const CASES := [["RESIDENTIAL",54317],["BETONVOROT_BIOME",701],["GREENHOUSE",78533],
	["SANTEKH_BIOME",10612],["QUIET_DEN",54001],["FROST_CONDENSER_BIOME",54006]]
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ",label)

# Pure replay of the old one-room/one-patrol selection from HEAD, on the same generated rooms.
func legacy(sector: ExpeditionSector, seed_value: int, before: int) -> Dictionary:
	var sites: Array[ModularRoom] = []
	for room in sector._get_non_entry_rooms():
		if room.has_meta("community_id") or room.has_meta("assigned_faction_anchor") or room==sector._landmark:
			continue
		if room.get_meta("incident","")=="Привал смены" or room.get_meta("route_role","")=="arrival":
			continue
		sites.append(room)
	var order := RandomNumberGenerator.new()
	order.seed = hash([seed_value,"patrol"])
	for i in range(sites.size()-1,0,-1):
		var j := order.randi_range(0,i)
		var swap := sites[i]
		sites[i] = sites[j]
		sites[j] = swap
	var limit := 14 if sector.sector_kind=="deep" else (9 if PROFILE.is_quiet(sector.biome_id) else 12)
	limit = int(PROFILE.DATA.patrol_limits.get(sector.biome_id,limit))
	var count := mini(sites.size(),mini(limit,CFG.max_enemies)-before)
	var kinds: Array = PROFILE.DATA.patrol_special.get(sector.biome_id,[])
	if PROFILE.DATA.patrol_special_chance.has(sector.biome_id) and order.randf()>=float(PROFILE.DATA.patrol_special_chance[sector.biome_id]):
		kinds = []
	var special := 0
	for kind: String in kinds:
		if count-special<=4:
			break
		var selected: ModularRoom
		for room in sites:
			if room.get_meta("room_style","") in PROFILE.DATA.patrol_special_styles[kind]:
				selected = room
				if kind=="fused" or room.has_meta("patrol_sites"):
					break
		if selected==null:
			continue
		if kind=="fused":
			var socket_ok := false
			for socket: RoomSocket in selected.get_sockets():
				socket_ok = socket_ok or (socket.is_connected and socket.socket_type==RoomSocket.SocketType.MAIN_DOOR)
			if not socket_ok:
				continue
		sites.erase(selected)
		special += 1
	var fauna := 0
	for kind: String in FAUNA.rolls(sector.biome_id,seed_value,sector.floor_memory.get("has_archive",false)):
		var cost := 1 if kind in ["lift","lost"] else 0
		if cost and count-special-fauna<=4 and not sector.floor_memory.has(kind+"_dead"):
			continue
		for room in sites:
			if room.get_meta("room_style","") not in FAUNA.STYLES[kind]:
				continue
			if room.get_meta("patrol_sites",[]).is_empty() and room.get_meta("room_style","")!="gallery":
				continue
			sites.erase(room)
			fauna += cost
			break
	var ordinary := maxi(0,mini(sites.size(),count-special-fauna))
	var indoor := 0
	for room in sites:
		if room.has_meta("patrol_sites"):
			indoor += 1
	return {"patrols":ordinary,"indoor":mini(ordinary,indoor),"special":special,"limit":limit}

func route(nav: RID, from: Vector3, to: Vector3) -> bool:
	var q := NavigationPathQueryParameters3D.new()
	q.map = nav
	q.start_position = from
	q.target_position = to
	q.path_search_max_polygons = ExpeditionSector.ROUTE_SEARCH_LIMIT
	var result := NavigationPathQueryResult3D.new()
	NavigationServer3D.query_path(q,result)
	var ok := result.path.size()>=2 and result.path[0].distance_to(from)<1.25 and result.path[-1].distance_to(to)<1.25
	if not ok and failures<8: print("NAV DETAIL ",from," -> ",to," path=",result.path.size()," ends=",result.path.slice(0,1)," / ",result.path.slice(-1))
	return ok

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	var total_old := 0
	var total_new := 0
	var groups := 0
	var helped := 0
	for c: Array in CASES:
		var sector := ExpeditionSector.new()
		sector.building_config = load(ExpeditionManager.BUILDING_CONFIG_PATH)
		sector.systems_enabled = false
		sector.position = Vector3(1500,0,1500)
		add_child(sector)
		var t := Time.get_ticks_usec()
		sector.build("shallow",CFG,c[0],c[1])
		var build_ms := (Time.get_ticks_usec()-t)/1000.0
		var stats: Dictionary = sector.generation_stats
		var fauna_cost := 0
		for kind in stats.get("floor_fauna",[]):
			if kind in ["lift","lost"]:
				fauna_cost += 1
		var before := maxi(0,sector._count_own_enemies()-int(stats.get("patrols",0))-int(stats.get("lore_monsters",0))-fauna_cost)
		var old := legacy(sector,c[1],before)
		var records := []
		var occupied: Array[Vector3] = []
		var clusters := {}
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if not sector.is_ancestor_of(enemy) or not enemy is PossessedEnemy or enemy.neighbors.is_empty():
				continue
			var pos: Vector3 = enemy.global_position
			var room := sector._room_at(pos)
			check(room!=null,str(c)+" outside room")
			if room:
				check(room!=sector._entry_room and room!=sector._landmark and not room.has_meta("community_id") and not room.has_meta("assigned_faction_anchor"),str(c)+" forbidden room")
				check(room.get_meta("route_role","")!="arrival" and room.get_meta("incident","")!="Привал смены",str(c)+" peaceful entry")
			for other: Vector3 in occupied:
				check(Vector2(pos.x,pos.z).distance_to(Vector2(other.x,other.z))>=0.62,str(c)+" overlapping spawns")
			occupied.append(pos)
			var group: Array = enemy.neighbors
			check(group.has(enemy),str(c)+" missing self")
			var ids: Array = []
			for member in group:
				check(is_instance_valid(member) and member.neighbors.has(enemy),str(c)+" asymmetric group")
				ids.append(member.get_instance_id())
			ids.sort()
			clusters[str(ids)] = true
			records.append({"pos":pos,"path":enemy.patrol.duplicate(),"enemy":enemy})
		check(records.size()==int(stats.get("patrols",0)),str(c)+" count")
		check(sector._count_own_enemies()<=CFG.max_enemies,str(c)+" budget")
		var deadline := Time.get_ticks_msec()+30000
		var nav := sector.nav_region.get_navigation_map()
		while not sector.generator.build_metrics.has("nav_bake_usec") or sector.nav_region.is_baking() or NavigationServer3D.map_get_iteration_id(nav)==0 or NavigationServer3D.map_get_closest_point(nav,sector.get_entry_position()).distance_to(sector.get_entry_position())>5:
			if Time.get_ticks_msec()>deadline:
				check(false,str(c)+" nav timeout")
				break
			await get_tree().physics_frame
		for record: Dictionary in records:
			var last: Vector3 = record.pos
			for waypoint: Vector3 in record.path:
				check(route(nav,last,waypoint),str(c)+" unreachable patrol")
				last = waypoint
		# Noise assistance uses the same public signal path as a neighbor call.
		for record: Dictionary in records:
			var enemy: PossessedEnemy = record.enemy
			for neighbor: PossessedEnemy in enemy.neighbors:
				if neighbor==enemy or not is_instance_valid(neighbor):
					continue
				var ray := PhysicsRayQueryParameters3D.create(neighbor.global_position+Vector3.UP,enemy.global_position+Vector3.UP,1,[neighbor.get_rid()])
				if neighbor.global_position.distance_to(enemy.global_position)<18 and neighbor.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
					neighbor._on_noise_made(enemy.global_position,19.0)
					check(neighbor._alert_timer>0,str(c)+" neighbor did not hear")
					helped += 1
					break
		var existing := {}
		var positions: Array[Vector3] = []
		for enemy: Node3D in get_tree().get_nodes_in_group("enemies"):
			if sector.is_ancestor_of(enemy):
				existing[enemy.get_instance_id()] = true
				positions.append(enemy.global_position)
		var before_wave := sector._count_own_enemies()
		var wave := sector.spawn_threat_wave(3,sector.get_entry_position())
		check(wave>=0 and wave<=3,"wave count")
		for enemy: Node3D in get_tree().get_nodes_in_group("enemies"):
			if not sector.is_ancestor_of(enemy) or existing.has(enemy.get_instance_id()):
				continue
			var at := enemy.global_position
			var room := sector._room_at(at)
			check(sector._patrol_room_allowed(room),"wave in protected room")
			check(at.distance_to(sector.get_entry_position())>=15,"wave near entry")
			for other: Vector3 in positions:
				check(at.distance_to(other)>=1.8,"wave overlap")
			positions.append(at)
			check(NavigationServer3D.map_get_closest_point(nav,at).distance_to(at)<1.25,"wave off nav")
		check(sector._count_own_enemies()==before_wave+wave,"wave budget")
		total_old += int(old.patrols)
		total_new += records.size()
		groups += clusters.size()
		print("PATROL biome=",c[0]," seed=",c[1]," old=",old," new=",records.size(),
			" groups=",clusters.size()," districts=",stats.get("patrol_districts",0),
			" indoor=",stats.get("indoor_patrols",0)," special=",stats.get("lore_monsters",0),
			" build_ms=",build_ms)
		sector.queue_free()
		for frame in 4:
			await get_tree().physics_frame
	check(groups>0 and helped>0,"no group assistance observed")
	print("PATROL SUMMARY old=",total_old," new=",total_new," groups=",groups," assistance=",helped," failures=",failures)
	get_tree().quit(1 if failures else 0)
