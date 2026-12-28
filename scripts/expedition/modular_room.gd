class_name ModularRoom
extends Node3D

## Базовый контроллер модульной комнаты этажа вылазки (шаг сетки CELL_SIZE = 42.0 м).
## Локальный ноль (0, 0, 0) сцены соответствует центру базовой клетки (0, 0).

enum RoomCategory {
	ENTRY_LIFT,      ## Стартовый Лифтовый холл с мусоропроводом
	GALLERY,         ## Связующая галерея / коридор с колоннами
	ATRIUM,          ## Нейтральный крупный зал 2x2 (84x84 м)
	APARTMENTS,      ## Жилые квартиры с проломами и шкафами
	TECH_NODE,       ## Бойлерная, щитовая, узел пневмопочты сектора
	UNIQUE_FACTION,  ## Крупная уникальная база фракции (макс. 1 на весь этаж!)
}

@export var room_id: String = "room_generic"
@export var category: RoomCategory = RoomCategory.APARTMENTS
## Размер префаба в клетках сетки (например, (1, 1), (2, 1), (2, 2))
@export var grid_size: Vector2i = Vector2i(1, 1)
## Привязка к биомам (пустой массив = подходит для любого биома)
@export var allowed_biomes: Array[String] = []
## Если category == UNIQUE_FACTION, ID фракции ("betonvorot", "shatuny", "santekh", "liquidator", "party")
@export var unique_faction_id: String = ""

## Маркеры точек спавна внутри префаба
@export var faction_anchor_points: Array[Marker3D] = []
@export var recruit_hide_points: Array[Marker3D] = []
@export var trap_spawn_points: Array[Marker3D] = []
@export var loot_spawn_points: Array[Marker3D] = []

var occupied_cells: Array[Vector2i] = []
var rotation_steps: int = 0 # 0 = 0°, 1 = 90°, 2 = 180°, 3 = 270°
var is_lit: bool = false

func set_lit(lit: bool) -> void:
	is_lit = lit
	for child: Node in find_children("*", "OmniLight3D", true, false):
		var light: OmniLight3D = child as OmniLight3D
		if light != null:
			light.visible = true
			light.light_energy = 2.4 if lit else 1.2

func get_sockets() -> Array[RoomSocket]:
	var result: Array[RoomSocket] = []
	var scope := get_node_or_null("Sockets")
	# Authored sockets are grouped separately from thousands of interior nodes.
	for child: Node in (scope if scope != null else self).find_children("*", "RoomSocket", true, false):
		var sock: RoomSocket = child as RoomSocket
		if sock != null:
			result.append(sock)
	return result

func compute_world_cells(cell_size: float) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for lx: int in range(grid_size.x):
		for lz: int in range(grid_size.y):
			var local_center := Vector3(float(lx) * cell_size, 0.0, float(lz) * cell_size)
			var world_center: Vector3 = transform * local_center
			cells.append(Vector2i(
				roundi(world_center.x / cell_size),
				roundi(world_center.z / cell_size)
			))
	return cells

func get_center_cell() -> Vector2:
	if occupied_cells.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for cell: Vector2i in occupied_cells:
		sum += Vector2(float(cell.x), float(cell.y))
	return sum / float(occupied_cells.size())

func finalize_sockets() -> void:
	for sock: RoomSocket in get_sockets():
		if not sock.is_connected:
			sock.seal_socket()
