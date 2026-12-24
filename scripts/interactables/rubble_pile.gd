class_name RubblePile
extends InteractableBase

@export var cost_parts: int = 1

var target_slot: ApartmentSlot = null
var hidden_vent: SecretVentEntry = null

func _ready() -> void:
	WallMaterialLibrary.paint(self, "wall_shared_concrete_panel")

func get_prompt_text() -> String:
	return "[SPACE] Расчистить завал (%d Дет.)" % cost_parts

func interact(_actor: Node3D) -> void:
	if not EconomyManager.try_spend({"parts": cost_parts}):
		EconomyManager.status_message.emit("Нужно %d Деталей для расчистки завала." % cost_parts)
		return
	if hidden_vent != null:
		hidden_vent.visible = true
		EconomyManager.status_message.emit("Под завалом — вентиляционная решётка! Секретный лаз Бори «Крота» открыт.")
	else:
		EconomyManager.status_message.emit("Завал расчищен. Квартиру можно оборудовать или оставить под заселение.")
	if target_slot != null:
		target_slot.mark_occupied("")
	PhysicsManager.spawn_debris(get_parent(), global_position, 6, 15.0, 7.0)
	queue_free()
