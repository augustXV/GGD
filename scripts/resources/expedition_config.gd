class_name ExpeditionConfig
extends Resource

@export_group("Геометрия сектора")
@export var room_size: float = 12.0
@export var doorway_width: float = 3.0
@export var wall_height: float = 2.6
@export var sector_offset: Vector3 = Vector3(220.0, 0.0, 220.0)

@export_group("Профили вылазок")
@export var shallow_min_rooms: int = 5
@export var shallow_max_rooms: int = 7
@export var shallow_fuel_cost: int = 2
@export var shallow_danger: int = 1
@export var shallow_background: int = 20
@export var deep_min_rooms: int = 8
@export var deep_max_rooms: int = 11
@export var deep_fuel_cost: int = 4
@export var deep_danger: int = 3
@export var deep_background: int = 45
@export var secret_min_rooms: int = 4
@export var secret_max_rooms: int = 5
@export var secret_parts_cost: int = 3
@export var secret_danger: int = 2
@export var secret_background: int = 70

@export_group("Веса типов комнат")
@export var weight_empty: float = 20.0
@export var weight_loot: float = 24.0
@export var weight_danger: float = 20.0
@export var weight_anomaly: float = 12.0
@export var weight_secret_vent: float = 6.0
@export var weight_tech: float = 10.0
@export var weight_barricade: float = 8.0

@export_group("Лут")
@export var loot_common: Dictionary = {"food": 2, "fuel": 1, "parts": 2, "ammo": 1}
@export var loot_rare: Dictionary = {"food": 1, "fuel": 2, "meds": 1, "ammo": 2, "parts": 2}
@export var loot_secret: Dictionary = {"food": 1, "fuel": 2, "meds": 2, "ammo": 3, "parts": 3}
@export var story_find_reward: Dictionary = {"meds": 2, "parts": 2}

@export_group("Угроза")
@export var enemies_per_danger_room: int = 1
@export var max_enemies: int = 14
@export var siren_extra_enemies: int = 2
@export var samosbor_extra_enemies: int = 3
@export var background_hp_per_sec: float = 0.4
@export var samosbor_hp_per_sec: float = 3.0
@export var anomaly_hp_per_sec: float = 2.0

@export_group("Кластеры")
@export var cluster_min: int = 3
@export var cluster_max: int = 5
@export var passage_width: float = 3.0
@export var weight_section: float = 30.0
@export var weight_hangar: float = 20.0
@export var weight_tech_cluster: float = 20.0
@export var weight_anomaly_cluster: float = 15.0

@export_group("Тактика комнат")
@export var tech_light_parts_cost: int = 1
@export var barricade_parts_cost: int = 2
@export var barricade_breach_time: float = 4.0
@export var barricade_noise_radius: float = 24.0
@export var shot_noise_radius: float = 18.0
@export var mold_slow_mult: float = 0.5
@export var mold_contamination_per_sec: float = 4.0
@export var mold_loot: Dictionary = {"meds": 2, "ammo": 2}
@export var barricade_loot: Dictionary = {"parts": 3, "ammo": 2, "meds": 1}
@export var player_contamination_hp_threshold: int = 70
@export var player_contamination_hp_per_sec: float = 1.0

@export var standard_room_paths: Array[String] = []

@export var unique_room_paths: Array[String] = []

@export var recruit_data_pool: Array[String] = []

@export var entry_room_path: String = "res://scenes/expedition/rooms/room_entry_lift.tscn"

@export var nina_data_path: String = "res://data/residents/zolotova_nina.tres"

@export var base_target_cells: int = 28
@export var size_variance: float = 0.25
