class_name ModularRoom
extends Node3D

## Базовый контроллер модульной комнаты этажа вылазки (шаг сетки CELL_SIZE = 42.0 м).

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
## Если category == UNIQUE_FACTION, указывает ID фракции-владельца ("betonvorot", "shatuny", "santekh", "liquidator", "party")
@export var unique_faction_id: String = ""

## Маркеры точек спавна внутри префаба
@export var faction_anchor_points: Array[Marker3D] = []
@export var recruit_hide_points: Array[Marker3D] = []
@export var trap_spawn_points: Array[Marker3D] = []
@export var loot_spawn_points: Array[Marker3D] = []

var occupied_cells: Array[Vector2i] = []
var rotation_steps: int = 0 # 0 = 0°, 1 = 90°, 2 = 180°, 3 = 270°

func get_sockets() -> Array[RoomSocket]:
	var result: Array[RoomSocket] = []
	for child: Node in find_children("*", "RoomSocket", true, false):
		var sock: RoomSocket = child as RoomSocket
		if sock != null:
			result.append(sock)
	return result

func get_rotated_grid_size(rot_steps: int) -> Vector2i:
	if rot_steps % 2 == 1:
		return Vector2i(grid_size.y, grid_size.x)
	return grid_size

func finalize_sockets() -> void:
	for sock: RoomSocket in get_sockets():
		if not sock.is_connected:
			sock.seal_socket()
