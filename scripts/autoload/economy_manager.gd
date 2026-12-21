extends Node

signal resources_changed(resources: Dictionary)
signal status_message(text: String)

const RESOURCE_NAMES := {
	"food": "Пайки",
	"fuel": "Топливо",
	"parts": "Детали",
	"meds": "Химия",
	"ammo": "Патроны",
}

var _resources: Dictionary = {
	"food": 8,
	"fuel": 8,
	"parts": 10,
	"meds": 3,
	"ammo": 6,
}
var base_storage_cap: int = 30
var storage_bonus: int = 0

func load_from_config(cfg: EconomyConfig) -> void:
	if cfg == null:
		return
	_resources = {
		"food": cfg.start_food,
		"fuel": cfg.start_fuel,
		"parts": cfg.start_parts,
		"meds": cfg.start_meds,
		"ammo": cfg.start_ammo,
	}
	base_storage_cap = cfg.base_storage_cap
	storage_bonus = 0
	resources_changed.emit(_resources.duplicate())

func get_storage_cap() -> int:
	return base_storage_cap + storage_bonus

func add_storage_bonus(amount: int) -> void:
	storage_bonus += amount
	resources_changed.emit(_resources.duplicate())

func get_all() -> Dictionary:
	return _resources.duplicate()

func get_amount(res_id: String) -> int:
	return int(_resources.get(res_id, 0))

func has_resources(cost: Dictionary) -> bool:
	for res_id: String in cost.keys():
		if get_amount(res_id) < int(cost[res_id]):
			return false
	return true

func add_resource(res_id: String, amount: int) -> void:
	if not _resources.has(res_id) or amount == 0:
		return
	_resources[res_id] = clampi(get_amount(res_id) + amount, 0, get_storage_cap())
	resources_changed.emit(_resources.duplicate())

func add_bundle(bundle: Dictionary) -> void:
	for res_id: String in bundle.keys():
		if _resources.has(res_id):
			_resources[res_id] = clampi(get_amount(res_id) + int(bundle[res_id]), 0, get_storage_cap())
	resources_changed.emit(_resources.duplicate())

func try_spend(cost: Dictionary) -> bool:
	if not has_resources(cost):
		return false
	for res_id: String in cost.keys():
		_resources[res_id] = maxi(0, get_amount(res_id) - int(cost[res_id]))
	resources_changed.emit(_resources.duplicate())
	return true

func format_bundle(bundle: Dictionary) -> String:
	var parts: PackedStringArray = []
	for res_id: String in bundle.keys():
		var label: String = str(RESOURCE_NAMES.get(res_id, res_id))
		parts.append("%s: %d" % [label, int(bundle[res_id])])
	return ", ".join(parts)
