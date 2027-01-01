class_name ExpeditionSector
extends BuildingFloor

# Long detours on furnished floors exceed the default 4096 polygons.
const ROUTE_SEARCH_LIMIT := 16384

const SURFACE := preload("res://scripts/building/base_surface.gd")
const FLOOR_PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
const ROOM_LAYOUT := preload("res://scripts/expedition/expedition_room_layout.gd")
const FIELD_ENCOUNTER := preload("res://scripts/expedition/field_encounter.gd")
const ANOMALY := preload("res://scripts/expedition/anomaly_zone.gd")
const TECH_PANEL := preload("res://scripts/expedition/tech_panel.gd")

const LOOT_SCRIPT_PATH := "res://scripts/interactables/loot_container.gd"
const EXIT_SCRIPT_PATH := "res://scripts/expedition/expedition_exit.gd"
const PATROLS := preload("res://scripts/expedition/patrol_distribution.gd")
const ENEMY_SCENE_PATH := "res://scenes/enemy_possessed.tscn"
const PHYSICAL_ENEMY_SCENE_PATH := "res://scenes/enemy_physics.tscn"
const RESIDENT_SCENE_PATH := "res://scenes/resident.tscn"

const BACKGROUND_TICK: float = 1.0

var sector_kind: String = "shallow"
var biome_id: String = "DEFAULT"
var expedition_config: ExpeditionConfig
var generator: ExpeditionGenerator = null
var nav_region: NavigationRegion3D = null
var generation_stats: Dictionary = {}
var fill_usec: int = 0
var fill_stage_usec: Dictionary = {}
var decor_batch_stats: Dictionary = {}
var floor_memory: Dictionary = {}
var lighting: Node3D
var _floor_rng := RandomNumberGenerator.new()
var _room_rng := RandomNumberGenerator.new()
var _landmark: ModularRoom
var _changed_room: ModularRoom
var current_room_title: String = "Лифт"

# Совместимость со старым кодом/тестами
var placements: Array[Dictionary] = []
var clusters: Array[Node3D] = []
var entry_cluster: Node3D = null

var passages: Array[Rect2] = []
var passage_titles: Array[String] = []
var room_bounds := {}
var wing_bounds := {}
var wing_titles := {}
var sight_rooms := {}

func _sight_bounds(at: Vector3) -> Rect2:
	var p := Vector2(at.x,at.z)
	var module := _room_at(at)
	if not module:
		for bridge in passages:
			if bridge.grow(0.2).has_point(p): return bridge
		for title in ["BetonBath","Archive"]:
			var hall := nav_region.get_node_or_null(title) as Node3D
			if hall:
				var rect := Rect2(Vector2(hall.global_position.x,hall.global_position.z)-Vector2(42,42),Vector2(84,84))
				if rect.has_point(p): return rect
		return Rect2()
	var area: Rect2 = room_bounds[module]
	if not area.has_point(p):
		for wing: Rect2 in wing_bounds:
			if wing.has_point(p): return wing
		return Rect2()
	# In a corridor, stop at the nearest side room in each direction.
	var low := area.position
	var high := area.end
	for rect: Rect2 in sight_rooms.get(module,[]):
		if rect.has_point(p): return rect
		if p.x>=rect.position.x and p.x<rect.end.x:
			if rect.end.y<=p.y: low.y = maxf(low.y,rect.end.y)
			if rect.position.y>p.y: high.y = minf(high.y,rect.position.y)
		if p.y>=rect.position.y and p.y<rect.end.y:
			if rect.end.x<=p.x: low.x = maxf(low.x,rect.end.x)
			if rect.position.x>p.x: high.x = minf(high.x,rect.position.x)
	# At a four-way crossing the full span would lower distant outer walls.
	if module.has_meta("flat_count"):
		var mid := area.get_center()
		if absf(p.x-mid.x)<=2.8:
			low.x = mid.x-2.8
			high.x = mid.x+2.8
		if absf(p.y-mid.y)<=2.8:
			low.y = mid.y-2.8
			high.y = mid.y+2.8
	return Rect2(low,high-low)


func _room_at(at: Vector3) -> ModularRoom:
	var point := Vector2(at.x,at.z)
	for room in room_bounds:
		if room_bounds[room].has_point(point): return room
	for wing:Rect2 in wing_bounds:
		if wing.has_point(point): return wing_bounds[wing]
	return null

var _entry_room: ModularRoom = null
const COMMUNITY_BLOCK := preload("res://scripts/expedition/community_block.gd")
const SERVICE := preload("res://scripts/expedition/service_station.gd")
var service: SERVICE
var _tick_acc: float = 0.0

func build(kind: String, cfg: ExpeditionConfig, target_biome: String = "DEFAULT", floor_seed: int = 0) -> void:
	# The new sector is built synchronously. Do not send transient visibility/CSG
	# updates to the renderer while lighting and wall cleanup are still replacing
	# geometry. Restore the root before returning or starting any visible test.
	# Never alter an existing sector or a caller's intentionally hidden root.
	var stage_visibility := visible and get_child_count() == 0 and not "--visible-sector-build" in OS.get_cmdline_user_args()
	if stage_visibility:
		hide()
	sector_kind = kind
	expedition_config = cfg
	biome_id = target_biome
	if floor_seed == 0:
		_floor_rng.randomize()
	else:
		_floor_rng.seed = floor_seed
	floor_display_name = "Этаж " + str(floor_memory.get("floor_number",floor_seed))

	nav_region = NavigationRegion3D.new()
	nav_region.name = "NavigationRegion3D"
	var nav_mesh := NavigationMesh.new()
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	if biome_id=="GREENHOUSE":
		# Interaction volumes under lamps and around supplies are walkable.
		nav_mesh.geometry_collision_mask &= ~PhysicsManager.TRIGGER_LAYER
	nav_mesh.cell_size = 0.375
	nav_mesh.cell_height = 0.25
	# Simplify furniture contours to keep long lift-to-wing routes within the search budget.
	nav_mesh.edge_max_error = 1.5
	nav_mesh.agent_max_climb = 0.5
	nav_mesh.agent_height = 2.0
	nav_mesh.agent_radius = 0.375
	nav_region.navigation_mesh = nav_mesh
	add_child(nav_region)

	generator = ExpeditionGenerator.new()
	generator.name = "ExpeditionGenerator"
	generator.nav_region = nav_region
	generator.doorway_spawn_requested.connect(_on_doorway_spawn_requested)
	_configure_generator_pools()
	nav_region.add_child(generator)

	var t_generation := Time.get_ticks_usec()
	# Pin the physical size on first visit, independently of the tariff.
	if floor_memory.has("layout_cells"):
		generator.base_target_cells = int(floor_memory.layout_cells)
		generator.size_variance = 0.0
	generation_stats = generator.generate_floor(biome_id, floor_seed)
	if generation_stats.has("target_cells"):
		floor_memory["layout_cells"] = generation_stats.target_cells
	fill_stage_usec["generation"] = Time.get_ticks_usec()-t_generation
	var fill_start := Time.get_ticks_usec()
	generation_stats["biome"] = biome_id
	_mark_community_rooms()
	var t_rooms := Time.get_ticks_usec()
	_configure_rooms(floor_seed)
	fill_stage_usec["rooms"] = Time.get_ticks_usec()-t_rooms
	var t_shift := Time.get_ticks_usec()
	generation_stats["shifted_links"] = ROOM_LAYOUT.INNER.shift_links(_get_non_entry_rooms(),floor_seed,self)
	fill_stage_usec["shift"] = Time.get_ticks_usec()-t_shift
	var modules := _get_all_modular_rooms()
	passages = preload("res://scripts/expedition/block_passages.gd").build(self,modules,floor_seed)
	generation_stats["passages"] = passages.size()
	for module in modules:
		var a := module.to_global(Vector3(-21,0,-21))
		var b := module.to_global(Vector3(module.grid_size.x*42-21,0,module.grid_size.y*42-21))
		room_bounds[module] = Rect2(Vector2(a.x,a.z),Vector2(b.x-a.x,b.z-a.z)).abs()
		var zones: Array[Rect2] = []
		var extra: Array = []
		if module.category==ModularRoom.RoomCategory.ENTRY_LIFT:
			var refuge := SERVICE.REFUGE
			extra.append([module,Rect2(refuge.x-4,refuge.z-4,8,8)])
		if module.has_meta("community_id"):
			extra.append([module,Rect2(-19,-19,14,14)])
		if module.has_meta("gallery_axis"):
			var along_x: bool = module.get_meta("gallery_axis")==Vector3.RIGHT
			for side in [-20.8,3.2]:
				extra.append([module,Rect2(-21,side,42,17.6) if along_x else Rect2(side,-21,17.6,42)])
		for zone in module.get_meta("sight_rooms",[])+extra:
			var space: Node3D = zone[0]
			var rect: Rect2 = zone[1]
			var start := space.to_global(Vector3(rect.position.x,0,rect.position.y))
			var end := space.to_global(Vector3(rect.end.x,0,rect.end.y))
			zones.append(Rect2(Vector2(start.x,start.z),Vector2(end.x-start.x,end.z-start.z)).abs())
		if module.has_meta("flat_count"):
			for bay in module.get_node("FunctionalInterior").get_children():
				if not str(bay.name).begins_with("Landing"): continue
				var start: Vector3 = bay.to_global(Vector3(0,0,4.1))
				var end: Vector3 = bay.to_global(Vector3(18.2,0,7.8))
				zones.append(Rect2(Vector2(start.x,start.z),Vector2(end.x-start.x,end.z-start.z)).abs())
		sight_rooms[module] = zones
	var t_coplanar := Time.get_ticks_usec()
	generation_stats["coplanar_faces_removed"] = preload("res://scripts/building/coplanar_face_cleanup.gd").expedition(_get_all_modular_rooms())
	fill_stage_usec["coplanar"] = Time.get_ticks_usec()-t_coplanar
	_setup_entry_and_rooms()
	service = SERVICE.new()
	_entry_room.add_child(service)
	service.install(self, _entry_room, floor_memory.get("has_service", false))
	_install_community_blocks()
	if floor_memory.get("has_archive",false) and biome_id!="BETONVOROT_BIOME":
		preload("res://scripts/expedition/poveryev.gd").new().install(self,_entry_room)
	if GameManager.get("district") != null:
		GameManager.get("district").install_posts(self)
	_populate_factions_and_recruits()
	if biome_id=="BETONVOROT_BIOME":
		_instantiate_recruit_npc(load(RESIDENT_SCENE_PATH),"res://data/residents/demid.tres",_entry_room.to_global(Vector3(-9,0.1,-8)))
		preload("res://scripts/expedition/beton_bath.gd").new().install(self,_entry_room)
	if not ExpeditionManager.get_floor_communities(str(floor_memory.get("floor_number", ""))).is_empty():
		_ensure_initial_enemy()
	if sector_kind == "deep":
		generation_stats["marked_extra_enemies"] = spawn_threat_wave(mini(2, maxi(0, expedition_config.max_enemies - _count_own_enemies())))
	preload("res://scripts/expedition/block_wings.gd").build(self,_get_non_entry_rooms(),floor_seed)
	var t_fade := Time.get_ticks_usec()
	_enable_wall_fade()
	fill_stage_usec["fade"] = Time.get_ticks_usec()-t_fade
	_place_patrols(floor_seed)
	lighting = preload("res://scripts/expedition/raid_lighting.gd").new()
	add_child(lighting)
	var t_lighting := Time.get_ticks_usec()
	lighting.install(self,floor_seed)
	fill_stage_usec["lighting"] = Time.get_ticks_usec()-t_lighting
	preload("res://scripts/expedition/residential_art_pilot.gd").apply(_get_all_modular_rooms())
	# Approved infection art is visual-only and outside the static-collider nav
	# source. Build before reveal so the expedition never visibly fills in later.
	if biome_id == "GREENHOUSE":
		var t_infection := Time.get_ticks_usec()
		var infection_art := preload("res://scripts/expedition/greenhouse_infection_pilot.gd")
		if infection_art.default_enabled():
			infection_art.apply(self,true)
		fill_stage_usec["infection_art"] = Time.get_ticks_usec()-t_infection
		var air_art = load("res://scripts/expedition/greenhouse_ambience_pilot.gd")
		air_art.set_for_sector(self,air_art.default_enabled())
	var reveal_start := Time.get_ticks_usec()
	if stage_visibility:
		show()
	fill_stage_usec["reveal"] = Time.get_ticks_usec()-reveal_start
	# The optional batching experiment inspects is_visible_in_tree().
	if "--room-batching" in OS.get_cmdline_user_args() and not "--no-room-batching" in OS.get_cmdline_user_args():
		decor_batch_stats = preload("res://scripts/expedition/static_decor_batch.gd").apply(_get_all_modular_rooms())
	fill_usec = Time.get_ticks_usec() - fill_start

func _patrol_room_allowed(room: ModularRoom) -> bool:
	return (room!=null and room!=_entry_room and room!=_landmark
		and not room.has_meta("community_id") and not room.has_meta("assigned_faction_anchor")
		and room.get_meta("incident","")!="Привал смены" and room.get_meta("route_role","")!="arrival")

func _place_patrols(floor_seed: int) -> void:
	var sites: Array[ModularRoom] = []
	for room in _get_non_entry_rooms():
		if _patrol_room_allowed(room):
			sites.append(room)
	var order := RandomNumberGenerator.new()
	order.seed = hash([floor_seed,"patrol"])
	for i in range(sites.size()-1,0,-1):
		var j := order.randi_range(0,i)
		var swap := sites[i]
		sites[i] = sites[j]
		sites[j] = swap
	var limit := 14 if sector_kind == "deep" else (9 if FLOOR_PROFILE.is_quiet(biome_id) else 12)
	limit = int(FLOOR_PROFILE.DATA.patrol_limits.get(biome_id,limit))
	limit=ceili(limit*1.65)
	var reserved:=0
	var post=GameManager.service_post
	if GameManager.liquidator and is_instance_valid(post) and post.orders.grade==0:
		var job:Dictionary=post.orders.active
		if not job.is_empty() and job.number==str(floor_memory.get("floor_number","")):
			reserved=(2 if job.kind=="clear" else 0)+int(job.get("route_plan",{}).get("count",0))
			limit+=reserved
	var count := maxi(0,mini(limit,expedition_config.max_enemies) - _count_own_enemies() - reserved)
	var special_types: Array = FLOOR_PROFILE.DATA.patrol_special.get(biome_id, [])
	if FLOOR_PROFILE.DATA.patrol_special_chance.has(biome_id) and order.randf() >= float(FLOOR_PROFILE.DATA.patrol_special_chance[biome_id]):
		special_types = []
	var installed := 0
	# Replace a small number of ordinary patrols, preserve the existing enemy budget.
	for kind in special_types:
		if count-installed <= 4: break
		var wanted: Array = FLOOR_PROFILE.DATA.patrol_special_styles[kind]
		var room: ModularRoom
		for candidate in sites:
			if candidate.get_meta("room_style","") in wanted:
				room = candidate
				if kind=="fused" or candidate.has_meta("patrol_sites"):
					break
		if room == null: continue
		if _spawn_special_monster(room,kind):
			sites.erase(room)
			installed += 1
	generation_stats["lore_monsters"] = installed
	var used := preload("res://scripts/expedition/floor_fauna.gd").populate(self,sites,floor_seed,count-installed)
	count=maxi(0,count-installed-used)
	var groups:=0
	var inside:=0
	var placed:=0
	# Use several rooms of the same block. Never assign the same destination to the whole group.
	var districts := {}
	for group in PATROLS.distribute(sites,count):
		var room: ModularRoom = group.room
		districts[room.get_meta("district",0)] = true
		var points:Array=room.get_meta("patrol_sites",[]).duplicate()
		var furnished:=points.size()>=2
		if not furnished:
			# Main aisles are kept clear by the layout. Leave the intersection itself free.
			for offset:Vector3 in [Vector3(0,0.1,9),Vector3(0,0.1,-9),Vector3(11,0.1,0)]:
				points.append({"position":offset})
		var size: int = group["size"]
		var first:=order.randi_range(0,points.size()-1)
		var cluster:Array[PossessedEnemy]=[]
		for j in size:
			var index: int=(first+j)%points.size()
			var spawn:=room.to_global(points[index].position)
			var next:=room.to_global(points[(index+1)%points.size()].position)
			var home:=room.to_global(points[(index+points.size()-1)%points.size()].position) if furnished else room.to_global(Vector3(0,0.1,0))
			var enemy:=(load(ENEMY_SCENE_PATH) as PackedScene).instantiate() as PossessedEnemy
			enemy.patrol.assign([next,spawn] if points.size()==2 else ([next,home,spawn] if j%2==0 else [home,next,spawn]))
			_add_field_enemy(enemy)
			enemy.global_position=spawn
			var mode := PATROLS.posture(points[index],j,order)
			enemy.start_behavior(mode)
			cluster.append(enemy)
			placed+=1
			if furnished: inside+=1
		if cluster.size()>1: groups+=1
		for enemy in cluster: enemy.neighbors=cluster
	generation_stats["patrol_districts"]=districts.size()
	generation_stats["patrol_groups"]=groups
	generation_stats["indoor_patrols"]=inside
	generation_stats["patrols"]=placed

func _spawn_special_monster(room: ModularRoom, kind: String) -> bool:
	var enemy: CharacterBody3D
	var point := _get_room_spawn_point(room)
	var facing := 0.0
	match kind:
		"lamp": enemy = LampovikEnemy.new()
		"slime": enemy = SlimeneekEnemy.new()
		"mushroom": enemy = MushroomMatriarchEnemy.new()
		"fused":
			# A wall-side ambush faces into the room, just beside a connected doorway.
			var socket: RoomSocket
			for candidate in room.get_sockets():
				if candidate.is_connected and candidate.socket_type == RoomSocket.SocketType.MAIN_DOOR:
					socket = candidate
					break
			if socket == null: return false
			var inward := -socket.get_outward_direction()
			point = socket.global_position+socket.global_basis.x*3.2+inward*0.72
			point.y = room.global_position.y
			facing = atan2(-inward.x,-inward.z)
			enemy = SrosshiesyaEnemy.new()
		_: return false
	if kind!="fused" and room.has_meta("patrol_sites"):
		var preferred: Array = {"lamp":["repair","valves","dispatch"],"slime":["freeze","filter"],"mushroom":["seed","filter"]}[kind]
		var places: Array = room.get_meta("patrol_sites")
		var local: Vector3 = places[0].position
		for place in places:
			if place.activity in preferred:
				local = place.position
				break
		point = room.to_global(local)
		ROOM_LAYOUT.habitat(room,local,kind)
	_add_field_enemy(enemy)
	enemy.global_position = point
	enemy.rotation.y = facing
	return true

func _enable_wall_fade() -> void:
	for room: ModularRoom in _get_all_modular_rooms():
		for container_name in ["Walls", "Sockets"]:
			var container := room.get_node_or_null(container_name)
			if container == null:
				continue
			for wall: CSGBox3D in container.find_children("*", "CSGBox3D", true, false):
				if wall.is_queued_for_deletion():
					continue
				var bottom := maxf(0.0, room.to_local(wall.global_position).y - wall.size.y * 0.5)
				if wall.material is ShaderMaterial and wall.material.shader==SURFACE.WALL_SHADER:
					continue
				var cut: bool = not str(wall.name).to_lower().contains("lintel") and SURFACE.can_cut(wall.size, bottom)
				var material := SURFACE.wall_material_from(wall.material as StandardMaterial3D, wall.size.y, bottom, false, cut, wall.size.x<wall.size.z)
				wall.material = material
				wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if cut:
					SURFACE.cutaway_csg(wall, material)
				else:
					SURFACE.attach_wall_shadow(wall, wall.size)

func _configure_generator_pools() -> void:
	if ResourceLoader.exists(expedition_config.entry_room_path):
		generator.entry_room_scene = load(expedition_config.entry_room_path) as PackedScene
	for path: String in expedition_config.standard_room_paths:
		if ResourceLoader.exists(path):
			var packed: PackedScene = load(path) as PackedScene
			if packed != null:
				generator.standard_room_scenes.append(packed)
	for path: String in expedition_config.unique_room_paths:
		if ResourceLoader.exists(path):
			var packed: PackedScene = load(path) as PackedScene
			if packed != null:
				generator.unique_faction_room_scenes.append(packed)

	generator.base_target_cells = expedition_config.base_target_cells
	generator.size_variance = expedition_config.size_variance


func get_entry_position() -> Vector3:
	if _entry_room != null:
		var spawn: Marker3D = _entry_room.find_child("PlayerSpawnPoint", true, false) as Marker3D
		if spawn != null:
			return spawn.global_position
		return _entry_room.global_position + Vector3(0.0, 0.4, 0.0)
	return global_position + Vector3(0.0, 0.4, 0.0)

func get_exit_position() -> Vector3:
	if is_instance_valid(_entry_room):
		var exit_node := _entry_room.get_node_or_null("ElevatorExit") as Node3D
		if is_instance_valid(exit_node):
			return exit_node.global_position + _entry_room.global_basis.x * 3.0
	return get_entry_position()

func light_cluster(_cluster: Node3D) -> void:
	pass

func light_room_and_neighbors(room: ModularRoom) -> void:
	if room == null:
		return
	if lighting and lighting.sectors.has(room):
		lighting.sectors[room].set_power(true)
		return
	room.set_lit(true)
	for sock: RoomSocket in room.get_sockets():
		if sock.is_connected and sock.connected_to != null:
			var neighbor: Node = sock.connected_to.get_parent()
			while neighbor != null and not (neighbor is ModularRoom):
				neighbor = neighbor.get_parent()
			if neighbor is ModularRoom:
				(neighbor as ModularRoom).set_lit(true)

func is_position_in_lit_room(world_pos: Vector3) -> bool:
	if lighting: return lighting.lit(world_pos)
	var room := _room_at(world_pos)
	return room!=null and room.is_lit

func spawn_threat_wave(count: int, noise_pos: Vector3 = Vector3.INF) -> int:
	var cap: int = expedition_config.max_enemies + expedition_config.siren_extra_enemies + expedition_config.samosbor_extra_enemies
	var to_spawn := mini(count,maxi(0,cap-_count_own_enemies()))
	if to_spawn<=0 or not ResourceLoader.exists(ENEMY_SCENE_PATH):
		return 0
	var packed: PackedScene = load(ENEMY_SCENE_PATH)
	var candidates := _get_non_entry_rooms().filter(_patrol_room_allowed)
	if candidates.is_empty():
		return 0
	if noise_pos!=Vector3.INF:
		candidates.sort_custom(func(a: ModularRoom,b: ModularRoom): return a.global_position.distance_squared_to(noise_pos)<b.global_position.distance_squared_to(noise_pos))
	var occupied: Array[Vector3] = []
	for enemy: Node3D in get_tree().get_nodes_in_group("enemies"):
		if is_ancestor_of(enemy):
			occupied.append(enemy.global_position)
	var spawned := 0
	for i in to_spawn:
		var first := _floor_rng.randi_range(0,mini(candidates.size()-1,3) if noise_pos!=Vector3.INF else candidates.size()-1)
		var point := Vector3.INF
		for step in candidates.size():
			var room: ModularRoom = candidates[(first+step)%candidates.size()]
			var places: Array = room.get_meta("patrol_sites",[]).duplicate()
			if places.is_empty():
				places = [{"position":Vector3(0,0.1,0)},{"position":Vector3(0,0.1,9)},{"position":Vector3(0,0.1,-9)}]
			for place: Dictionary in places:
				var at := room.to_global(place.position)
				if at.distance_to(get_entry_position())<15 or (noise_pos!=Vector3.INF and at.distance_to(noise_pos)<9):
					continue
				if occupied.any(func(other: Vector3): return other.distance_to(at)<1.8):
					continue
				point = at
				break
			if point.is_finite():
				break
		if not point.is_finite():
			break
		var enemy: PossessedEnemy = packed.instantiate() as PossessedEnemy
		_add_field_enemy(enemy)
		enemy.global_position = point
		occupied.append(point)
		spawned += 1
	return spawned

func _process(delta: float) -> void:
	if GameManager.is_game_over or expedition_config == null:
		return
	var focus := get_tree().get_first_node_in_group("player") as Node3D
	if is_instance_valid(ExpeditionManager.squad_manager) and ExpeditionManager.active_sector==self:
		focus = ExpeditionManager.squad_manager.get_active_leader()
	var cam := get_viewport().get_camera_3d()
	if is_instance_valid(focus) and is_instance_valid(cam):
		SURFACE.update_wall_fade(focus.global_position, cam.global_basis.z, _sight_bounds(focus.global_position))
	_tick_acc += delta
	if _tick_acc < BACKGROUND_TICK:
		return
	_tick_acc -= BACKGROUND_TICK
	var player := focus as PlayerController
	if player == null or player.get_floor_index() != floor_index:
		return
	var room := _room_at(player.global_position)
	var title := ""
	if not room:
		var local := Vector2(player.global_position.x,player.global_position.z)
		for i in passages.size():
			if passages[i].has_point(local):
				title = passage_titles[i]
				break
		if title.is_empty(): return
	if room:
		title = str(FLOOR_PROFILE.STYLE_TITLES.get(str(room.get_meta("room_style", "")), "Лифт"))
		title=room.get_meta("block_title",title)
		var at:=Vector2(player.global_position.x,player.global_position.z)
		for bounds:Rect2 in wing_titles:
			if bounds.has_point(at):
				title=wing_titles[bounds]
				break
		title += " · "+str(room.get_meta("route_label",""))
	if title != current_room_title:
		current_room_title = title
		ExpeditionManager.cargo_changed.emit()

func resolve_samosbor() -> void:
	var mgr := ExpeditionManager.squad_manager
	if mgr == null:
		return
	for person in mgr.members.duplicate():
		if not service.protected(person):
			mgr._on_member_died(person)

func _mark_community_rooms() -> void:
	var number := str(floor_memory.get("floor_number", ""))
	if number.is_empty():
		return
	var candidates := _get_non_entry_rooms().filter(func(r: ModularRoom) -> bool:
		return r.grid_size == Vector2i.ONE and not r.has_meta("assigned_faction_anchor"))
	candidates.sort_custom(func(a: ModularRoom, b: ModularRoom) -> bool:
		return int(a.get_meta("route_depth", 0)) > int(b.get_meta("route_depth", 0)))
	for c: Dictionary in ExpeditionManager.get_floor_communities(number):
		if candidates.is_empty():
			break
		var room: ModularRoom = candidates.pop_back() if c.attitude == "friendly" else candidates.pop_front()
		room.set_meta("community_id", c.id)

func _install_community_blocks() -> void:
	for room: ModularRoom in _get_non_entry_rooms():
		if room.has_meta("community_id"):
			var c := ExpeditionManager.get_community(str(room.get_meta("community_id")))
			if not c.is_empty():
				COMMUNITY_BLOCK.install(self, room, c)

func _configure_rooms(floor_seed: int) -> void:
	var rooms := _get_non_entry_rooms()
	if rooms.is_empty():
		return
	var special := FLOOR_PROFILE.SPECIAL.has(biome_id)
	var outlets: Dictionary[RoomSocket,int] = {}
	if special:
		for room: ModularRoom in rooms:
			if room.grid_size != Vector2i.ONE:
				_landmark = room
				break
		if _landmark == null:
			_landmark = rooms.back()
		if biome_id == "GREENHOUSE":
			outlets = ROOM_LAYOUT.GREENHOUSE.trace_irrigation(_landmark)
	var change_day := int(floor_memory.get("change_day", 0))
	if change_day > 0:
		_changed_room = rooms[posmod(floor_seed + change_day, rooms.size())]
	var counts: Dictionary = {}
	# Reserve the mandatory landmark before choosing adjacent interiors.
	if _landmark:
		rooms.erase(_landmark)
		rooms.push_front(_landmark)
	var needs_flats := biome_id in FLOOR_PROFILE.DATA.require_flats
	for room: ModularRoom in rooms:
		var cell: Vector2 = room.get_center_cell()
		_room_rng.seed = int(hash([floor_seed, cell.x, cell.y]))
		var style: String = FLOOR_PROFILE.style_for(biome_id, _room_rng, str(room.get_meta("route_role", "passage")))
		if room.grid_size != Vector2i.ONE:
			style = "atrium"
		if room.has_meta("community_id"):
			style = "gallery"
		if room == _landmark:
			style = str(FLOOR_PROFILE.DATA.landmark_styles.get(biome_id,style))
		if room != _landmark and not room.has_meta("community_id") and room.grid_size == Vector2i.ONE:
			if needs_flats and room.get_meta("route_role","") != "arrival":
				style = "apartments"
				needs_flats = false
			for socket: RoomSocket in room.get_sockets():
				if socket.connected_to == null:
					continue
				var other: Node = socket.connected_to.get_parent()
				while other != null and not other is ModularRoom:
					other = other.get_parent()
				if other and other.has_meta("room_style") and not FLOOR_PROFILE.compatible(style,other.get_meta("room_style")):
					style = "service" if style == "workshop" else "gallery"
					break
		room.set_meta("floor_biome", biome_id)
		if room == _changed_room:
			room.set_meta("changed_after_samosbor", true)
		ROOM_LAYOUT.furnish(room, style, _room_rng, room == _landmark, floor_memory)
		counts[style] = int(counts.get(style, 0)) + 1
		if room == _changed_room:
			ROOM_LAYOUT.alter(room)
	if not outlets.is_empty():
		ROOM_LAYOUT.GREENHOUSE.dress_outlets(outlets)
	generation_stats["room_styles"] = counts
	generation_stats["altered_section"] = str(_changed_room.get_center_cell()) if _changed_room != null else ""
	generation_stats["landmark"] = str(FLOOR_PROFILE.TITLES.get(biome_id, "")) if _landmark != null else ""

func _room_key(room: ModularRoom, kind: String) -> String:
	return "%s:%s" % [str(room.get_center_cell()), kind]

func _field_encounter(room: ModularRoom, kind: String, pos: Vector3, title: String, faction: String = "", reward: Dictionary = {}, suffix: String = "") -> void:
	var marker = FIELD_ENCOUNTER.new()
	marker.kind = kind
	marker.memory = floor_memory
	marker.memory_key = _room_key(room, kind + suffix + faction)
	marker.faction = faction
	marker.reward = reward
	marker.display_name = title
	room.add_child(marker)
	marker.global_position = pos

func _add_anomaly(room: ModularRoom, location: Vector3, icy: bool = false) -> void:
	var area = ANOMALY.new()
	area.collision_layer = 0
	area.collision_mask = PhysicsManager.CHARACTER_LAYER
	area.contamination_per_sec = 0.0 if icy else 4.0
	area.cold_damage_per_sec = 2.0 if icy else 0.0
	area.slow_mult = 0.65 if icy else 0.5
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(7, 2, 7)
	shape.position.y = 1.0
	shape.shape = box
	area.add_child(shape)
	if not icy and biome_id=="GREENHOUSE" and ROOM_LAYOUT.GREENHOUSE.spore_patch(room,area,location):
		room.add_child(area)
		area.global_position = location
		return
	var mesh_node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(7, 0.05, 7)
	mesh_node.mesh = mesh
	mesh_node.position.y = 0.035
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.66, 0.76) if icy else Color(0.36, 0.20, 0.37)
	mat.emission_enabled = true
	mat.emission = mat.albedo_color * 0.3
	mesh_node.material_override = mat
	area.add_child(mesh_node)
	room.add_child(area)
	area.global_position = location

func _add_tech_panel(room: ModularRoom, pos: Vector3, parent: Node3D = null) -> TechPanel:
	var panel = TECH_PANEL.new()
	panel.display_name = "Аварийный щиток"
	panel.memory = floor_memory
	panel.memory_key = _room_key(room, "tech")
	panel.is_activated = bool(floor_memory.get("used", {}).get(panel.memory_key, false))
	panel.repaired = panel.is_activated or floor_memory.get("switches",{}).has(panel.memory_key)
	panel.is_activated = floor_memory.get("switches",{}).get(panel.memory_key,panel.is_activated)
	panel.collision_layer = PhysicsManager.TRIGGER_LAYER
	panel.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8, 1.2, 0.8)
	shape.position.y = 0.6
	shape.shape = box
	panel.add_child(shape)
	var mesh_node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.65, 1.1, 0.5)
	mesh_node.mesh = mesh
	mesh_node.position.y = 0.55
	mesh_node.material_override = WallMaterialLibrary.get_material("wall_shared_utility_pipes", false)
	panel.add_child(mesh_node)
	if preload("res://scripts/visual/prop_visual.gd").mount(panel, "custom_console", mesh_node.position, mesh.size) != null:
		mesh_node.hide()
	(parent if parent else room).add_child(panel)
	panel.global_position = pos
	return panel

func _populate_room_features(room: ModularRoom) -> void:
	var style: String = str(room.get_meta("room_style", ""))
	if style.is_empty():
		return
	var point: Vector3 = room.to_global(Vector3(8.0, 0.12, -7.0))
	if room.has_meta("incident"):
		var incident: String = room.get_meta("incident")
		if incident == "Привал смены":
			_field_encounter(room,"rest",room.to_global(Vector3(13.8,0.1,13)),incident)
		else:
			_field_encounter(room,"stash",room.to_global(Vector3(13.8,0.1,10)),incident,"",{"parts":2,"meds":1},":brigade")
	if style == "service":
		_add_tech_panel(room, point)
	elif style in ["mold", "cold"]:
		_add_anomaly(room, point, style == "cold")
	elif style in ["storage", "ruins"] and _floor_rng.randf() < 0.36:
		_field_encounter(room, "stash", point, "Забаррикадированный тайник", "", {"parts": 3, "fuel": 1})
	if room == _changed_room:
		if biome_id not in ["BETONVOROT_BIOME", "SANTEKH_BIOME"] and not room.has_meta("flat_count") and not room.has_meta("community_id"):
			_add_anomaly(room, room.to_global(Vector3(-8, 0.12, 10)))
		_field_encounter(room, "clue", room.to_global(Vector3(-8, 0.1, 1.7)), "След Самосбора", "", {}, ":" + str(floor_memory.get("change_day", 0)))
	elif room == _landmark:
		var center := Vector3(float(room.grid_size.x - 1) * 21.0, 0, float(room.grid_size.y - 1) * 21.0)
		_field_encounter(room, "clue", room.to_global(center + Vector3(-8, 0.1, 4)), "Записи экспедиции")
		if biome_id == "QUIET_DEN":
			_spawn_trade(room, "skvoznyaki", room.to_global(center + Vector3(4, 0.1, 7)))

func remaining_crates() -> int:
	var count := 0
	for node in find_children("*", "LootContainer", true, false):
		var crate := node as LootContainer
		if crate != null and not crate.is_looted and not crate.has_meta("optional_drawer"):
			count += 1
	return count

func _setup_entry_and_rooms() -> void:
	for room: ModularRoom in _get_all_modular_rooms():
		if room.category == ModularRoom.RoomCategory.ENTRY_LIFT:
			_entry_room = room
			_configure_entry_exit(room)
		_populate_room_loot(room)
		_populate_room_features(room)
		preload("res://scripts/expedition/room_fault.gd").install(room,floor_memory,_floor_rng.seed)
	_signpost_exit_routes()
	_sync_legacy_cluster_aliases()

func _signpost_exit_routes() -> void:
	if _entry_room == null:
		return
	var distances: Dictionary = {_entry_room: 0}
	var queue: Array[ModularRoom] = [_entry_room]
	var routes: Dictionary = {}
	while not queue.is_empty():
		var room: ModularRoom = queue.pop_front()
		for socket: RoomSocket in room.get_sockets():
			if not socket.is_connected or socket.connected_to == null:
				continue
			var neighbor: Node = socket.connected_to.get_parent()
			while neighbor != null and not neighbor is ModularRoom:
				neighbor = neighbor.get_parent()
			if neighbor is ModularRoom and not distances.has(neighbor):
				distances[neighbor] = int(distances[room]) + 1
				routes[neighbor] = socket.connected_to
				queue.append(neighbor)
	for room: ModularRoom in _get_all_modular_rooms():
		for socket: RoomSocket in room.get_sockets():
			if not socket.is_connected or socket.connected_to == null:
				continue
			var neighbor := socket.connected_to.get_parent()
			while neighbor != null and not neighbor is ModularRoom:
				neighbor = neighbor.get_parent()
			if not neighbor is ModularRoom:
				continue
			# Preserve the complete return graph; paint only meaningful turns.
			var to_lift: bool = routes.get(room) == socket
			var junction: bool = room.get_meta("route_role","") == "junction"
			var named: bool = neighbor == _landmark or neighbor.has_meta("community_id")
			if neighbor != _entry_room and not named and not (to_lift and (junction or room == _landmark)):
				if not junction or posmod(hash([room.get_center_cell(),socket.name,"wayfinding"]),4)!=0:
					continue
			var title := "Лифт" if neighbor == _entry_room else str(FLOOR_PROFILE.STYLE_TITLES.get(str(neighbor.get_meta("room_style", "")), "Проход"))
			title=neighbor.get_meta("block_title",title)
			if neighbor == _landmark:
				title = str(FLOOR_PROFILE.TITLES.get(biome_id, title))
			var address := str(neighbor.get_meta("route_label", ""))
			var text := title if address.is_empty() else "%s · %s" % [address, title]
			if socket.has_meta("passage") and not to_lift:
				text += "\n"+str(socket.get_meta("passage"))
			if to_lift:
				text += "\nК лифту · %d" % int(distances[room])
			var half_gap := 1.8
			match socket.socket_type:
				RoomSocket.SocketType.ARCH: half_gap = 5.0
				RoomSocket.SocketType.BREACH: half_gap = 2.6
				RoomSocket.SocketType.VENT_DUCT: half_gap = 1.0
			var inward := -socket.get_outward_direction()
			var at := socket.global_position + socket.global_basis.x * (half_gap + 1.75) + inward * 0.31 + Vector3.UP * 1.85
			var parts := preload("res://scripts/expedition/interior_parts.gd")
			var plaque := parts.plaque(room, room.to_local(at), room.global_basis.inverse() * inward, text, 3.0, room.get_node("Walls"))
			if plaque != null:
				plaque.set_meta("socket", socket)
	generation_stats["exit_routes"] = routes.size()

func _sync_legacy_cluster_aliases() -> void:
	var rooms: Array[ModularRoom] = _get_all_modular_rooms()
	clusters.clear()
	placements.clear()
	for room: ModularRoom in rooms:
		if room.category != ModularRoom.RoomCategory.ENTRY_LIFT:
			clusters.append(room)
	if clusters.is_empty():
		return
	entry_cluster = _entry_room
	var target_count: int = 4 if sector_kind == "secret" else mini(5, maxi(3, clusters.size()))
	var used: Array[Node3D] = []
	for i: int in range(mini(target_count, clusters.size())):
		var index: int = roundi(float(i) * float(clusters.size() - 1) / float(target_count - 1)) if target_count > 1 else 0
		if index >= 0 and index < clusters.size() and not used.has(clusters[index]):
			used.append(clusters[index])
	for i: int in range(used.size()):
		var links: Array[Dictionary] = []
		if i + 1 < used.size():
			links.append({"other": i + 1})
		if i > 0:
			links.append({"other": i - 1})
		placements.append({"links": links})
	clusters = used

func _configure_entry_exit(entry_room: ModularRoom) -> void:
	var floor_mesh := entry_room.get_node_or_null("Floor") as CSGBox3D
	if floor_mesh != null:
		floor_mesh.material = SURFACE.floor_material("hall")
	var exit_mesh := entry_room.get_node_or_null("ElevatorExit/LiftMesh") as CSGBox3D
	if exit_mesh != null:
		exit_mesh.material = WallMaterialLibrary.get_material("wall_shared_utility_pipes", false)
	# Если в room_entry_lift.tscn стоит ElevatorEntry (который открывает меню старта вылазки),
	# переключаем его на ExpeditionExit для эвакуации отряда и выноса DOWNED на базу.
	var elev: Node = entry_room.find_child("ElevatorEntry", true, false)
	if elev != null and ResourceLoader.exists(EXIT_SCRIPT_PATH):
		elev.set_script(load(EXIT_SCRIPT_PATH))
		elev.set("display_name", "Клеть лифта / эвакуация в блок")

var _base_module_placed: bool = false

func _populate_room_loot(room: ModularRoom) -> void:
	if room.loot_spawn_points.is_empty() or not ResourceLoader.exists(LOOT_SCRIPT_PATH):
		return
	var loot_script: Script = load(LOOT_SCRIPT_PATH) as Script
	var style: String = str(room.get_meta("room_style", ""))
	var base_items: Dictionary = FLOOR_PROFILE.LOOT.get(style, expedition_config.loot_common).duplicate()
	if room.category == ModularRoom.RoomCategory.ENTRY_LIFT:
		base_items = {"food": 1, "meds": 1}
	if sector_kind == "secret":
		base_items = expedition_config.loot_secret.duplicate()
	elif room.category == ModularRoom.RoomCategory.ATRIUM or room.category == ModularRoom.RoomCategory.UNIQUE_FACTION or (sector_kind == "deep" and room.category != ModularRoom.RoomCategory.ENTRY_LIFT):
		base_items = expedition_config.loot_rare.duplicate()

	for marker: Marker3D in room.loot_spawn_points:
		if marker == null:
			continue
		var box_body := StaticBody3D.new()
		box_body.set_script(loot_script)
		box_body.set_meta("sector_crate",true)
		box_body.set("display_name", "Контейнер сектора")
		box_body.set("loot_items", base_items.duplicate())
		if not _base_module_placed and room.category != ModularRoom.RoomCategory.ENTRY_LIFT:
			var keys: Array = EconomyManager.MODULE_LABELS.keys()
			var module_id: String = str(keys[_floor_rng.randi_range(0, keys.size() - 1)])
			box_body.set("loot_items", expedition_config.loot_rare.duplicate() if sector_kind == "deep" else expedition_config.loot_common.duplicate())
			box_body.set("base_module_id", module_id)
			box_body.set("display_name", str(EconomyManager.MODULE_LABELS[module_id]))
			_base_module_placed = true
		room.add_child(box_body)
		box_body.global_position = marker.global_position + Vector3(0.0, 0.5, 0.0)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.6, 1.0, 1.6)
		shape.shape = box
		box_body.add_child(shape)
		var key := "bunker_toolbox" if not str(box_body.get("base_module_id")).is_empty() else ("bunker_crate" if base_items.has("parts") else "bunker_footlocker")
		if preload("res://scripts/visual/prop_visual.gd").mount(box_body, key, Vector3(0,-0.05,0), Vector3(1.2,0.9,1.2)) == null:
			var mesh := CSGBox3D.new()
			mesh.size = Vector3(1.2, 0.9, 1.2)
			mesh.material = WallMaterialLibrary.get_material("wall_shared_concrete_panel", false)
			box_body.add_child(mesh)

func _populate_factions_and_recruits() -> void:
	for room: ModularRoom in _get_all_modular_rooms():
		if room.has_meta("assigned_faction_anchor"):
			var faction_id: String = str(room.get_meta("assigned_faction_anchor"))
			_spawn_faction_anchor(room, faction_id)
		if not room.has_meta("community_id") and room.has_meta("spawn_hidden_recruit") and bool(room.get_meta("spawn_hidden_recruit")):
			_spawn_hidden_recruit(room)
	if not FLOOR_PROFILE.is_quiet(biome_id) or (sector_kind == "deep" and biome_id != "QUIET_DEN") or biome_id == "DEFAULT":
		_ensure_initial_enemy()

func _ensure_initial_enemy() -> void:
	if _count_own_enemies() > 0:
		return
	if not ResourceLoader.exists(ENEMY_SCENE_PATH):
		return
	var candidates: Array[ModularRoom] = _get_non_entry_rooms()
	candidates = candidates.filter(func(r: ModularRoom) -> bool: return not r.has_meta("community_id") and r.get_meta("route_role","") != "arrival")
	if biome_id == "QUIET_DEN":
		candidates = candidates.filter(func(r: ModularRoom) -> bool: return r != _landmark)
	if candidates.is_empty():
		return
	var room: ModularRoom = candidates[_floor_rng.randi_range(0, candidates.size() - 1)]
	var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	if enemy_packed == null:
		return
	var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
	if enemy == null:
		return
	_add_field_enemy(enemy)
	enemy.global_position = _get_room_spawn_point(room)

func _spawn_faction_anchor(room: ModularRoom, faction_id: String) -> void:
	if room.faction_anchor_points.is_empty():
		return
	var anchor: Marker3D = room.faction_anchor_points[0]
	if anchor == null:
		return
	# Базовая диспозиция по канону v19.0:
	# HOSTILE (-100): mutants, shatuny, betonvorot, witnesses
	# CAUTIOUS (0): liquidators
	# NEUTRAL (+15): skvoznyaki, santekh
	var standing: int = -100
	if faction_id == "liquidators":
		standing = 0
	elif faction_id == "skvoznyaki" or faction_id == "santekh":
		standing = 15

	room.set_meta("faction_standing", standing + int(ExpeditionManager.faction_relations.get(faction_id, 0)))
	if standing >= 0:
		_spawn_trade(room, faction_id, anchor.global_position)
		return
	if faction_id in ["mutants", "betonvorot", "witnesses"] and ResourceLoader.exists(ENEMY_SCENE_PATH):
		var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
		if enemy_packed != null:
			var count: int = mini(2, expedition_config.max_enemies - _count_own_enemies())
			for i: int in range(count):
				var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
				_add_field_enemy(enemy)
				enemy.global_position = anchor.global_position + Vector3(float(i) * 2.5, 0.2, 0.0)
	if ResourceLoader.exists(PHYSICAL_ENEMY_SCENE_PATH) and faction_id in ["mutants", "shatuny", "liquidators"]:
		var enemy_scene: PackedScene = load(PHYSICAL_ENEMY_SCENE_PATH) as PackedScene
		if enemy_scene != null:
			var enemy: PhysicalEnemy = enemy_scene.instantiate() as PhysicalEnemy
			if enemy != null:
				if faction_id == "shatuny":
					enemy.enemy_type = PhysicalEnemy.EnemyType.SHATUN
				elif faction_id == "liquidators":
					enemy.enemy_type = PhysicalEnemy.EnemyType.LIQUIDATOR
				_add_field_enemy(enemy)
				enemy.global_position = anchor.global_position + Vector3(1.5, 0.2, 1.5)

func _spawn_trade(room: ModularRoom, faction_id: String, pos: Vector3) -> void:
	var names := {"liquidators": "Ликвидатор", "skvoznyaki": "Сквозняк", "santekh": "Сантехмонтаж"}
	var bonus := 1 if int(ExpeditionManager.faction_relations.get(faction_id, 0)) >= 10 else 0
	_field_encounter(room, "trade", pos, str(names.get(faction_id, "Незнакомец")), faction_id, {"fuel": 2 + bonus, "meds": 1})

func _spawn_hidden_recruit(room: ModularRoom) -> void:
	if room.recruit_hide_points.is_empty() or not ResourceLoader.exists(RESIDENT_SCENE_PATH):
		return
	var hide_marker: Marker3D = room.recruit_hide_points[_floor_rng.randi_range(0, room.recruit_hide_points.size() - 1)]
	if hide_marker == null:
		return

	var chosen_path: String = str(floor_memory.get("recruit_path", ""))
	if chosen_path.is_empty():
		var existing_names: Array[String] = []
		for existing in get_tree().get_nodes_in_group("residents"):
			if existing is ResidentController and existing.data != null:
				existing_names.append(existing.data.resident_name)
		var valid_paths: Array[String] = []
		for path: String in expedition_config.recruit_data_pool:
			if ResourceLoader.exists(path):
				var data := load(path) as ResidentData
				if data != null and not existing_names.has(data.resident_name):
					valid_paths.append(path)
		if valid_paths.is_empty():
			return
		chosen_path = valid_paths[_floor_rng.randi_range(0, valid_paths.size() - 1)]
		if not floor_memory.is_empty():
			floor_memory["recruit_path"] = chosen_path
	var resident_packed: PackedScene = load(RESIDENT_SCENE_PATH) as PackedScene
	_instantiate_recruit_npc(resident_packed, chosen_path, hide_marker.global_position)

	# Парный спавн Дяди Миши Золотова и Нины Золотовой (считается за одну встречу по ТЗ v19.0)
	if chosen_path.ends_with("zolotov_misha.tres") and ResourceLoader.exists(expedition_config.nina_data_path):
		_instantiate_recruit_npc(resident_packed, expedition_config.nina_data_path, hide_marker.global_position + Vector3(1.4, 0.0, 0.6))

func _instantiate_recruit_npc(packed: PackedScene, data_path: String, world_pos: Vector3) -> void:
	var npc: Node3D = packed.instantiate() as Node3D
	if npc == null:
		return
	var res_data: Resource = load(data_path)
	if res_data == null or bool(floor_memory.get("rescued", {}).get(data_path, false)):
		npc.queue_free()
		return
	for existing in get_tree().get_nodes_in_group("residents"):
		if existing is ResidentController and existing.data != null and existing.data.resident_name == res_data.resident_name:
			npc.queue_free()
			return
	npc.set("data", res_data)
	npc.set_meta("recruitable", true)
	npc.set_meta("recruit_id", data_path)
	npc.set_meta("recruit_group", "" if data_path.ends_with("/demid.tres") else "survivors")
	add_child(npc)
	npc.global_position = world_pos

func _on_doorway_spawn_requested(world_pos: Vector3, rotation_y: float, socket_type: RoomSocket.SocketType) -> void:
	# По канону v19.0: цветные индикаторы угроз/лута над проёмами убраны, заваривания в вылазках нет.
	# Здесь спавнится дверная коробка/полотно только для обычных дверных стыков MAIN_DOOR.
	if socket_type != RoomSocket.SocketType.MAIN_DOOR:
		return
	var mount := Marker3D.new()
	mount.name = "DoorwayMount"
	add_child(mount)
	mount.global_position = world_pos
	mount.rotation.y = rotation_y

func _get_all_modular_rooms() -> Array[ModularRoom]:
	var rooms: Array[ModularRoom] = []
	if generator == null:
		return rooms
	for child: Node in generator.get_children():
		var room: ModularRoom = child as ModularRoom
		if room != null:
			rooms.append(room)
	return rooms

func _get_non_entry_rooms() -> Array[ModularRoom]:
	var rooms: Array[ModularRoom] = []
	for room: ModularRoom in _get_all_modular_rooms():
		if room.category != ModularRoom.RoomCategory.ENTRY_LIFT:
			rooms.append(room)
	return rooms

func _get_room_spawn_point(room: ModularRoom) -> Vector3:
	if not room.faction_anchor_points.is_empty() and room.faction_anchor_points[0] != null:
		return room.faction_anchor_points[0].global_position
	return room.global_position + Vector3(0.0, 0.3, 0.0)

func _add_field_enemy(enemy: Node3D) -> void:
	add_child(enemy)
	var agent := enemy.get_node_or_null("NavigationAgent3D") as NavigationAgent3D
	if agent != null:
		agent.path_desired_distance = 0.85
		agent.target_desired_distance = 0.9

func _count_own_enemies() -> int:
	var count: int = 0
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and FloorLayout.get_floor_of(enemy) == self:
			count += 1
	return count
