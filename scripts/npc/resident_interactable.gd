class_name ResidentInteractable
extends Area3D

signal prompt_changed(new_prompt: String)

@export var display_name: String = "Жилец"
@export var resident: ResidentController

func get_prompt_text() -> String:
	if resident != null and resident.data != null:
		if not resident.current_dialogue_id.is_empty() and DialogueManager.has_dialogue(resident.current_dialogue_id):
			return "[SPACE] Поговорить: %s (Рассудок: %d%% | Фон: %d%%)" % [
				resident.data.resident_name,
				resident.sanity,
				resident.contamination
			]
		return ""
	return "[SPACE] Поговорить с жильцом"

func interact(_actor: Node3D) -> void:
	if resident != null:
		resident.open_conversation()

func _notify_prompt_updated() -> void:
	prompt_changed.emit(get_prompt_text())
