class_name SystemPanel
extends InteractableBase

const SYSTEMS_CONFIG_PATH := "res://data/default_systems_config.tres"

@export var system_id: String = "power"
@export var target_floor: BuildingFloor
@export var systems_config: SystemsConfig

func _ready() -> void:
	add_to_group("system_panels")
	assert(target_floor != null, "Не назначен target_floor в SystemPanel!")
	if systems_config == null:
		systems_config = load(SYSTEMS_CONFIG_PATH) as SystemsConfig
	target_floor.system_changed.connect(_on_floor_system_changed)

func get_prompt_text() -> String:
	var system_name: String = str(BuildingFloor.SYSTEM_NAMES.get(system_id, system_id))
	var value: float = target_floor.get_system_value(system_id)
	if value >= 100.0:
		return "%s: %s исправна (%.0f%%)" % [display_name, system_name, value]
	return "[SPACE] Починить %s (%.0f%%) за %d Дет." % [system_name, value, systems_config.repair_cost_parts]

func interact(_actor: Node3D) -> void:
	if target_floor.get_system_value(system_id) >= 100.0:
		EconomyManager.status_message.emit("Система исправна, ремонт не требуется.")
		return
	if EconomyManager.try_spend({"parts": systems_config.repair_cost_parts}):
		target_floor.repair_system(system_id, systems_config.repair_amount)
		EconomyManager.status_message.emit("%s отремонтирована (%.0f%%)" % [
			str(BuildingFloor.SYSTEM_NAMES.get(system_id, system_id)),
			target_floor.get_system_value(system_id)
		])
	else:
		EconomyManager.status_message.emit("Нужно %d Деталей для ремонта!" % systems_config.repair_cost_parts)

func sabotage(amount: float) -> void:
	target_floor.damage_system(system_id, amount)
	_notify_prompt_updated()

func _on_floor_system_changed(changed_id: String, _value: float) -> void:
	if changed_id == system_id:
		_notify_prompt_updated()
