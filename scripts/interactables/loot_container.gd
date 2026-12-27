class_name LootContainer
extends InteractableBase

@export var loot_items: Dictionary = {"parts": 3, "ammo": 2}
@export var refills_daily: bool = false
@export var bonus_find: Dictionary = {}
@export var bonus_message: String = ""
var is_looted: bool = false
var base_module_id: String = ""
var request_item_id: String = ""

func _ready() -> void:
	add_to_group("interactables")
	if refills_daily:
		GameManager.day_started.connect(_on_day_started)

func _on_day_started(_day: int) -> void:
	if is_looted:
		is_looted = false
		_notify_prompt_updated()

func get_prompt_text() -> String:
	if is_looted:
		return "%s (Пусто)" % display_name
	var manifest := EconomyManager.format_bundle(loot_items)
	return "[SPACE] %s: %s" % [display_name, manifest]

func interact(_actor: Node3D) -> void:
	if is_looted:
		EconomyManager.status_message.emit("Внутри пусто.")
		return
	var total := loot_items.duplicate()
	for key: String in bonus_find:
		total[key] = int(total.get(key, 0)) + int(bonus_find[key])
	if not ExpeditionManager.can_take_cargo(total, base_module_id, request_item_id):
		EconomyManager.status_message.emit("Груз не помещается. Выбери другой контейнер или вернись на базу.")
		return
	is_looted = true
	AudioManager.play_at("loot",global_position,-7.0,18.0)
	BaseEventManager.mark_container_taken(self)
	ExpeditionManager.collect_supplies(loot_items)
	if not request_item_id.is_empty():
		if BaseEventManager.collect_item(request_item_id):
			request_item_id = ""
	if not base_module_id.is_empty():
		ExpeditionManager.collect_base_module(base_module_id)
		EconomyManager.status_message.emit("Найден модуль базы: " + str(EconomyManager.MODULE_LABELS.get(base_module_id, base_module_id)))
		base_module_id = ""
	for i: int in range(mini(3, loot_items.size())):
		var physical: RigidBody3D = PhysicsManager.spawn_loot(get_parent(), global_position + Vector3.UP * 1.0)
		physical.name = "PhysicalLoot_%d" % i
	EconomyManager.status_message.emit("Найдено: %s" % EconomyManager.format_bundle(loot_items))
	if not bonus_find.is_empty():
		ExpeditionManager.collect_supplies(bonus_find)
		if not bonus_message.is_empty():
			EconomyManager.status_message.emit(bonus_message)
	_notify_prompt_updated()
