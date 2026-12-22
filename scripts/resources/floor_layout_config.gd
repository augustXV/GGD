class_name FloorLayoutConfig
extends Resource

@export_group("Роли квартир (сумма = число квартир)")
@export var tech_rooms: int = 1
@export var occupied_rooms: int = 6
@export var rubble_rooms: int = 3

@export_group("Заселение")
@export var residents_min: int = 1
@export var residents_max: int = 3
@export var resident_pool: Array[Resource] = []

@export_group("Завалы")
@export var rubble_cost_min: int = 1
@export var rubble_cost_max: int = 2
@export var vent_in_rubble: int = 1

@export_group("Простор (резервные койки)")
@export var spacious_sanity_per_tick: int = 1

@export_group("Спавн из лестничного завала (Самосбор)")
@export var stair_spawn_interval: float = 8.0
@export var stair_spawn_count: int = 2
@export var stair_spawn_max: int = 6
