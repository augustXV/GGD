extends InteractableBase

const P := preload("res://scripts/expedition/interior_parts.gd")
var history: Dictionary
var key: String
var story: String


func install(site: Node3D, at: Vector3, data: Array, memory: Dictionary, address: String) -> void:
	if not memory.has("shift_logs"):
		memory.shift_logs = {}
	history = memory.shift_logs
	key = address
	display_name = data[0]
	story = data[1]
	position = at
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	P.collision(self,Vector3(0.62,0.38,0.42)).position.y = 0.15
	site.add_child(self)
	add_to_group("interactables")
	add_to_group("shift_logs")
	P.part(self,Vector3(0,0.023,0),Vector3(0.42,0.036,0.29),Color("8c4230"))
	P.part(self,Vector3(0,0.045,0),Vector3(0.38,0.01,0.27),P.IVORY)
	for i in 4:
		P.part(self,Vector3(-0.015,0.052,-0.08+i*0.04),Vector3(0.23,0.002,0.009),P.DARK)
	if not history.has(key):
		P.label(self,Vector3.UP*0.48,display_name,24).name = "Unread"

func get_prompt_text() -> String:
	return ("[Space] Перечитать · " if history.has(key) else "[Space] Прочесть · ")+display_name

func interact(actor: Node3D) -> void:
	if not is_instance_valid(actor) or not ExpeditionManager.is_expedition_active or actor.global_position.distance_to(global_position)>3.0:
		return
	if not history.has(key):
		history[key] = true
		get_node("Unread").queue_free()
		_notify_prompt_updated()
	AudioManager.play_at("clue",global_position,-10,8)
	EconomyManager.status_message.emit(story)

