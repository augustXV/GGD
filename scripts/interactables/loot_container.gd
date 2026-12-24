class_name LootContainer
extends InteractableBase

@export var loot_items: Dictionary = {"parts": 3, "ammo": 2}
@export var refills_daily: bool = false
@export var bonus_find: Dictionary = {}
@export var bonus_message: String = ""
var is_looted: bool = false

func _ready() -> void:
	if refills_daily:
		GameManager.day_started.connect(_on_day_started)

func _on_day_started(_day: int) -> void:
	if is_looted:
		is_looted = false
		_notify_prompt_updated()

func get_prompt_text() -> String:
	if is_looted:
		return "%s (Пусто)" % display_name
	return "[SPACE] Обыскать: %s" % display_name

func interact(_actor: Node3D) -> void:
	if is_looted:
		EconomyManager.status_message.emit("Внутри пусто.")
		return
	is_looted = true
	EconomyManager.add_bundle(loot_items)
	for i: int in range(mini(3, loot_items.size())):
		var physical: RigidBody3D = PhysicsManager.spawn_loot(get_parent(), global_position + Vector3.UP * 1.0)
		physical.name = "PhysicalLoot_%d" % i
	EconomyManager.status_message.emit("Найдено: %s" % EconomyManager.format_bundle(loot_items))
	if not bonus_find.is_empty():
		EconomyManager.add_bundle(bonus_find)
		if not bonus_message.is_empty():
			EconomyManager.status_message.emit(bonus_message)
	_notify_prompt_updated()
