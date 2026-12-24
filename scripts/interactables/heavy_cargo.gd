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
	add_to_group("interactables")
	body_entered.connect(_on_body_entered)

func interact(actor: Node3D) -> void:
	var carrier: PlayerController = actor as PlayerController
	if carry_type == CarryType.SOLO:
		pickup_solo(carrier)

func get_prompt_text() -> String:
	return "[C] Поднять тяжёлый груз" if carry_type == CarryType.SOLO else "[C] Поднять сверхтяжёлый груз (нужен напарник)"

func pickup_solo(carrier: PlayerController) -> bool:
	if carry_type != CarryType.SOLO or carrier == null:
		return false
	if carrier.resident_data != null and carrier.resident_data.resident_name.contains("Нюра"):
		EconomyManager.status_message.emit("Старые колени не позволяют перенести тяжёлый груз.")
		return false
	carrier_front = carrier
	carrier.is_carrying_heavy = true
	freeze = true
	collision_layer = 0
	EconomyManager.status_message.emit("Тяжёлый груз поднят.")
	return true

func pickup_duo(front: PlayerController, rear: PlayerController) -> bool:
	if carry_type != CarryType.DUO or front == null or rear == null:
		EconomyManager.status_message.emit("Нужен напарник, чтобы поднять")
		return false
	carrier_front = front
	carrier_rear = rear
	front.is_carrying_heavy = true
	rear.is_carrying_heavy = true
	freeze = true
	collision_layer = 0
	EconomyManager.status_message.emit("Сверхтяжёлый груз поднят связкой.")
	return true

func drop_cargo() -> void:
	freeze = false
	collision_layer = PhysicsManager.HEAVY_CARGO_LAYER
	if carrier_front != null:
		carrier_front.is_carrying_heavy = false
	if carrier_rear != null:
		carrier_rear.is_carrying_heavy = false
	carrier_front = null
	carrier_rear = null
	apply_central_impulse(Vector3.DOWN * 2.0)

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
			global_position = (carrier_front.global_position + carrier_rear.global_position) * 0.5 + Vector3.UP * 1.0
			var direction: Vector3 = carrier_front.global_position - carrier_rear.global_position
			direction.y = 0.0
			if direction.length_squared() > 0.001:
				look_at(global_position + direction.normalized(), Vector3.UP)

func _on_body_entered(body: Node) -> void:
	if linear_velocity.length() > 2.2:
		var pos: Vector3 = global_position
		GameManager.emit_noise(pos, 26.0)
		AudioManager.play_sfx("door_hit", -2.0)
