class_name CycleConfig
extends Resource

@export_group("Длительности фаз (сек)")
@export var day_duration: float = 180.0
@export var siren_duration: float = 12.0
@export var samosbor_duration: float = 45.0

@export_group("Суточный расход")
@export var daily_food_per_resident: int = 1
@export var daily_fuel_cost: int = 1
@export var starvation_sanity_penalty: int = 15
@export var cold_sanity_penalty: int = 10

@export_group("Кризисы жильцов")
@export var contamination_transform_threshold: int = 100
@export var sanity_panic_threshold: int = 15
@export var panic_recover_threshold: int = 30
@export var panic_sabotage_power_damage: int = 40
@export var panic_sabotage_cooldown: float = 12.0

@export_group("Пассивные эффекты")
@export var hunger_decay_per_day: int = 20
@export var grey_zone_contamination_per_sec: float = 0.4
@export var no_light_contamination_per_sec: float = 0.6
@export var starving_sanity_per_sec: float = 0.5
