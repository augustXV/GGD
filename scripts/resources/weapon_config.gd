class_name WeaponConfig
extends Resource

@export_group("Здоровье игрока")
@export var max_hp: int = 100

@export_group("Стрельба")
@export var shot_damage: int = 35
@export var fire_range: float = 18.0
@export var fire_cooldown: float = 0.35

@export_group("Ближний бой")
@export var melee_damage: int = 20
@export var melee_range: float = 1.7
@export var melee_cooldown: float = 0.6
