class_name ExpeditionExit
extends InteractableBase

func get_prompt_text() -> String:
	return "[SPACE] Эвакуироваться в жилой блок"

func interact(_actor: Node3D) -> void:
	ExpeditionManager.evacuate()
