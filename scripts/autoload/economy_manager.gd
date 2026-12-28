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
const MODULE_LABELS := {"mounting_kit": "Монтажный комплект", "filter": "Фильтрующий блок", "motor": "Электродвигатель", "seed_box": "Контейнер мицелия", "medical_kit": "Стерильный модуль"}
var module_stock: Dictionary = {}
var accounting_bonus: int = 0
var base_storage_cap: int = 30
var storage_bonus: int = 0
var quota_target: int = 24
var quota_progress: int = 0
var quota_cycle_day: int = 3
var quota_failures: int = 0
var quota_active: bool = true
var _quota_config: EconomyConfig = preload("res://data/default_economy_config.tres")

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
	module_stock.clear()
	accounting_bonus = 0
	_quota_config = cfg
	quota_cycle_day = cfg.quota_cycle_day
	quota_target = cfg.start_quota_target
	quota_progress = 0
	quota_failures = 0
	quota_active = true
	resources_changed.emit(_resources.duplicate())

func has_module(module_id: String) -> bool:
	return int(module_stock.get(module_id, 0)) > 0

func add_module(module_id: String) -> void:
	if MODULE_LABELS.has(module_id):
		module_stock[module_id] = int(module_stock.get(module_id, 0)) + 1
		resources_changed.emit(_resources.duplicate())

func spend_module(module_id: String) -> bool:
	if not has_module(module_id):
		return false
	module_stock[module_id] = int(module_stock[module_id]) - 1
	resources_changed.emit(_resources.duplicate())
	return true

func module_summary() -> String:
	var entries: PackedStringArray = []
	for module_id: String in MODULE_LABELS:
		if has_module(module_id):
			entries.append("%s ×%d" % [MODULE_LABELS[module_id], module_stock[module_id]])
	return ", ".join(entries) if not entries.is_empty() else "нет"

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

func set_quota_target(value: int) -> void:
	quota_target = maxi(1, value)
	quota_progress = 0
	resources_changed.emit(_resources.duplicate())

func submit_quota_item(quota_value: int, submitter: ResidentData = null) -> bool:
	if quota_value <= 0:
		return false
	var value: float = float(quota_value)
	if submitter != null and submitter.resident_name.contains("Шнырь"):
		value *= 0.85 if GameManager.has_flag("shnyr_hand_injured") else 1.25
	quota_progress += roundi(value) + accounting_bonus
	accounting_bonus = 0
	resources_changed.emit(_resources.duplicate())
	status_message.emit("Квота Партии: %d / %d очков" % [quota_progress, quota_target])
	return true

func check_quota_day(day: int) -> void:
	if day <= 1 or not quota_active or (day - 1) % quota_cycle_day != 0:
		return
	BaseEventManager.record_quota(quota_progress >= quota_target)
	if quota_progress >= quota_target:
		quota_failures = 0
		add_bundle(_quota_config.quota_success_reward)
		status_message.emit("Квота выполнена: блок сохраняет внешнее питание.")
	else:
		quota_failures += 1
		for node: Node in get_tree().get_nodes_in_group("residents"):
			var resident := node as ResidentController
			if resident != null and not resident.on_expedition and not bool(resident.get_meta("guest_worker", false)) and not FloorLayout.get_floor_of(resident) is ExpeditionSector:
				resident.apply_social_deltas(0, -mini(_quota_config.quota_failure_sanity_cap, quota_failures * _quota_config.quota_failure_sanity_per_cycle), 0)
		if quota_failures == 1:
			status_message.emit("САНКЦИЯ I: внешнее питание отключено. Запущен аварийный дизель.")
		else:
			status_message.emit("САНКЦИЯ II: к блоку направлены инженерно-бетонирующая бригада или Ликвидаторы.")
	quota_progress = 0

func make_item_tags(tags: Array[String], quota_value: int = 0) -> Dictionary:
	return {"item_tags": tags.duplicate(), "quota_value": quota_value}
