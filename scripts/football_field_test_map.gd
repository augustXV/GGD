@tool
class_name FootballFieldTestMap
extends Node3D

## Тестовый макет этажа вылазки увеличенного масштаба (клетка 42x42 м — в 3 раза больше предыдущего).
## Свободно вмещает отряд из 3 человек, укрытия, перегородки и манёвры между 2–5 фракциями.

const CELL_SIZE: float = 42.0
const WALL_HEIGHT: float = 3.6
const WALL_THICK: float = 0.6
const DOOR_WIDTH: float = 3.6
const BREACH_WIDTH: float = 5.2

@export var rebuild_in_editor: bool = false:
	set(value):
		if value:
			_build_map()
		rebuild_in_editor = false

var _nav_region: NavigationRegion3D
var _geometry_root: Node3D
var _occupied_cells: Dictionary = {} # Vector2i -> String (room_id)
var _rooms: Array[Dictionary] = []

# Материалы для наглядного зонирования в тесте
var _mat_floor_neutral: StandardMaterial3D
var _mat_floor_atrium: StandardMaterial3D
var _mat_floor_shatuny: StandardMaterial3D
var _mat_floor_tech: StandardMaterial3D
var _mat_wall: StandardMaterial3D
var _mat_pillar: StandardMaterial3D

func _ready() -> void:
	_build_map()

func _build_map() -> void:
	for child: Node in get_children():
		child.queue_free()

	_occupied_cells.clear()
	_rooms.clear()
	_init_materials()

	_nav_region = NavigationRegion3D.new()
	_nav_region.name = "NavigationRegion3D"
	add_child(_nav_region)

	_geometry_root = Node3D.new()
	_geometry_root.name = "LevelGeometry"
	_nav_region.add_child(_geometry_root)

	# --- 1. РЕГИСТРАЦИЯ ВСЕХ МОДУЛЕЙ КАРТЫ (Сетка 7x6 клеток по 42x42 м, 36 активных клеток) ---
	# Ряд Z = 0 (Северное крыло: Ликвидаторы + Пневмопочта)
	_add_room("west_cluster", "Западный кластер (Тайник)", Vector2i(1, 0), Vector2i(1, 1), _mat_floor_neutral)
	_add_room("nw_gallery", "Северо-Зап. галерея (ЯКОРЬ: Ликвидаторы)", Vector2i(2, 0), Vector2i(2, 1), _mat_floor_neutral)
	_add_room("pneumo_node", "Тех. узел (Пневмопочта сектора)", Vector2i(4, 0), Vector2i(1, 1), _mat_floor_tech)
	_add_room("north_apt", "Северная квартира (Сросшийся в стене)", Vector2i(5, 0), Vector2i(1, 1), _mat_floor_neutral)

	# Ряды Z = 1..2 (Центральные атриумы и западный обход)
	_add_room("west_bypass_apt", "Квартиры обхода", Vector2i(0, 1), Vector2i(1, 1), _mat_floor_neutral)
	_add_room("west_vent", "Западный лаз (Вент. обход)", Vector2i(0, 2), Vector2i(1, 1), _mat_floor_tech)
	_add_room("central_atrium", "Центральный атриум (2x2 — Главный холл)", Vector2i(1, 1), Vector2i(2, 2), _mat_floor_atrium)
	_add_room("east_atrium", "Восточный атриум (2x2 — Нейтральный зал)", Vector2i(4, 1), Vector2i(2, 2), _mat_floor_atrium)

	# Ряды Z = 3..4 (Стартовый лифтовый холл + Южная галерея мутантов)
	_add_room("lift_hall", "ЛИФТОВЫЙ ХОЛЛ (Старт / Эвакуация)", Vector2i(0, 3), Vector2i(1, 2), _mat_floor_tech)
	_add_room("apt_hallway", "Прихожая квартир (Тёмный тамбур)", Vector2i(1, 3), Vector2i(1, 1), _mat_floor_neutral)
	_add_room("south_gallery", "Южная галерея (ЯКОРЬ: Мутанты / Ламповик)", Vector2i(2, 3), Vector2i(2, 1), _mat_floor_tech)
	_add_room("east_tech", "Тех. коридор (Слизневик)", Vector2i(4, 3), Vector2i(1, 1), _mat_floor_tech)

	# Ряды Z = 4..5 (Юго-Западные квартиры + База «Малинник» Шатунов)
	_add_room("sw_apts", "Юго-Западные квартиры (Ловушки / Шанс рекрута)", Vector2i(1, 4), Vector2i(2, 1), _mat_floor_neutral)
	_add_room("malinnik_camp", "«МАЛИННИК» ШАТУНОВ (2x2 — Уникальная база)", Vector2i(3, 4), Vector2i(2, 2), _mat_floor_shatuny)

	# --- 2. ГЕНЕРАЦИЯ ПОЛОВ И НАРУЖНЫХ / МЕЖКОМНАТНЫХ СТЕН ---
	var connections: Dictionary = {
		_pair("west_cluster", "nw_gallery"): "door",
		_pair("nw_gallery", "pneumo_node"): "door",
		_pair("pneumo_node", "north_apt"): "breach",
		_pair("nw_gallery", "central_atrium"): "arch",
		_pair("north_apt", "east_atrium"): "door",
		_pair("west_bypass_apt", "central_atrium"): "arch",
		_pair("west_bypass_apt", "west_vent"): "breach",
		_pair("west_vent", "lift_hall"): "door",
		_pair("central_atrium", "east_atrium"): "arch",
		_pair("central_atrium", "apt_hallway"): "door",
		_pair("east_atrium", "east_tech"): "door",
		_pair("lift_hall", "apt_hallway"): "door",
		_pair("apt_hallway", "south_gallery"): "door",
		_pair("apt_hallway", "sw_apts"): "breach",
		_pair("south_gallery", "east_tech"): "door",
		_pair("south_gallery", "malinnik_camp"): "door",
		_pair("east_tech", "malinnik_camp"): "door",
		_pair("sw_apts", "malinnik_camp"): "breach",
	}

	_build_rooms_and_walls(connections)
	_build_interior_details()

	# --- 3. ЗАПЕКАНИЕ НАВИГАЦИИ ---
	if not Engine.is_editor_hint():
		var nav_mesh := NavigationMesh.new()
		nav_mesh.agent_radius = 0.5
		nav_mesh.agent_height = 2.0
		nav_mesh.cell_size = 0.35
		_nav_region.navigation_mesh = nav_mesh
		_nav_region.bake_navigation_mesh(false)

func _init_materials() -> void:
	_mat_floor_neutral = _make_mat(Color(0.22, 0.23, 0.25))
	_mat_floor_atrium = _make_mat(Color(0.26, 0.28, 0.30))
	_mat_floor_shatuny = _make_mat(Color(0.32, 0.20, 0.18))
	_mat_floor_tech = _make_mat(Color(0.18, 0.24, 0.26))
	_mat_wall = _make_mat(Color(0.36, 0.37, 0.39))
	_mat_pillar = _make_mat(Color(0.28, 0.29, 0.31))

func _make_mat(col: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.85
	return mat

func _add_room(id: String, title: String, grid_pos: Vector2i, grid_size: Vector2i, mat: StandardMaterial3D) -> void:
	_rooms.append({
		"id": id,
		"title": title,
		"pos": grid_pos,
		"size": grid_size,
		"mat": mat,
	})
	for x: int in range(grid_pos.x, grid_pos.x + grid_size.x):
		for z: int in range(grid_pos.y, grid_pos.y + grid_size.y):
			_occupied_cells[Vector2i(x, z)] = id

func _pair(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a

func _build_rooms_and_walls(connections: Dictionary) -> void:
	var processed_edges: Dictionary = {}

	for room: Dictionary in _rooms:
		var id: String = room["id"]
		var g_pos: Vector2i = room["pos"]
		var g_size: Vector2i = room["size"]
		var mat: StandardMaterial3D = room["mat"]

		# Пол комнаты
		var world_w: float = float(g_size.x) * CELL_SIZE
		var world_d: float = float(g_size.y) * CELL_SIZE
		var center_x: float = (float(g_pos.x) + float(g_size.x) * 0.5) * CELL_SIZE
		var center_z: float = (float(g_pos.y) + float(g_size.y) * 0.5) * CELL_SIZE

		_spawn_box(
			Vector3(center_x, -0.25, center_z),
			Vector3(world_w, 0.5, world_d),
			mat,
			id + "_Floor"
		)

		# Табличка с названием комнаты над центром (увеличена под масштаб 3x)
		var label := Label3D.new()
		label.text = "%s\n(%dx%d м)" % [room["title"], int(world_w), int(world_d)]
		label.font_size = 140
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = Vector3(center_x, 5.5, center_z)
		_geometry_root.add_child(label)

		# Проверка периметра каждой клетки комнаты
		for x: int in range(g_pos.x, g_pos.x + g_size.x):
			for z: int in range(g_pos.y, g_pos.y + g_size.y):
				var cell := Vector2i(x, z)
				var dirs: Array[Vector2i] = [
					Vector2i(0, -1), # Север
					Vector2i(0, 1),  # Юг
					Vector2i(-1, 0), # Запад
					Vector2i(1, 0),  # Восток
				]
				for dir: Vector2i in dirs:
					var neighbor: Vector2i = cell + dir
					var neighbor_id: String = _occupied_cells.get(neighbor, "")
					if neighbor_id == id:
						continue

					var edge_key := "%d,%d->%d,%d" % [
						mini(cell.x, neighbor.x), mini(cell.y, neighbor.y),
						maxi(cell.x, neighbor.x), maxi(cell.y, neighbor.y)
					]
					if processed_edges.has(edge_key):
						continue
					processed_edges[edge_key] = true

					var conn_type: String = "solid"
					if neighbor_id != "":
						conn_type = connections.get(_pair(id, neighbor_id), "solid")

					_build_cell_edge(cell, dir, conn_type)

func _build_cell_edge(cell: Vector2i, dir: Vector2i, conn_type: String) -> void:
	var base_x: float = (float(cell.x) + 0.5) * CELL_SIZE
	var base_z: float = (float(cell.y) + 0.5) * CELL_SIZE
	var wall_pos := Vector3(
		base_x + float(dir.x) * CELL_SIZE * 0.5,
		WALL_HEIGHT * 0.5,
		base_z + float(dir.y) * CELL_SIZE * 0.5
	)
	var is_horizontal: bool = (dir.y != 0)

	if conn_type == "solid":
		var size := Vector3(CELL_SIZE, WALL_HEIGHT, WALL_THICK) if is_horizontal else Vector3(WALL_THICK, WALL_HEIGHT, CELL_SIZE)
		_spawn_box(wall_pos, size, _mat_wall, "Wall_Solid")
		return

	var opening_w: float = DOOR_WIDTH
	if conn_type == "breach":
		opening_w = BREACH_WIDTH
	elif conn_type == "arch":
		opening_w = 10.0

	var side_len: float = (CELL_SIZE - opening_w) * 0.5
	var offset: float = (opening_w + side_len) * 0.5

	if is_horizontal:
		_spawn_box(wall_pos + Vector3(-offset, 0, 0), Vector3(side_len, WALL_HEIGHT, WALL_THICK), _mat_wall, "Wall_SegL")
		_spawn_box(wall_pos + Vector3(offset, 0, 0), Vector3(side_len, WALL_HEIGHT, WALL_THICK), _mat_wall, "Wall_SegR")
		if conn_type == "door":
			_spawn_box(Vector3(wall_pos.x, WALL_HEIGHT - 0.4, wall_pos.z), Vector3(opening_w, 0.8, WALL_THICK), _mat_wall, "Door_Lintel")
	else:
		_spawn_box(wall_pos + Vector3(0, 0, -offset), Vector3(WALL_THICK, WALL_HEIGHT, side_len), _mat_wall, "Wall_SegT")
		_spawn_box(wall_pos + Vector3(0, 0, offset), Vector3(WALL_THICK, WALL_HEIGHT, side_len), _mat_wall, "Wall_SegB")
		if conn_type == "door":
			_spawn_box(Vector3(wall_pos.x, WALL_HEIGHT - 0.4, wall_pos.z), Vector3(WALL_THICK, 0.8, opening_w), _mat_wall, "Door_Lintel")

func _build_interior_details() -> void:
	# Колонны в Центральном и Восточном атриумах (увеличены в 3 раза: X/Z * 3)
	var pillar_coords: Array[Vector2] = [
		Vector2(63.0, 63.0), Vector2(105.0, 63.0),
		Vector2(63.0, 105.0), Vector2(105.0, 105.0),
		Vector2(189.0, 63.0), Vector2(231.0, 63.0),
		Vector2(189.0, 105.0), Vector2(231.0, 105.0),
	]
	for p: Vector2 in pillar_coords:
		_spawn_box(Vector3(p.x, WALL_HEIGHT * 0.5, p.y), Vector3(2.4, WALL_HEIGHT, 2.4), _mat_pillar, "AtriumPillar")

	# Топливный бак в центре «Малинника» Шатунов (центр X=168, Z=210)
	var mat_barrel := _make_mat(Color(0.85, 0.25, 0.15))
	_spawn_box(Vector3(168.0, 1.2, 210.0), Vector3(2.8, 2.4, 2.8), mat_barrel, "Shatuny_FuelTank_Marker")

	# Внутренние перегородки в Юго-Западных квартирах
	_spawn_box(Vector3(63.0, WALL_HEIGHT * 0.5, 183.0), Vector3(0.5, WALL_HEIGHT, 24.0), _mat_wall, "AptDivider_SW")
	_spawn_box(Vector3(105.0, WALL_HEIGHT * 0.5, 195.0), Vector3(0.5, WALL_HEIGHT, 24.0), _mat_wall, "AptDivider_SW2")

	# Дежурный свет в узлах (увеличен радиус под масштаб 42x42 м)
	var light_points: Array[Vector3] = [
		Vector3(21.0, 4.0, 147.0),   # Лифтовый холл
		Vector3(84.0, 4.5, 84.0),    # Центральный атриум
		Vector3(210.0, 4.5, 84.0),   # Восточный атриум
		Vector3(126.0, 4.0, 21.0),   # Северо-Западная галерея
		Vector3(126.0, 4.0, 147.0),  # Южная галерея
		Vector3(168.0, 4.5, 210.0),  # Малинник Шатунов
	]
	for lp: Vector3 in light_points:
		var light := OmniLight3D.new()
		light.position = lp
		light.omni_range = 48.0
		light.light_energy = 1.8
		light.light_color = Color(0.95, 0.9, 0.8)
		_geometry_root.add_child(light)

func _spawn_box(pos: Vector3, size: Vector3, mat: StandardMaterial3D, node_name: String) -> void:
	var box := CSGBox3D.new()
	box.name = node_name
	box.size = size
	box.position = pos
	box.material = mat
	box.use_collision = true
	_geometry_root.add_child(box)
