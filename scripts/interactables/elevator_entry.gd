class_name ElevatorEntry
extends InteractableBase

func _ready() -> void:
	preload("res://scripts/visual/prop_visual.gd").replace_csg(get_node_or_null("CabinMesh") as CSGShape3D, "custom_elevator")

func get_prompt_text() -> String:
	if ExpeditionManager.is_expedition_active:
		return "%s (Вы уже в вылазке)" % display_name
	return "[SPACE] Вызвать лифт: выбрать номер этажа"

func interact(_actor: Node3D) -> void:
	if ExpeditionManager.is_expedition_active:
		EconomyManager.status_message.emit("Лифт заблокирован: вы уже в секторе. Эвакуация — через точку входа.")
		return
	var overlay: ExpeditionOverlay = get_tree().get_first_node_in_group("expedition_overlay") as ExpeditionOverlay
	if overlay != null:
		AudioManager.play_sfx("lift_call",-5.0)
		overlay.open_elevator()
