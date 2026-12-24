class_name PhysicsProp
extends RigidBody3D

@export var prop_mass: float = 2.0

var _last_noise_time: float = 0.0

func _ready() -> void:
	mass = prop_mass
	linear_damp = 1.0
	angular_damp = 1.5
	can_sleep = true
	PhysicsManager.configure_rigid_body(self, PhysicsManager.PROP_LAYER, PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.PROP_LAYER)
	add_to_group("physics_props")
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node) -> void:
	if linear_velocity.length() < 1.0:
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if now - _last_noise_time < 0.5:
		return
	_last_noise_time = now
	var resident: PlayerController = body as PlayerController
	if resident != null and resident.resident_data != null and resident.resident_data.ignore_noise_traps:
		return
	GameManager.emit_noise(global_position, 8.0)
