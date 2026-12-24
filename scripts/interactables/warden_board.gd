class_name WardenBoard
extends InteractableBase

func get_prompt_text() -> String:
	return "[SPACE] Открыть доску нарядов"

func interact(_actor: Node3D) -> void:
	var overlay: WardenOverlay = get_tree().get_first_node_in_group("warden_overlay") as WardenOverlay
	if overlay != null:
		overlay.open()
