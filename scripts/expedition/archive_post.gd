extends InteractableBase

var hall: Node3D
var code: String
var hp := 0

func get_prompt_text() -> String:
	return hall.prompt(code) if is_instance_valid(hall) else ""

func interact(actor: Node3D) -> void:
	if is_instance_valid(hall) and actor.global_position.distance_to(global_position) < 3.5:
		hall.operate(code,actor)

func take_damage(amount: int) -> void:
	if hp > 0 and amount > 0:
		hall.strike(self,amount)

