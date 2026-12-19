class_name ResidentData
extends Resource

@export var resident_name: String = "Семёныч"
@export var role_title: String = "Слесарь 402-го блока"
@export_range(0, 100) var start_hunger: int = 80
@export_range(0, 100) var start_sanity: int = 75
@export_range(0, 100) var start_contamination: int = 10
@export var default_dialogue_id: String = "semyonich_intro"
