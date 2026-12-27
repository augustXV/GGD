extends "res://scripts/expedition/poveryev.gd"

# Reuse the archive workers' hauling, theft and retaliation without the boss event.
func place(site: ExpeditionSector, at: Vector3) -> void:
	sector = site
	name = "FieldNest"
	inside = true
	site.add_child(self)
	global_position = at - Vector3(5,0,5)
	_post(self,"nest",Vector3(5,0,5),"Учётная куча","bunker_crate",Vector3(1.0,0.8,1.0))
	for i in 2:
		var worker := Worker.new()
		add_child(worker)
		worker.position = Vector3(4+i*2,0.1,6.3)
		workers.append(worker)

func _physics_process(delta: float) -> void:
	var squad := ExpeditionManager.squad_manager
	if not is_instance_valid(squad) or GameManager.is_game_over or DialogueManager.is_dialogue_active:
		return
	_cycle_workers(delta,squad.members)

func _unhandled_input(_event: InputEvent) -> void:
	pass

func _waypoint(i: int, returning: bool) -> Vector3:
	return Vector3(3+i*4,0,9 if returning else 1)

func _exit_tree() -> void:
	_release()

