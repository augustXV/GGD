class_name ExpeditionExit
extends InteractableBase

func get_prompt_text() -> String:
	return "[SPACE] Эвакуироваться в жилой блок"

var _spawn_time_msec: int = 0

func _ready() -> void:
	_spawn_time_msec = Time.get_ticks_msec()

func interact(_actor: Node3D) -> void:
	if Time.get_ticks_msec() - _spawn_time_msec < 1200:
		return
	ExpeditionManager.evacuate()
