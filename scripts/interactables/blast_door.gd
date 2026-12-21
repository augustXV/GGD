class_name BlastDoor
extends InteractableBase

@export var max_hp: int = 100
@export var repair_cost_parts: int = 2
@export var repair_amount_hp: int = 35
@export var open_offset_y: float = 2.4

var current_hp: int = 100
var is_open: bool = false
var is_welded: bool = false

@onready var door_mesh: Node3D = $DoorMesh
@onready var door_collider: CollisionShape3D = $CollisionShape3D

func _ready() -> void:
	current_hp = max_hp
	add_to_group("blast_doors")
	WallMaterialLibrary.paint(self, "wall_shared_bulkhead_steel")

func get_prompt_text() -> String:
	if is_welded:
		return "%s [ЗАВАРЕНА | %d/%d HP]" % [display_name, current_hp, max_hp]
	if current_hp < max_hp:
		return "[SPACE] Починить %s (%d/%d HP) за %d Дет." % [display_name, current_hp, max_hp, repair_cost_parts]
	var state_str: String = "Закрыть" if is_open else "Открыть"
	return "[SPACE] %s %s (%d/%d HP)" % [state_str, display_name, current_hp, max_hp]

func interact(_actor: Node3D) -> void:
	if is_welded:
		EconomyManager.status_message.emit("Гермодверь заварена наглухо!")
		return
	if current_hp < max_hp:
		if EconomyManager.try_spend({"parts": repair_cost_parts}):
			current_hp = mini(max_hp, current_hp + repair_amount_hp)
			EconomyManager.status_message.emit("Дверь отремонтирована (%d/%d HP)" % [current_hp, max_hp])
			_notify_prompt_updated()
		else:
			EconomyManager.status_message.emit("Нужно %d Деталей для ремонта!" % repair_cost_parts)
		return
	toggle_open()

func toggle_open() -> void:
	is_open = not is_open
	door_collider.disabled = is_open
	var target_y: float = open_offset_y if is_open else 0.0
	var tw: Tween = create_tween()
	tw.tween_property(door_mesh, "position:y", target_y, 0.25)
	_notify_prompt_updated()

func take_damage(amount: int) -> void:
	if is_open:
		return
	current_hp = maxi(0, current_hp - amount)
	_notify_prompt_updated()
	if current_hp == 0:
		toggle_open()
		EconomyManager.status_message.emit("ВНИМАНИЕ: %s выбита!" % display_name)
