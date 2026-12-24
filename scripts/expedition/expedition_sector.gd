class_name ExpeditionSector
extends BuildingFloor

const ENTRY_ROOM_PATH := "res://scenes/expedition/rooms/room_entry_lift.tscn"
const STANDARD_ROOM_PATHS: Array[String] = [
	"res://scenes/expedition/rooms/room_apartments_1x1.tscn",
	"res://scenes/expedition/rooms/room_atrium_2x2.tscn",
	"res://scenes/expedition/rooms/room_template_1x1.tscn",
]
const UNIQUE_ROOM_PATHS: Array[String] = [
	"res://scenes/expedition/rooms/room_betonvorot_bath.tscn",
	"res://scenes/expedition/rooms/room_shatuny_camp.tscn",
	"res://scenes/expedition/rooms/room_santekh_hub.tscn",
	"res://scenes/expedition/rooms/room_liquidator_barracks.tscn",
	"res://scenes/expedition/rooms/room_oppo_09p.tscn",
]

const LOOT_SCRIPT_PATH := "res://scripts/interactables/loot_container.gd"
const EXIT_SCRIPT_PATH := "res://scripts/expedition/expedition_exit.gd"
const ENEMY_SCENE_PATH := "res://scenes/enemy_possessed.tscn"
const PHYSICAL_ENEMY_SCENE_PATH := "res://scenes/enemy_physics.tscn"
const RESIDENT_SCENE_PATH := "res://scenes/resident.tscn"
const RECRUIT_DATA_POOL: Array[String] = [
	"res://data/residents/petya.tres",
	"res://data/residents/zolotov_misha.tres",
	"res://data/residents/zoya.tres",
	"res://data/residents/arkasha.tres",
	"res://data/residents/lifter.tres",
	"res://data/residents/palych.tres",
	"res://data/residents/klava.tres",
	"res://data/residents/narek.tres",
]
const NINA_DATA_PATH := "res://data/residents/zolotova_nina.tres"
const BACKGROUND_TICK: float = 1.0

var sector_kind: String = "shallow"
var biome_id: String = "DEFAULT"
var expedition_config: ExpeditionConfig
var generator: ExpeditionGenerator = null
var nav_region: NavigationRegion3D = null
var generation_stats: Dictionary = {}

# Совместимость со старым кодом/тестами
var placements: Array[Dictionary] = []
var clusters: Array[Node3D] = []
var entry_cluster: Node3D = null

var _entry_room: ModularRoom = null
var _damage_acc: float = 0.0
var _tick_acc: float = 0.0

func build(kind: String, cfg: ExpeditionConfig, target_biome: String = "DEFAULT") -> void:
	sector_kind = kind
	expedition_config = cfg
	biome_id = target_biome
	floor_display_name = "Секретный сектор (вентиляция)" if kind == "secret" else "Сектор вылазки (%s)" % kind

	nav_region = NavigationRegion3D.new()
	nav_region.name = "NavigationRegion3D"
	var nav_mesh := NavigationMesh.new()
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.cell_size = 0.65
	nav_mesh.cell_height = 0.35
	nav_mesh.agent_height = 2.0
	nav_mesh.agent_radius = 0.55
	nav_region.navigation_mesh = nav_mesh
	add_child(nav_region)

	generator = ExpeditionGenerator.new()
	generator.name = "ExpeditionGenerator"
	generator.nav_region = nav_region
	generator.doorway_spawn_requested.connect(_on_doorway_spawn_requested)
	_configure_generator_pools()
	nav_region.add_child(generator)

	generation_stats = generator.generate_floor(biome_id)
	_setup_entry_and_rooms()
	_populate_factions_and_recruits()

func _configure_generator_pools() -> void:
	if ResourceLoader.exists(ENTRY_ROOM_PATH):
		generator.entry_room_scene = load(ENTRY_ROOM_PATH) as PackedScene
	for path: String in STANDARD_ROOM_PATHS:
		if ResourceLoader.exists(path):
			var packed: PackedScene = load(path) as PackedScene
			if packed != null:
				generator.standard_room_scenes.append(packed)
	for path: String in UNIQUE_ROOM_PATHS:
		if ResourceLoader.exists(path):
			var packed: PackedScene = load(path) as PackedScene
			if packed != null:
				generator.unique_faction_room_scenes.append(packed)

	if sector_kind == "shallow":
		generator.base_target_cells = 28
		generator.size_variance = 0.25
		generator.base_siren_time_sec = 315.0
	elif sector_kind == "secret":
		generator.base_target_cells = 28
		generator.size_variance = 0.25
		generator.base_siren_time_sec = 315.0
	else:
		generator.base_target_cells = 28
		generator.size_variance = 0.25
		generator.base_siren_time_sec = 315.0

func get_entry_position() -> Vector3:
	if _entry_room != null:
		var spawn: Marker3D = _entry_room.find_child("PlayerSpawnPoint", true, false) as Marker3D
		if spawn != null:
			return global_position + _entry_room.position + spawn.position
		return global_position + _entry_room.position + Vector3(0.0, 0.4, 0.0)
	return global_position + Vector3(0.0, 0.4, 0.0)

func light_cluster(_cluster: Node3D) -> void:
	pass

func light_room_and_neighbors(room: ModularRoom) -> void:
	if room == null:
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
	var local_x: float = world_pos.x - global_position.x
	var local_z: float = world_pos.z - global_position.z
	var cell := Vector2i(
		roundi(local_x / ExpeditionGenerator.CELL_SIZE),
		roundi(local_z / ExpeditionGenerator.CELL_SIZE)
	)
	for room: ModularRoom in _get_all_modular_rooms():
		if room.is_lit and room.occupied_cells.has(cell):
			return true
	return false

func spawn_threat_wave(count: int) -> int:
	var cap: int = expedition_config.max_enemies + expedition_config.siren_extra_enemies + expedition_config.samosbor_extra_enemies
	var to_spawn: int = mini(count, maxi(0, cap - _count_own_enemies()))
	if to_spawn <= 0 or not ResourceLoader.exists(ENEMY_SCENE_PATH):
		return 0
	var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	var candidates: Array[ModularRoom] = _get_non_entry_rooms()
	if candidates.is_empty():
		return 0
	var spawned: int = 0
	for _i: int in range(to_spawn):
		var room: ModularRoom = candidates[randi() % candidates.size()]
		var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
		add_child(enemy)
		enemy.global_position = _get_room_spawn_point(room)
		spawned += 1
	return spawned

func _process(delta: float) -> void:
	if GameManager.is_game_over or expedition_config == null:
		return
	_tick_acc += delta
	if _tick_acc < BACKGROUND_TICK:
		return
	_tick_acc -= BACKGROUND_TICK
	var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	if player == null or player.get_floor_index() != floor_index:
		return
	# По канону v19.0 вне Самосбора здоровье само по себе не утекает (урон идёт только при активном Самосборе или от Фона >= порога)
	if not GameManager.is_samosbor_active():
		return
	var rate: float = expedition_config.samosbor_hp_per_sec
	_damage_acc += rate * BACKGROUND_TICK
	if _damage_acc >= 1.0:
		var dmg: int = int(_damage_acc)
		_damage_acc -= float(dmg)
		player.take_damage(dmg)

func _setup_entry_and_rooms() -> void:
	for room: ModularRoom in _get_all_modular_rooms():
		if room.category == ModularRoom.RoomCategory.ENTRY_LIFT:
			_entry_room = room
			_configure_entry_exit(room)
		_populate_room_loot(room)
	_sync_legacy_cluster_aliases()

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
	# Если в room_entry_lift.tscn стоит ElevatorEntry (который открывает меню старта вылазки),
	# переключаем его на ExpeditionExit для эвакуации отряда и выноса DOWNED на базу.
	var elev: Node = entry_room.find_child("ElevatorEntry", true, false)
	if elev != null and ResourceLoader.exists(EXIT_SCRIPT_PATH):
		elev.set_script(load(EXIT_SCRIPT_PATH))
		elev.set("display_name", "Клеть лифта / эвакуация в блок")

func _populate_room_loot(room: ModularRoom) -> void:
	if room.loot_spawn_points.is_empty() or not ResourceLoader.exists(LOOT_SCRIPT_PATH):
		return
	var loot_script: Script = load(LOOT_SCRIPT_PATH) as Script
	var base_items: Dictionary = expedition_config.loot_common.duplicate()
	if sector_kind == "secret":
		base_items = expedition_config.loot_secret.duplicate()
	elif room.category == ModularRoom.RoomCategory.ATRIUM or room.category == ModularRoom.RoomCategory.UNIQUE_FACTION:
		base_items = expedition_config.loot_rare.duplicate()

	for marker: Marker3D in room.loot_spawn_points:
		if marker == null:
			continue
		var loot_generator := LootGenerator.new()
		if randf() < 0.45:
			loot_generator.spawn_room_loot(room, marker.global_position, 1.0)
		var box_body := StaticBody3D.new()
		box_body.set_script(loot_script)
		box_body.set("display_name", "Контейнер сектора")
		box_body.set("loot_items", base_items.duplicate())
		room.add_child(box_body)
		box_body.global_position = marker.global_position + Vector3(0.0, 0.5, 0.0)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.6, 1.0, 1.6)
		shape.shape = box
		box_body.add_child(shape)
		var mesh := CSGBox3D.new()
		mesh.size = Vector3(1.2, 0.9, 1.2)
		box_body.add_child(mesh)

func _populate_factions_and_recruits() -> void:
	for room: ModularRoom in _get_all_modular_rooms():
		if room.has_meta("assigned_faction_anchor"):
			var faction_id: String = str(room.get_meta("assigned_faction_anchor"))
			_spawn_faction_anchor(room, faction_id)
		if room.has_meta("spawn_hidden_recruit") and bool(room.get_meta("spawn_hidden_recruit")):
			_spawn_hidden_recruit(room)
	_ensure_initial_enemy()

func _ensure_initial_enemy() -> void:
	if _count_own_enemies() > 0:
		return
	if not ResourceLoader.exists(ENEMY_SCENE_PATH):
		return
	var candidates: Array[ModularRoom] = _get_non_entry_rooms()
	if candidates.is_empty():
		return
	var room: ModularRoom = candidates[randi() % candidates.size()]
	var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	if enemy_packed == null:
		return
	var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
	if enemy == null:
		return
	add_child(enemy)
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

	room.set_meta("faction_standing", standing)
	if faction_id == "mutants" and ResourceLoader.exists(ENEMY_SCENE_PATH):
		var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
		if enemy_packed != null:
			var count: int = mini(2, expedition_config.max_enemies - _count_own_enemies())
			for i: int in range(count):
				var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
				add_child(enemy)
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
				add_child(enemy)
				enemy.global_position = anchor.global_position + Vector3(1.5, 0.2, 1.5)

func _spawn_hidden_recruit(room: ModularRoom) -> void:
	if room.recruit_hide_points.is_empty() or not ResourceLoader.exists(RESIDENT_SCENE_PATH):
		return
	var hide_marker: Marker3D = room.recruit_hide_points[randi() % room.recruit_hide_points.size()]
	if hide_marker == null:
		return

	var valid_paths: Array[String] = []
	for path: String in RECRUIT_DATA_POOL:
		if ResourceLoader.exists(path):
			valid_paths.append(path)
	if valid_paths.is_empty():
		return

	var chosen_path: String = valid_paths[randi() % valid_paths.size()]
	var resident_packed: PackedScene = load(RESIDENT_SCENE_PATH) as PackedScene
	_instantiate_recruit_npc(resident_packed, chosen_path, hide_marker.global_position)

	# Парный спавн Дяди Миши Золотова и Нины Золотовой (считается за одну встречу по ТЗ v19.0)
	if chosen_path.ends_with("zolotov_misha.tres") and ResourceLoader.exists(NINA_DATA_PATH):
		_instantiate_recruit_npc(resident_packed, NINA_DATA_PATH, hide_marker.global_position + Vector3(1.4, 0.0, 0.6))

func _instantiate_recruit_npc(packed: PackedScene, data_path: String, world_pos: Vector3) -> void:
	var npc: Node3D = packed.instantiate() as Node3D
	if npc == null:
		return
	var res_data: Resource = load(data_path)
	if res_data != null:
		npc.set("data", res_data)
	npc.set_meta("recruitable", true)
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

func _count_own_enemies() -> int:
	var count: int = 0
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var enemy: PossessedEnemy = node as PossessedEnemy
		if enemy != null and enemy.get_floor_index() == floor_index:
			count += 1
	return count
