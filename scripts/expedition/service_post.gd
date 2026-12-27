extends InteractableBase

var code: String
var station: Node3D

func _ready() -> void:
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	var box := BoxShape3D.new()
	box.size = Vector3(0.95, 1.5, 0.95)
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position.y = 0.75
	add_child(shape)
	if code == "drive":
		add_to_group("interactables")

func get_prompt_text() -> String:
	return "[SPACE] " + station.prompt(code)

func interact(actor: Node3D) -> void:
	station.operate(code, actor)
	_notify_prompt_updated()

func hold_drive(actor: PlayerController) -> void:
	station.hold_drive(actor)
