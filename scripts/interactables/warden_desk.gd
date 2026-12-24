class_name WardenDesk
extends InteractableBase

func get_prompt_text() -> String:
	return "[SPACE] Осмотреть стол Управдома"

func interact(_actor: Node3D) -> void:
	EconomyManager.status_message.emit("Журнал Трофимова и памятка Пневмопочты. Этаж %s." % GameManager.current_floor_id)
