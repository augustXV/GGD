class_name ExpeditionExit
extends InteractableBase

func get_prompt_text() -> String:
	return "[SPACE] Вернуться на пост" if GameManager.liquidator else "[SPACE] Эвакуироваться в жилой блок"

var _spawn_time_msec: int = 0
var _confirm_until := 0

func _ready() -> void:
	_spawn_time_msec = Time.get_ticks_msec()
	preload("res://scripts/visual/prop_visual.gd").replace_csg(get_node_or_null("LiftMesh") as CSGShape3D, "custom_elevator", PI * 0.5)

func interact(_actor: Node3D) -> void:
	if Time.get_ticks_msec() - _spawn_time_msec < 1200:
		return
	var waiting := ExpeditionManager.waiting_survivors() + ExpeditionManager.stranded_wounded().size()
	if waiting > 0 and Time.get_ticks_msec() > _confirm_until:
		_confirm_until = Time.get_ticks_msec() + 5000
		EconomyManager.status_message.emit("Раненые или выжившие далеко (%d). Повторный SPACE оставит их на этаже." % waiting)
		return
	ExpeditionManager.evacuate()
