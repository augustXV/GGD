class_name ResidentData
extends Resource

@export var resident_name: String = "Семёныч"
@export var role_title: String = "Слесарь этажа"
@export var is_warden: bool = false
@export_enum("none", "mechanic", "electric") var field_skill: String = "none"
@export var work_specialty: String = "none" # "farm", "workshop", "medbay", "guard", "accounting", "none"
@export var work_efficiency_mult: float = 1.0

@export_range(0, 100) var start_hunger: int = 80
@export_range(0, 100) var start_sanity: int = 75
@export_range(0, 100) var start_contamination: int = 10
@export var default_dialogue_id: String = ""

@export_group("Пассивные черты")
@export var hunger_decay_mult: float = 1.0
@export var darkness_sanity_mult: float = 1.0
@export var sanity_aura_per_tick: int = 0
@export var aura_radius: float = 6.0
@export var contamination_per_tick: int = 0

@export_group("Параметры вылазок и отряда")
@export var raid_max_hp: float = 100.0
@export var raid_speed_mult: float = 1.0
@export var raid_damage_mult: float = 1.0
@export var raid_spread_deg: float = 4.0
@export var raid_noise_mult: float = 1.0
@export var raid_hack_speed_mult: float = 1.0
@export var raid_anomaly_resist: float = 0.0
@export var raid_loot_bonus: float = 0.0
@export var raid_aggro_mult: float = 1.0
@export var raid_stress_prone: bool = false
@export var ignore_fused_mines: bool = false
@export var ignore_noise_traps: bool = false
@export var can_carry_heavy: bool = true
@export var min_stress: float = 0.0
@export var sanity_cap: float = 100.0
@export var requires_solo_room: bool = false
@export var days_on_floor: int = 1
@export var roster_category: String = "base"
@export var paired_with: String = ""
@export var quest_required: String = ""
@export var spawn_location: String = "base"
