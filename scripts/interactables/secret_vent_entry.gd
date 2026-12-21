class_name SecretVentEntry
extends InteractableBase

func _ready() -> void:
	WallMaterialLibrary.paint(self, "wall_shared_vent_rust")

func get_prompt_text() -> String:
	if not GameManager.has_flag("secret_vent_unlocked"):
		return "[SPACE] Вскрыть секретный лаз (%d Дет.)" % ExpeditionManager.config.secret_parts_cost
	if ExpeditionManager.is_expedition_active:
		return "%s (Вы уже в вылазке)" % display_name
	return "[SPACE] Лезть в секретный сектор (высокий фон!)"

func interact(_actor: Node3D) -> void:
	if not GameManager.has_flag("secret_vent_unlocked"):
		var cost: Dictionary = {"parts": ExpeditionManager.config.secret_parts_cost}
		if EconomyManager.try_spend(cost):
			GameManager.set_flag("secret_vent_unlocked")
			EconomyManager.status_message.emit("Решётка срезана. Секретный лаз открыт!")
			_notify_prompt_updated()
		else:
			EconomyManager.status_message.emit("Нужно %d Деталей, чтобы вскрыть решётку." % ExpeditionManager.config.secret_parts_cost)
		return
	if ExpeditionManager.is_expedition_active:
		EconomyManager.status_message.emit("Вы уже в вылазке. Эвакуация — через точку входа.")
		return
	var overlay: ExpeditionOverlay = get_tree().get_first_node_in_group("expedition_overlay") as ExpeditionOverlay
	if overlay != null:
		overlay.open_secret()
