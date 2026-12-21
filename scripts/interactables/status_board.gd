class_name StatusBoard
extends InteractableBase

func get_prompt_text() -> String:
	return "[SPACE] Сводка состояния блока"

func interact(_actor: Node3D) -> void:
	var floor_node: BuildingFloor = FloorLayout.get_floor_of(self)
	var systems: String = "нет данных"
	if floor_node != null:
		systems = "свет %.0f%% / вентиляция %.0f%% / трубы %.0f%%" % [
			floor_node.get_system_value("power"),
			floor_node.get_system_value("ventilation"),
			floor_node.get_system_value("pipes"),
		]
	var resident_count: int = get_tree().get_nodes_in_group("residents").size()
	EconomyManager.status_message.emit("День %d, %s. Жильцов: %d. %s. Системы: %s" % [
		GameManager.current_day,
		GameManager.get_phase_name(),
		resident_count,
		EconomyManager.format_bundle(EconomyManager.get_all()),
		systems,
	])
