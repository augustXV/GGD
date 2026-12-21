class_name ResidentData
extends Resource

@export var resident_name: String = "Семёныч"
@export var role_title: String = "Слесарь 402-го блока"
@export_range(0, 100) var start_hunger: int = 80
@export_range(0, 100) var start_sanity: int = 75
@export_range(0, 100) var start_contamination: int = 10
@export var default_dialogue_id: String = "semyonich_intro"

@export_group("Пассивные черты")
@export var hunger_decay_mult: float = 1.0
@export var darkness_sanity_mult: float = 1.0
@export var sanity_aura_per_tick: int = 0
@export var aura_radius: float = 6.0
@export var contamination_per_tick: int = 0
