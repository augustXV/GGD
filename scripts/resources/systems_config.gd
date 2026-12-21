class_name SystemsConfig
extends Resource

@export_group("Износ систем (% в секунду)")
@export var power_decay_per_sec: float = 0.15
@export var ventilation_decay_per_sec: float = 0.1
@export var pipes_decay_per_sec: float = 0.08

@export_group("Ремонт")
@export var repair_cost_parts: int = 2
@export var repair_amount: float = 45.0

@export_group("Эффекты отказов на жильцов (в секунду)")
@export var no_power_sanity_per_sec: float = 0.8
@export var no_vent_contamination_per_sec: float = 1.0
@export var broken_pipes_hunger_per_sec: float = 0.5
