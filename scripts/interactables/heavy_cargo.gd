class_name HeavyCargo
extends RigidBody3D

enum CarryType { SOLO, DUO }

@export var carry_type: CarryType = CarryType.SOLO
@export var mass_value: float = 40.0

var carrier_front: PlayerController
var carrier_rear: PlayerController

func _ready() -> void:
	mass = 100.0 if carry_type == CarryType.DUO else mass_value
	linear_damp = 4.0 if carry_type == CarryType.DUO else 3.0
	angular_damp = 3.0
	can_sleep = true
	PhysicsManager.configure_rigid_body(self, PhysicsManager.HEAVY_CARGO_LAYER, PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.PROP_LAYER)
	add_to_group("heavy_cargo")
	var old := get_node_or_null("MeshInstance3D") as MeshInstance3D
	if old != null and old.mesh is BoxMesh and preload("res://scripts/visual/prop_visual.gd").mount(self, "bunker_crate", old.position, (old.mesh as BoxMesh).size) != null:
		old.hide()
	add_to_group("interactables")
	body_entered.connect(_on_body_entered)
	# Only a carried object needs per-tick scripted position updates.
	set_physics_process(false)

func interact(actor: Node3D) -> void:
	var carrier: PlayerController = actor as PlayerController
	if carry_type == CarryType.SOLO:
		pickup_solo(carrier)

func get_prompt_text() -> String:
	return "[C] Поднять тяжёлый груз" if carry_type == CarryType.SOLO else "[C] Поднять сверхтяжёлый груз (нужен напарник)"

func pickup_solo(carrier: PlayerController) -> bool:
	if has_meta("archive_carried"):
		return false
	if carry_type != CarryType.SOLO or carrier == null or carrier_front != null or carrier.is_carrying_heavy:
		return false
	if carrier.resident_data != null and not carrier.resident_data.can_carry_heavy:
		EconomyManager.status_message.emit("Боец не может перенести тяжёлый груз.")
		return false
	carrier_front = carrier
	set_physics_process(true)
	if has_meta("archive_stored"):
		get_meta("archive_stored").call(self,carrier)
	AudioManager.play_at("pickup",global_position,-7.0,16.0)
	carrier.is_carrying_heavy = true
	freeze = true
	collision_layer = 0
	EconomyManager.status_message.emit("Тяжёлый груз поднят.")
	return true

func pickup_duo(front: PlayerController, rear: PlayerController) -> bool:
	if has_meta("archive_carried"):
		return false
	if carry_type != CarryType.DUO or front == null or rear == null or front == rear:
		EconomyManager.status_message.emit("Нужен напарник, чтобы поднять")
		return false
	if carrier_front != null or front.is_carrying_heavy or rear.is_carrying_heavy:
		return false
	for person in [front, rear]:
		if person.resident_data != null and not person.resident_data.can_carry_heavy:
			EconomyManager.status_message.emit("Для этого груза нужны два носильщика.")
			return false
	carrier_front = front
	set_physics_process(true)
	if has_meta("archive_stored"):
		get_meta("archive_stored").call(self,front)
	AudioManager.play_at("pickup",global_position,-7.0,16.0)
	carrier_rear = rear
	front.is_carrying_heavy = true
	rear.is_carrying_heavy = true
	_set_duo_commands()
	freeze = true
	collision_layer = 0
	EconomyManager.status_message.emit("Сверхтяжёлый груз поднят связкой.")
	return true


func transfer_control(target: PlayerController, previous: PlayerController) -> void:
	if target == carrier_rear:
		var old_front := carrier_front
		carrier_front = carrier_rear
		carrier_rear = old_front
		_set_duo_commands()
	elif previous == carrier_front:
		var front_ai := carrier_front.get_node_or_null("SquadMateAI") as SquadMateAI
		if front_ai != null:
			front_ai.set_command(SquadMateAI.Command.FOLLOW)

func _set_duo_commands() -> void:
	var front_ai := carrier_front.get_node_or_null("SquadMateAI") as SquadMateAI
	var rear_ai := carrier_rear.get_node_or_null("SquadMateAI") as SquadMateAI
	if front_ai != null:
		front_ai.set_command(SquadMateAI.Command.FOLLOW)
	if rear_ai != null:
		rear_ai.set_command(SquadMateAI.Command.CARRY_DUO)

func drop_cargo() -> void:
	if carrier_front!=null:
		AudioManager.play_at("drop",global_position,-6.0,24.0)
	freeze = false
	collision_layer = PhysicsManager.HEAVY_CARGO_LAYER
	if carrier_front != null:
		carrier_front.is_carrying_heavy = false
	if carrier_rear != null:
		carrier_rear.is_carrying_heavy = false
	carrier_front = null
	carrier_rear = null
	set_physics_process(false)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO

func drop_if_carrier(carrier: PlayerController) -> void:
	if carrier_front == carrier or carrier_rear == carrier:
		drop_cargo()

func throw_solo(forward: Vector3) -> void:
	drop_cargo()
	apply_central_impulse(forward.normalized() * 4.5 + Vector3.UP * 1.5)

func _physics_process(_delta: float) -> void:
	if freeze and carrier_front != null:
		if carry_type == CarryType.SOLO:
			global_position = carrier_front.global_position + Vector3.UP * 1.2 + carrier_front.visual_pivot.global_transform.basis.z * -0.8
		elif carrier_rear != null:
			if carrier_front.global_position.distance_to(carrier_rear.global_position) > 4.5:
				drop_cargo()
				EconomyManager.status_message.emit("Носильщики разошлись. Груз оставлен на полу.")
				return
			global_position = (carrier_front.global_position + carrier_rear.global_position) * 0.5 + Vector3.UP * 1.0
			var direction: Vector3 = carrier_front.global_position - carrier_rear.global_position
			direction.y = 0.0
			if direction.length_squared() > 0.001:
				look_at(global_position + direction.normalized(), Vector3.UP)

func _on_body_entered(body: Node) -> void:
	if linear_velocity.length() > 2.2:
		var pos: Vector3 = global_position
		GameManager.emit_noise(pos, 26.0)
		AudioManager.play_at("drop",pos,-3.0,26.0)
