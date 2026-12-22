class_name ApartmentConfig
extends Resource

@export_group("Стоимости постройки")
@export var build_costs: Dictionary = {
	"housing": {"parts": 4, "fuel": 1},
	"farm": {"parts": 3, "fuel": 2},
	"workshop": {"parts": 5},
	"medbay": {"parts": 4, "fuel": 1},
	"storage": {"parts": 6},
}
@export var type_names: Dictionary = {
	"housing": "Жилая ячейка (койки)",
	"farm": "Грибная ферма",
	"workshop": "Мастерская / верстак",
	"medbay": "Медпункт / химблок",
	"storage": "Склад / укреплённый пост",
	"occupied": "Заселённая квартира",
	"rubble": "Заваленная квартира",
}

@export_group("Жильё")
@export var housing_sanity_per_tick: int = 2
@export var housing_hunger_mult: float = 0.6
@export var housing_rest_sanity_threshold: int = 50

@export_group("Рецепты производства")
@export var farm_input: Dictionary = {"fuel": 1}
@export var farm_output: Dictionary = {"food": 3}
@export var workshop_parts_input: Dictionary = {"fuel": 1}
@export var workshop_parts_output: Dictionary = {"parts": 2}
@export var workshop_ammo_input: Dictionary = {"parts": 1}
@export var workshop_ammo_output: Dictionary = {"ammo": 2}
@export var medbay_input: Dictionary = {"fuel": 1}
@export var medbay_output: Dictionary = {"meds": 1}
@export var medbay_cleanse_amount: int = 25
@export var medbay_cleanse_cooldown: float = 10.0

@export_group("Склад / укреплённый пост")
@export var storage_cap_bonus: int = 15
@export var post_door_hp_bonus: int = 50

@export_group("Мусоропровод")
@export var chute_max_hp: int = 5
@export var chute_find_chance: float = 0.35
@export var chute_parts_reward: int = 1
@export var chute_repair_cost: int = 2
@export var chute_broken_contamination_per_sec: float = 0.8
