class_name Throwable
extends RigidBody3D

@export var fuse_seconds: float = 4.0
@export var explosion_radius: float = 7.0
@export var damage: int = 45

var _fuse_timer: float = 0.0

func _ready() -> void:
	mass = 0.8
	linear_damp = 0.15
	angular_damp = 0.8
	var material := PhysicsMaterial.new()
	material.bounce = 0.45
	material.friction = 0.35
	physics_material_override = material
	PhysicsManager.configure_rigid_body(self, PhysicsManager.PROJECTILE_LAYER, PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.PROP_LAYER)
	can_sleep = false

func launch(direction: Vector3, speed: float = 12.0) -> void:
	apply_central_impulse(direction.normalized() * speed)

func _physics_process(delta: float) -> void:
	_fuse_timer += delta
	if _fuse_timer >= fuse_seconds:
		_explode()

func _explode() -> void:
	PhysicsManager.spawn_debris(get_parent(), global_position, 5, 0.2, 4.0)
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var enemy: Node3D = node as Node3D
		if enemy == null:
			continue
		var distance: float = enemy.global_position.distance_to(global_position)
		if distance <= explosion_radius and enemy.has_method("take_damage"):
			enemy.take_damage(maxi(1, roundi(float(damage) * (1.0 - distance / explosion_radius))))
	queue_free()
