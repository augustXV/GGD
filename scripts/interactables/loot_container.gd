class_name LootContainer
extends InteractableBase

@export var loot_items: Dictionary = {"parts": 3, "ammo": 2}
var is_looted: bool = false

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
	EconomyManager.status_message.emit("Найдено: %s" % EconomyManager.format_bundle(loot_items))
	_notify_prompt_updated()
