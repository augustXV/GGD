class_name ExpeditionGenerator
extends Node3D

## Процедурный генератор просторных этажей вылазок «БЛОК-УПРАВЛЕНИЕ» (Godot 4.8).
## Эталонный масштаб: CELL_SIZE = 42.0 м, базовый объём = 28 клеток с разбросом ±25% (21–35 клеток).

signal generation_completed(floor_stats: Dictionary)
signal doorway_spawn_requested(world_pos: Vector3, rotation_y: float, socket_type: RoomSocket.SocketType)

const CELL_SIZE: float = 42.0
const SOCKET_MATCH_TOLERANCE: float = 0.75
const BREACH_CONNECT_CHANCE: float = 0.38
const RECRUIT_SPAWN_CHANCE: float = 0.18 # 15–20% шанс спавна макс. 1 рекрута на этаж

@export_group("Масштаб и бюджет этажа")
@export var base_target_cells: int = 28
@export_range(0.0, 0.5, 0.05) var size_variance: float = 0.25 # От -25% до +25%
@export var base_siren_time_sec: float = 315.0 # Базовое время до Сирены (270–360 с)

@export_group("Пул модулей-комнат (PackedScene)")
@export var entry_room_scene: PackedScene
@export var standard_room_scenes: Array[PackedScene] = []
@export var unique_faction_room_scenes: Array[PackedScene] = []

@export_group("Навигация")
@export var nav_region: NavigationRegion3D

var _rng := RandomNumberGenerator.new()
var _occupied_grid: Dictionary = {} # Vector2i -> ModularRoom
var _placed_rooms: Array[ModularRoom] = []
var _has_unique_faction_room: bool = false
var _unique_faction_id: String = ""
var _current_biome: String = "DEFAULT"
var _cached_std_scenes: Array[PackedScene] = []
var _cached_unique_scenes: Array[PackedScene] = []

func generate_floor(biome_id: String = "DEFAULT", forced_seed: int = 0) -> Dictionary:
	_clear_previous()
	_current_biome = biome_id
	_cached_std_scenes = _filter_scenes_by_biome(standard_room_scenes)
	_cached_unique_scenes = _filter_scenes_by_biome(unique_faction_room_scenes)

	if forced_seed != 0:
		_rng.seed = forced_seed
	else:
		_rng.randomize()

	# 1. Целевой бюджет клеток и пропорциональный таймер Сирены
	var mult: float = _rng.randf_range(1.0 - size_variance, 1.0 + size_variance)
	var target_cells: int = maxi(10, roundi(float(base_target_cells) * mult))
	var scaled_siren_time: float = base_siren_time_sec * mult

	# 2. Стартовый Лифтовый холл в центре сетки
	var entry_room: ModularRoom = _try_place_room(entry_room_scene, Vector2i.ZERO, 0)
	if entry_room == null:
		push_error("ExpeditionGenerator: не удалось создать стартовый Лифтовый холл!")
		return {}

	# 3. Наращиваем модули по свободным сокетам (без лишних пересозданий сцен)
	var safety_iterations: int = 0
	var max_iterations: int = 120
	var failed_streak: int = 0

	while _occupied_grid.size() < target_cells and safety_iterations < max_iterations and failed_streak < 25:
		safety_iterations += 1
		var open_sockets: Array[RoomSocket] = _collect_open_sockets()
		if open_sockets.is_empty():
			break

		var base_socket: RoomSocket = open_sockets[_rng.randi_range(0, open_sockets.size() - 1)]
		var candidate_scene: PackedScene = _pick_candidate_scene()
		if candidate_scene == null:
			break

		if _attempt_attach_to_socket(base_socket, candidate_scene):
			failed_streak = 0
		else:
			failed_streak += 1

	# 4. Соединяем смежные встречные сокеты (кольцевые обходы и проломы 38%)
	_connect_adjacent_sockets()

	# 5. Запечатываем все несостыкованные сокеты бетонными заглушками
	for room: ModularRoom in _placed_rooms:
		room.finalize_sockets()

	# 6. Разносим 2–5 фракций по Якорям + редкий спавн 1 нефракционного рекрута (18%)
	var active_factions: Array[String] = _setup_faction_anchors()
	var spawned_recruit: bool = _try_spawn_single_recruit()

	# 7. Запекаем NavigationMesh после обновления геометрии CSG
	if nav_region != null:
		call_deferred("_bake_navigation_async")

	var stats: Dictionary = {
		"cells_count": _occupied_grid.size(),
		"rooms_count": _placed_rooms.size(),
		"scale_multiplier": snappedf(mult, 0.01),
		"siren_duration_sec": roundi(scaled_siren_time),
		"unique_faction_hub": _unique_faction_id,
		"active_factions": active_factions,
		"has_recruit": spawned_recruit,
	}
	generation_completed.emit(stats)
	return stats

func _bake_navigation_async() -> void:
	if nav_region == null or not is_inside_tree():
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	if is_instance_valid(nav_region) and not nav_region.is_baking():
		nav_region.bake_navigation_mesh(true)

func _clear_previous() -> void:
	for room: ModularRoom in _placed_rooms:
		if is_instance_valid(room):
			room.queue_free()
	_placed_rooms.clear()
	_occupied_grid.clear()
	_has_unique_faction_room = false
	_unique_faction_id = ""

func _pick_candidate_scene() -> PackedScene:
	# Правило v19.0: максимум ОДНА крупная уникальная локация фракции на этаж
	if not _has_unique_faction_room and not _cached_unique_scenes.is_empty():
		if _placed_rooms.size() >= 3 and _rng.randf() < 0.30:
			return _cached_unique_scenes[_rng.randi_range(0, _cached_unique_scenes.size() - 1)]

	if _cached_std_scenes.is_empty():
		return null
	return _cached_std_scenes[_rng.randi_range(0, _cached_std_scenes.size() - 1)]

func _filter_scenes_by_biome(pool: Array[PackedScene]) -> Array[PackedScene]:
	var result: Array[PackedScene] = []
	for scene: PackedScene in pool:
		if scene == null:
			continue
		var temp: ModularRoom = scene.instantiate() as ModularRoom
		if temp != null:
			if temp.allowed_biomes.is_empty() or temp.allowed_biomes.has(_current_biome):
				result.append(scene)
			temp.queue_free()
	return result
func _collect_open_sockets() -> Array[RoomSocket]:
	var result: Array[RoomSocket] = []
	for room: ModularRoom in _placed_rooms:
		for sock: RoomSocket in room.get_sockets():
			if not sock.is_connected:
				result.append(sock)
	return result

func _attempt_attach_to_socket(target_socket: RoomSocket, candidate_scene: PackedScene) -> bool:
	var rotations: Array[int] = [0, 1, 2, 3]
	rotations.shuffle()

	for rot: int in rotations:
		var candidate: ModularRoom = candidate_scene.instantiate() as ModularRoom
		if candidate == null:
			continue
		add_child(candidate)
		candidate.rotation_steps = rot
		candidate.rotation.y = float(rot) * (PI * 0.5)

		var cand_sockets: Array[RoomSocket] = candidate.get_sockets()
		cand_sockets.shuffle()

		for c_sock: RoomSocket in cand_sockets:
			if not _are_sockets_compatible(target_socket, c_sock):
				continue

			# Сдвигаем кандидата так, чтобы сокеты совпали по мировым координатам
			var offset: Vector3 = target_socket.global_position - c_sock.global_position
			candidate.global_position += offset

			# Вычисляем реально занятые клетки по мировым центрам ячеек префаба (учитывает поворот 2x1 и 2x2)
			var cells: Array[Vector2i] = candidate.compute_world_cells(CELL_SIZE)
			if _are_cells_free(cells):
				_register_room_cells(candidate, cells)
				_link_sockets(target_socket, c_sock)
				return true

		remove_child(candidate)
		candidate.queue_free()

	return false

func _try_place_room(scene: PackedScene, origin_cell: Vector2i, rot: int) -> ModularRoom:
	if scene == null:
		return null
	var room: ModularRoom = scene.instantiate() as ModularRoom
	if room == null:
		return null

	add_child(room)
	room.rotation_steps = rot
	room.rotation.y = float(rot) * (PI * 0.5)
	room.global_position = Vector3(float(origin_cell.x) * CELL_SIZE, 0.0, float(origin_cell.y) * CELL_SIZE)

	var cells: Array[Vector2i] = room.compute_world_cells(CELL_SIZE)
	if not _are_cells_free(cells):
		remove_child(room)
		room.queue_free()
		return null

	_register_room_cells(room, cells)
	return room

func _are_cells_free(cells: Array[Vector2i]) -> bool:
	for cell: Vector2i in cells:
		if _occupied_grid.has(cell):
			return false
	return true

func _register_room_cells(room: ModularRoom, cells: Array[Vector2i]) -> void:
	room.occupied_cells = cells.duplicate()
	for cell: Vector2i in cells:
		_occupied_grid[cell] = room

	_placed_rooms.append(room)
	if room.category == ModularRoom.RoomCategory.UNIQUE_FACTION:
		_has_unique_faction_room = true
		_unique_faction_id = room.unique_faction_id

func _link_sockets(a: RoomSocket, b: RoomSocket) -> void:
	a.set_connected(b)
	b.set_connected(a)
	var mid_pos: Vector3 = (a.global_position + b.global_position) * 0.5
	var yaw: float = atan2(a.get_outward_direction().x, a.get_outward_direction().z)
	doorway_spawn_requested.emit(mid_pos, yaw, a.socket_type)

func _are_sockets_compatible(a: RoomSocket, b: RoomSocket) -> bool:
	# Сокеты должны смотреть строго навстречу друг другу (ось -Z в противоположные стороны)
	var dir_a: Vector3 = a.get_outward_direction()
	var dir_b: Vector3 = b.get_outward_direction()
	if dir_a.dot(dir_b) > -0.9:
		return false

	if a.socket_type == b.socket_type:
		return true
	if (a.socket_type == RoomSocket.SocketType.MAIN_DOOR and b.socket_type == RoomSocket.SocketType.ARCH) \
	or (a.socket_type == RoomSocket.SocketType.ARCH and b.socket_type == RoomSocket.SocketType.MAIN_DOOR):
		return true
	return false

func _connect_adjacent_sockets() -> void:
	# Второй проход: соединяем встречные сокеты (кольцевые обходы и проломы 38%)
	var open_list: Array[RoomSocket] = _collect_open_sockets()
	for i: int in range(open_list.size()):
		var s_a: RoomSocket = open_list[i]
		if s_a.is_connected:
			continue
		for j: int in range(i + 1, open_list.size()):
			var s_b: RoomSocket = open_list[j]
			if s_b.is_connected:
				continue
			if s_a.global_position.distance_to(s_b.global_position) <= SOCKET_MATCH_TOLERANCE:
				if not _are_sockets_compatible(s_a, s_b):
					continue
				if s_a.socket_type == RoomSocket.SocketType.BREACH and _rng.randf() > BREACH_CONNECT_CHANCE:
					continue
				_link_sockets(s_a, s_b)
				break

func _setup_faction_anchors() -> Array[String]:
	# 2–5 фракций на этаж (включая игрока; минимум 1 враждебная)
	var active: Array[String] = ["player"]
	if _unique_faction_id != "" and not active.has(_unique_faction_id):
		active.append(_unique_faction_id)

	var hostile_pool: Array[String] = ["mutants", "shatuny", "betonvorot", "witnesses"]
	var neutral_pool: Array[String] = ["liquidators", "skvoznyaki", "santekh"]
	hostile_pool.shuffle()
	neutral_pool.shuffle()

	var has_hostile: bool = false
	for f: String in active:
		if hostile_pool.has(f):
			has_hostile = true
	if not has_hostile:
		active.append(hostile_pool.pop_back())

	var extra_count: int = _rng.randi_range(1, 2)
	var combined_pool: Array[String] = hostile_pool + neutral_pool
	combined_pool.shuffle()
	for _i: int in range(extra_count):
		if combined_pool.is_empty() or active.size() >= 5:
			break
		var next_f: String = combined_pool.pop_back()
		if not active.has(next_f):
			active.append(next_f)

	var candidate_rooms: Array[ModularRoom] = []
	for room: ModularRoom in _placed_rooms:
		if room.category != ModularRoom.RoomCategory.ENTRY_LIFT and not room.faction_anchor_points.is_empty():
			candidate_rooms.append(room)

	candidate_rooms.sort_custom(func(a: ModularRoom, b: ModularRoom) -> bool:
		return a.get_center_cell().length_squared() > b.get_center_cell().length_squared()
	)

	var anchor_idx: int = 0
	for faction_id: String in active:
		if faction_id == "player":
			continue
		if anchor_idx >= candidate_rooms.size():
			break
		var target_room: ModularRoom = candidate_rooms[anchor_idx]
		if faction_id == _unique_faction_id:
			for r: ModularRoom in candidate_rooms:
				if r.category == ModularRoom.RoomCategory.UNIQUE_FACTION:
					target_room = r
					break
		target_room.set_meta("assigned_faction_anchor", faction_id)
		anchor_idx += 1

	return active

func _try_spawn_single_recruit() -> bool:
	if _rng.randf() > RECRUIT_SPAWN_CHANCE:
		return false

	var hiding_rooms: Array[ModularRoom] = []
	for room: ModularRoom in _placed_rooms:
		if room.category != ModularRoom.RoomCategory.ENTRY_LIFT and not room.recruit_hide_points.is_empty():
			if not room.has_meta("assigned_faction_anchor"):
				hiding_rooms.append(room)

	if hiding_rooms.is_empty():
		return false

	var chosen_room: ModularRoom = hiding_rooms[_rng.randi_range(0, hiding_rooms.size() - 1)]
	chosen_room.set_meta("spawn_hidden_recruit", true)
	return true
