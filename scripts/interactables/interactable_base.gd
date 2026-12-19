class_name InteractableBase
extends StaticBody3D

signal prompt_changed(new_prompt: String)

@export var display_name: String = "Объект"

func get_prompt_text() -> String:
	return "[SPACE] Взаимодействовать: %s" % display_name

func interact(_actor: Node3D) -> void:
	pass

func _notify_prompt_updated() -> void:
	prompt_changed.emit(get_prompt_text())
