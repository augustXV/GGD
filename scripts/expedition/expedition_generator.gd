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
var _growth_axis := Vector2i.RIGHT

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
	_growth_axis = Vector2i.RIGHT if _rng.randf() < 0.5 else Vector2i.DOWN

	# 2. Стартовый Лифтовый холл в центре сетки
	var entry_room: ModularRoom = _try_place_room(entry_room_scene, Vector2i.ZERO, 0)
	if entry_room == null:
		push_error("ExpeditionGenerator: не удалось создать стартовый Лифтовый холл!")
		return {}

	# 3. Наращиваем модули по свободным сокетам (без лишних пересозданий сцен)
	var safety_iterations: int = 0
	var max_iterations: int = 180
	var failed_streak: int = 0

	while _occupied_grid.size() < target_cells and safety_iterations < max_iterations and failed_streak < 40:
		safety_iterations += 1
		var open_sockets: Array[RoomSocket] = _collect_open_sockets()
		if open_sockets.is_empty():
			break

		var base_socket: RoomSocket = _pick_growth_socket(open_sockets)
		var candidate_scene: PackedScene = _pick_candidate_scene(target_cells - _occupied_grid.size())
		if candidate_scene == null:
			break

		if _attempt_attach_to_socket(base_socket, candidate_scene, target_cells - _occupied_grid.size()):
			failed_streak = 0
		else:
			failed_streak += 1

	# 4. Соединяем смежные встречные сокеты (кольцевые обходы и проломы 38%)
	_connect_adjacent_sockets()
	var route_stats := _describe_routes(entry_room)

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
		"route_depth": route_stats.depth,
		"route_loops": route_stats.loops,
		"route_branches": route_stats.branches,
		"rooms_count": _placed_rooms.size(),
		"scale_multiplier": snappedf(mult, 0.01),
		"unique_faction_hub": _unique_faction_id,
		"active_factions": active_factions,
		"has_recruit": spawned_recruit,
	}
	generation_completed.emit(stats)
	return stats

func _shuffle(items: Array) -> void:
	for i: int in range(items.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var item: Variant = items[i]
		items[i] = items[j]
		items[j] = item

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

func _pick_candidate_scene(remaining_cells: int) -> PackedScene:
	# Правило v19.0: максимум ОДНА крупная уникальная локация фракции на этаж
	if remaining_cells >= 4 and not _has_unique_faction_room and not _cached_unique_scenes.is_empty():
		if _placed_rooms.size() >= 3 and _rng.randf() < 0.30:
			return _cached_unique_scenes[_rng.randi_range(0, _cached_unique_scenes.size() - 1)]

	if _cached_std_scenes.is_empty():
		return null
	var ordinary: Array[PackedScene] = []
	var large: Array[PackedScene] = []
	for scene: PackedScene in _cached_std_scenes:
		if scene.resource_path.contains("2x2"):
			large.append(scene)
		else:
			ordinary.append(scene)
	var has_large := false
	for room: ModularRoom in _placed_rooms:
		if room.grid_size != Vector2i.ONE:
			has_large = true
			break
	var special: bool = _current_biome in ["BETONVOROT_BIOME", "FROST_CONDENSER_BIOME", "LIFT_SHAFT_BIOME", "SANTEKH_BIOME", "GREENHOUSE", "QUIET_DEN"]
	if remaining_cells >= 4 and not large.is_empty() and (ordinary.is_empty() or (special and not has_large and _placed_rooms.size() >= 3) or (not has_large and _rng.randf() < 0.13)):
		return large[_rng.randi_range(0, large.size() - 1)]
	if not ordinary.is_empty():
		return ordinary[_rng.randi_range(0, ordinary.size() - 1)]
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

# Prefer joining a building wing rather than growing unrelated tentacles.
func _pick_growth_socket(sockets: Array[RoomSocket]) -> RoomSocket:
	var scores: Dictionary = {}
	var candidates: Array[RoomSocket] = []
	for socket: RoomSocket in sockets:
		var center := to_local(socket.global_position + socket.get_outward_direction() * CELL_SIZE * 0.5)
		var cell := Vector2i(roundi(center.x / CELL_SIZE), roundi(center.z / CELL_SIZE))
		if _occupied_grid.has(cell):
			continue
		var neighbours := 0
		for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if _occupied_grid.has(cell + direction):
				neighbours += 1
		# Keep 2-3-cell-wide wings around an axis, but allow gaps and side rooms.
		var across := absi(cell.y if _growth_axis.x != 0 else cell.x)
		var score: float = float(neighbours) * 1.7 - maxf(0.0, float(across - 2)) * 1.2 + _rng.randf_range(0.0, 3.8)
		scores[socket] = score
		candidates.append(socket)
	if candidates.is_empty():
		return sockets[_rng.randi_range(0, sockets.size() - 1)]
	candidates.sort_custom(func(a: RoomSocket, b: RoomSocket) -> bool: return scores[a] > scores[b])
	return candidates[0]

# Classify the actual connected graph; no artificial locks or one-way exits.
func _describe_routes(entry: ModularRoom) -> Dictionary:
	var depths: Dictionary = {entry: 0}
	var pending: Array[ModularRoom] = [entry]
	var max_depth := 0
	var edges := 0
	var branches := 0
	while not pending.is_empty():
		var room: ModularRoom = pending.pop_front()
		var depth: int = depths[room]
		var neighbours: Array[ModularRoom] = []
		var exits := 0
		for socket: RoomSocket in room.get_sockets():
			if not socket.is_connected or socket.connected_to == null:
				continue
			var other := socket.connected_to.get_parent().get_parent() as ModularRoom
			if other == null:
				continue
			exits += 1
			if not neighbours.has(other):
				neighbours.append(other)
			if not depths.has(other):
				depths[other] = depth + 1
				pending.append(other)
		edges += exits
		max_depth = maxi(max_depth, depth)
		var role := "passage"
		if depth <= 1:
			role = "arrival"
		elif neighbours.size() == 1:
			role = "branch"
			branches += 1
		elif neighbours.size() >= 3:
			role = "junction"
		room.set_meta("route_depth", depth)
		room.set_meta("route_role", role)
		room.set_meta("route_label", "%02d" % (_placed_rooms.find(room) + 1))
	return {"depth": max_depth, "loops": edges / 2 - depths.size() + 1, "branches": branches}

func _attempt_attach_to_socket(target_socket: RoomSocket, candidate_scene: PackedScene, remaining_cells: int) -> bool:
	var rotations: Array[int] = [0, 1, 2, 3]
	_shuffle(rotations)

	for rot: int in rotations:
		var candidate: ModularRoom = candidate_scene.instantiate() as ModularRoom
		if candidate == null:
			continue
		add_child(candidate)
		candidate.rotation_steps = rot
		candidate.rotation.y = float(rot) * (PI * 0.5)

		var cand_sockets: Array[RoomSocket] = candidate.get_sockets()
		_shuffle(cand_sockets)

		for c_sock: RoomSocket in cand_sockets:
			if not _are_sockets_compatible(target_socket, c_sock):
				continue

			# Сдвигаем кандидата так, чтобы сокеты совпали по мировым координатам
			var offset: Vector3 = target_socket.global_position - c_sock.global_position
			candidate.global_position += offset

			# Вычисляем реально занятые клетки по мировым центрам ячеек префаба (учитывает поворот 2x1 и 2x2)
			var cells: Array[Vector2i] = candidate.compute_world_cells(CELL_SIZE)
			if cells.size() <= remaining_cells and _are_cells_free(cells):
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
	room.position = Vector3(float(origin_cell.x) * CELL_SIZE, 0.0, float(origin_cell.y) * CELL_SIZE)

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
	var shortcuts := 0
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
				var chance := BREACH_CONNECT_CHANCE if s_a.socket_type == RoomSocket.SocketType.BREACH else 0.48
				if shortcuts > 0 and _rng.randf() > chance:
					continue
				shortcuts += 1
				_link_sockets(s_a, s_b)
				break

func _setup_faction_anchors() -> Array[String]:
	# 2–5 фракций на этаж (включая игрока; минимум 1 враждебная)
	var active: Array[String] = ["player"]
	if _unique_faction_id != "" and not active.has(_unique_faction_id):
		active.append(_unique_faction_id)

	var hostile_pool: Array[String] = ["mutants", "shatuny", "betonvorot", "witnesses"]
	var quiet := _current_biome in ["RESIDENTIAL", "OCCUPIED", "SANTEKH_BIOME", "QUIET_DEN"]
	if _current_biome == "QUIET_DEN":
		active.append("skvoznyaki")
	elif _current_biome == "SANTEKH_BIOME":
		active.append("santekh")
	var neutral_pool: Array[String] = ["liquidators", "skvoznyaki", "santekh"]
	_shuffle(hostile_pool)
	_shuffle(neutral_pool)

	var has_hostile: bool = false
	for f: String in active:
		if hostile_pool.has(f):
			has_hostile = true
	if not has_hostile and (not quiet or _rng.randf() < 0.22):
		active.append(hostile_pool.pop_back())

	var extra_count: int = _rng.randi_range(1, 2)
	var combined_pool: Array[String] = neutral_pool.duplicate() if quiet else hostile_pool + neutral_pool
	_shuffle(combined_pool)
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
	var chance := 0.80 if _current_biome == "OCCUPIED" else (0.40 if _current_biome in ["RESIDENTIAL", "ABANDONED"] else RECRUIT_SPAWN_CHANCE)
	if _rng.randf() > chance:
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
