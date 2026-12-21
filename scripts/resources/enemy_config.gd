class_name EnemyConfig
extends Resource

@export_group("Базовые параметры")
@export var max_hp: int = 70
@export var move_speed: float = 3.2

@export_group("Атаки")
@export var door_damage: int = 12
@export var target_damage: int = 12
@export var attack_interval: float = 1.2
@export var attack_range: float = 1.5

@export_group("Поведение")
@export var chase_radius: float = 9.0
@export var repath_interval: float = 0.5
@export var resident_sanity_damage: int = 10
@export var resident_contamination_damage: int = 8

@export_group("Спавн в Серой зоне")
@export var spawn_interval: float = 25.0
@export var max_alive: int = 2
@export var initial_spawn_delay: float = 10.0

@export_group("Свет и шум")
@export var lit_room_slow_mult: float = 0.5
@export var flashlight_slow_mult: float = 0.35
@export var flashlight_blind_duration: float = 1.5
@export var flashlight_cone_cos: float = 0.86
@export var noise_alert_duration: float = 6.0
