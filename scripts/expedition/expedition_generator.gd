class_name ExpeditionGenerator
extends Node3D

## Процедурный генератор просторных этажей вылазок «БЛОК-УПРАВЛЕНИЕ» (Godot 4.8).
## Эталонный масштаб: CELL_SIZE = 42.0 м, базовый объём = 28 клеток с разбросом ±25% (21–35 клеток).

signal generation_completed(floor_stats: Dictionary)

const CELL_SIZE: float = 42.0
const SOCKET_MATCH_TOLERANCE: float = 1.25
const BREACH_CONNECT_CHANCE: float = 0.38
const RECRUIT_SPAWN_CHANCE: float = 0.18 # 15–20% шанс спавна макс. 1 рекрута на этаж

@export_group("Масштаб и бюджет этажа")
@export var base_target_cells: int = 28
@export_range(0.0, 0.5, 0.05) var size_variance: float = 0.25 # От -25% до +25%
@export var base_siren_time_sec: float = 315.0 # Базовое время до Сирены (масштабируется с размером)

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

func generate_floor(biome_id: String = "DEFAULT", forced_seed: int = 0) -> Dictionary:
	_clear_previous()
	_current_biome = biome_id

	if forced_seed != 0:
		_rng.seed = forced_seed
	else:
		_rng.randomize()

	# 1. Вычисляем целевой бюджет клеток с разбросом от -25% до +25%
	var mult: float = _rng.randf_range(1.0 - size_variance, 1.0 + size_variance)
	var target_cells: int = maxi(14, roundi(float(base_target_cells) * mult))
	var scaled_siren_time: float = base_siren_time_sec * mult

	# 2. Ставим стартовый Лифтовый холл в центр координатной сетки
	var entry_room: ModularRoom = _try_place_room(entry_room_scene, Vector2i.ZERO, 0)
	if entry_room == null:
		push_error("ExpeditionGenerator: не удалось создать стартовый Лифтовый холл!")
		return {}

	# 3. Наращиваем модули по свободным сокетам (с приоритетом на крупную локацию и петли)
	var safety_iterations: int = 0
	var max_iterations: int = 350

	while _occupied_grid.size() < target_cells and safety_iterations < max_iterations:
		safety_iterations += 1
		var open_sockets: Array[RoomSocket] = _collect_open_sockets()
		if open_sockets.is_empty():
			break

		var base_socket: RoomSocket = open_sockets[_rng.randi_range(0, open_sockets.size() - 1)]
		var candidate_scene: PackedScene = _pick_candidate_scene()
		if candidate_scene == null:
			continue

		_attempt_attach_to_socket(base_socket, candidate_scene)

	# 4. Соединяем смежные параллельные сокеты (образуем петли и проломы 35–40% между квартирами)
	_connect_adjacent_sockets()

	# 5. Запечатываем все оставшиеся пустые выходы глухими стенами/завалами
	for room: ModularRoom in _placed_rooms:
		room.finalize_sockets()

	# 6. Расставляем 2–5 фракций по удалённым Якорям + редкий спавн 1 рекрута (15–20%)
	var active_factions: Array[String] = _setup_faction_anchors()
	var spawned_recruit: bool = _try_spawn_single_recruit()

	# 7. Запекаем NavigationMesh для отряда, фракций и мутантов
	if nav_region != null:
		nav_region.bake_navigation_mesh(false)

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

func _clear_previous() -> void:
	for room: ModularRoom in _placed_rooms:
		if is_instance_valid(room):
			room.queue_free()
	_placed_rooms.clear()
	_occupied_grid.clear()
	_has_unique_faction_room = false
	_unique_faction_id = ""

func _pick_candidate_scene() -> PackedScene:
	# Правило: максимум ОДНА крупная уникальная локация фракции на этаж
	if not _has_unique_faction_room and not unique_faction_room_scenes.is_empty():
		# Шанс попытаться поставить уникальную базу фракции на раннем/среднем этапе роста этажа
		if _placed_rooms.size() >= 3 and _rng.randf() < 0.25:
			var valid_unique: Array[PackedScene] = _filter_scenes_by_biome(unique_faction_room_scenes)
			if not valid_unique.is_empty():
				return valid_unique[_rng.randi_range(0, valid_unique.size() - 1)]

	var valid_std: Array[PackedScene] = _filter_scenes_by_biome(standard_room_scenes)
	if valid_std.is_empty():
		return null
	return valid_std[_rng.randi_range(0, valid_std.size() - 1)]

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

			# Выравниваем комнату так, чтобы сокеты совпали по мировым координатам
			var offset: Vector3 = target_socket.global_position - c_sock.global_position
			candidate.global_position += offset

			var origin_cell := Vector2i(
				roundi(candidate.global_position.x / CELL_SIZE),
				roundi(candidate.global_position.z / CELL_SIZE)
			)
			var rot_size: Vector2i = candidate.get_rotated_grid_size(rot)

			if _can_place_cells(origin_cell, rot_size):
				_register_room_cells(candidate, origin_cell, rot_size)
				target_socket.set_connected(c_sock)
				c_sock.set_connected(target_socket)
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
	var rot_size: Vector2i = room.get_rotated_grid_size(rot)
	if not _can_place_cells(origin_cell, rot_size):
		room.queue_free()
		return null

	add_child(room)
	room.rotation_steps = rot
	room.rotation.y = float(rot) * (PI * 0.5)
	room.global_position = Vector3(float(origin_cell.x) * CELL_SIZE, 0.0, float(origin_cell.y) * CELL_SIZE)
	_register_room_cells(room, origin_cell, rot_size)
	return room

func _can_place_cells(origin: Vector2i, size: Vector2i) -> bool:
	for x: int in range(origin.x, origin.x + size.x):
		for z: int in range(origin.y, origin.y + size.y):
			if _occupied_grid.has(Vector2i(x, z)):
				return false
	return true

func _register_room_cells(room: ModularRoom, origin: Vector2i, size: Vector2i) -> void:
	room.occupied_cells.clear()
	for x: int in range(origin.x, origin.x + size.x):
		for z: int in range(origin.y, origin.y + size.y):
			var cell := Vector2i(x, z)
			_occupied_grid[cell] = room
			room.occupied_cells.append(cell)

	_placed_rooms.append(room)
	if room.category == ModularRoom.RoomCategory.UNIQUE_FACTION:
		_has_unique_faction_room = true
		_unique_faction_id = room.unique_faction_id

func _are_sockets_compatible(a: RoomSocket, b: RoomSocket) -> bool:
	# Проверяем, что сокеты одного типа (или дверь-арка)
	if a.socket_type == b.socket_type:
		return true
	if (a.socket_type == RoomSocket.SocketType.MAIN_DOOR and b.socket_type == RoomSocket.SocketType.ARCH) \
	or (a.socket_type == RoomSocket.SocketType.ARCH and b.socket_type == RoomSocket.SocketType.MAIN_DOOR):
		return true
	return false

func _connect_adjacent_sockets() -> void:
	# Второй проход: соединяем сокеты, оказавшиеся рядом (создаём кольца и проломы 35–40%)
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
				# Для проломов BREACH применяем шанс 38% (иначе стена остаётся глухой)
				if s_a.socket_type == RoomSocket.SocketType.BREACH and _rng.randf() > BREACH_CONNECT_CHANCE:
					continue
				s_a.set_connected(s_b)
				s_b.set_connected(s_a)
				break

func _setup_faction_anchors() -> Array[String]:
	# Выбираем 2–5 фракций на этаж (включая игрока; минимум 1 враждебная)
	var active: Array[String] = ["player"]
	if _unique_faction_id != "" and not active.has(_unique_faction_id):
		active.append(_unique_faction_id)

	var hostile_pool: Array[String] = ["mutants", "shatuny", "betonvorot", "witnesses"]
	var neutral_pool: Array[String] = ["liquidators", "skvoznyaki", "santekh"]
	hostile_pool.shuffle()
	neutral_pool.shuffle()

	# Гарантируем минимум одну враждебную фракцию на этаже
	var has_hostile: bool = false
	for f: String in active:
		if hostile_pool.has(f):
			has_hostile = true
	if not has_hostile:
		active.append(hostile_pool.pop_back())

	# Добираем ещё 1–2 фракции для живых столкновений на стыках маршрутов
	var extra_count: int = _rng.randi_range(1, 2)
	var combined_pool: Array[String] = hostile_pool + neutral_pool
	combined_pool.shuffle()
	for _i: int in range(extra_count):
		if combined_pool.is_empty() or active.size() >= 5:
			break
		var next_f: String = combined_pool.pop_back()
		if not active.has(next_f):
			active.append(next_f)

	# Сортируем комнаты по удалённости от стартового Лифтового холла (Vector2i.ZERO)
	var candidate_rooms: Array[ModularRoom] = []
	for room: ModularRoom in _placed_rooms:
		if room.category != ModularRoom.RoomCategory.ENTRY_LIFT and not room.faction_anchor_points.is_empty():
			candidate_rooms.append(room)

	candidate_rooms.sort_custom(func(a: ModularRoom, b: ModularRoom) -> bool:
		return a.occupied_cells[0].length_squared() > b.occupied_cells[0].length_squared()
	)

	# Назначаем каждой фракции (кроме игрока) максимально удалённый Якорь
	var anchor_idx: int = 0
	for faction_id: String in active:
		if faction_id == "player":
			continue
		if anchor_idx >= candidate_rooms.size():
			break
		var target_room: ModularRoom = candidate_rooms[anchor_idx]
		# Если у фракции есть своя уникальная база на этаже — сажаем её строго туда
		if faction_id == _unique_faction_id:
			for r: ModularRoom in candidate_rooms:
				if r.category == ModularRoom.RoomCategory.UNIQUE_FACTION:
					target_room = r
					break
		target_room.set_meta("assigned_faction_anchor", faction_id)
		anchor_idx += 1

	return active

func _try_spawn_single_recruit() -> bool:
	# Максимум 1 нефракционный рекрут на этаж с шансом 15–20% (18%)
	if _rng.randf() > RECRUIT_SPAWN_CHANCE:
		return false

	var hiding_rooms: Array[ModularRoom] = []
	for room: ModularRoom in _placed_rooms:
		if room.category != ModularRoom.RoomCategory.ENTRY_LIFT and not room.recruit_hide_points.is_empty():
			# Не спавним рекрута прямо в логове враждебной фракции
			if not room.has_meta("assigned_faction_anchor"):
				hiding_rooms.append(room)

	if hiding_rooms.is_empty():
		return false

	var chosen_room: ModularRoom = hiding_rooms[_rng.randi_range(0, hiding_rooms.size() - 1)]
	chosen_room.set_meta("spawn_hidden_recruit", true)
	return true
