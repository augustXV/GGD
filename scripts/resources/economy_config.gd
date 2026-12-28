class_name EconomyConfig
extends Resource

@export_group("Стартовые ресурсы (5 базовых)")
@export var start_food: int = 8
@export var start_fuel: int = 8
@export var start_parts: int = 10
@export var start_meds: int = 3
@export var start_ammo: int = 6

@export_group("Хранение")
@export var base_storage_cap: int = 30
@export_range(4, 200, 4) var start_quota_target: int = 24

@export var quota_cycle_day: int = 3
@export var quota_success_reward: Dictionary = {"food": 3, "fuel": 2}
@export var quota_failure_sanity_per_cycle: int = 3
@export var quota_failure_sanity_cap: int = 9
