class_name AlarmSwitch
extends InteractableBase

func get_prompt_text() -> String:
	return "[SPACE] Проверить Щиток тревоги"

func interact(_actor: Node3D) -> void:
	var floor_node: BuildingFloor = FloorLayout.get_floor_of(self)
	if floor_node == null:
		return
	if GameManager.current_phase == GameManager.Phase.DAY:
		EconomyManager.status_message.emit("В фазе DAY гермодвери открыты. Ремонт после Самосбора требует 1 Химию и 1 Деталь.")
	else:
		for door: Node in get_tree().get_nodes_in_group("blast_doors"):
			var blast: BlastDoor = door as BlastDoor
			if blast != null:
				blast.close()
