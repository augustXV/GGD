class_name ProductionStation
extends InteractableBase

@export var action_verb: String = "Произвести"
@export var input_cost: Dictionary = {"fuel": 1}
@export var output_items: Dictionary = {"food": 3}

func get_prompt_text() -> String:
	return "[SPACE] %s (%s → %s)" % [
		action_verb,
		EconomyManager.format_bundle(input_cost),
		EconomyManager.format_bundle(output_items)
	]

func interact(_actor: Node3D) -> void:
	if not EconomyManager.try_spend(input_cost):
		EconomyManager.status_message.emit("Не хватает ресурсов: %s" % EconomyManager.format_bundle(input_cost))
		return
	EconomyManager.add_bundle(output_items)
	EconomyManager.status_message.emit("%s: получено %s" % [display_name, EconomyManager.format_bundle(output_items)])
