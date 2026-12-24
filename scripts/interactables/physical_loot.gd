class_name PhysicalLoot
extends RigidBody3D

@export var loot_items: Dictionary = {}

var frozen_after_settle: bool = false
var _settle_timer: float = 0.0

func _ready() -> void:
	mass = 0.5
	linear_damp = 1.2
	angular_damp = 1.2
	PhysicsManager.configure_rigid_body(self, PhysicsManager.PROP_LAYER, PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.PROP_LAYER)
	add_to_group("physical_loot")

func _physics_process(delta: float) -> void:
	if frozen_after_settle:
		return
	if linear_velocity.length() < 0.05:
		_settle_timer += delta
		if _settle_timer >= 1.5:
			freeze = true
			frozen_after_settle = true
	else:
		_settle_timer = 0.0
