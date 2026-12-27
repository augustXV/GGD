extends Node

const WORLD_LAYER: int = 1
const CHARACTER_LAYER: int = 2
const HEAVY_CARGO_LAYER: int = 4
const PROP_LAYER: int = 8
const PROJECTILE_LAYER: int = 16
const TRIGGER_LAYER: int = 32


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func configure_rigid_body(body: RigidBody3D, collision_layer: int, collision_mask: int) -> void:
	body.collision_layer = collision_layer
	body.collision_mask = collision_mask
	body.continuous_cd = true
	body.can_sleep = true

func spawn_loot(parent: Node, position: Vector3, mass: float = 0.5) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = "PhysicalLoot"
	body.add_to_group("physical_loot")
	body.mass = mass
	body.linear_damp = 1.2
	body.angular_damp = 1.2
	configure_rigid_body(body, PROP_LAYER, WORLD_LAYER | CHARACTER_LAYER | PROP_LAYER | HEAVY_CARGO_LAYER)
	body.freeze = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.35, 0.35, 0.35)
	shape.shape = box
	body.add_child(shape)
	preload("res://scripts/visual/prop_visual.gd").mount(body, "custom_salvage", Vector3.ZERO, box.size)
	parent.add_child(body)
	body.global_position = position
	body.apply_central_impulse(Vector3(randf_range(-1.2, 1.2), randf_range(1.0, 2.0), randf_range(-1.2, 1.2)))
	get_tree().create_timer(1.5).timeout.connect(_freeze_loot.bind(body.get_instance_id()))
	return body

func spawn_debris(parent: Node, position: Vector3, count: int = 6, mass: float = 15.0, impulse: float = 8.0) -> void:
	for i: int in range(count):
		var body := RigidBody3D.new()
		body.name = "ConcreteDebris_%d" % i
		body.mass = mass
		body.linear_damp = 1.5
		body.angular_damp = 2.0
		configure_rigid_body(body, PROP_LAYER, WORLD_LAYER | CHARACTER_LAYER | PROP_LAYER)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(randf_range(0.35, 0.75), randf_range(0.25, 0.55), randf_range(0.35, 0.75))
		shape.shape = box
		body.add_child(shape)
		preload("res://scripts/visual/prop_visual.gd").mount(body, "custom_debris", Vector3.ZERO, box.size)
		parent.add_child(body)
		body.global_position = position + Vector3(randf_range(-0.8, 0.8), randf_range(0.5, 1.5), randf_range(-0.8, 0.8))
		var dir: Vector3 = (body.global_position - position).normalized()
		body.apply_central_impulse(dir * randf_range(impulse * 0.6, impulse) + Vector3.UP * randf_range(2.0, 5.0))
		get_tree().create_timer(8.0).timeout.connect(_free_debris.bind(body.get_instance_id()))

func _freeze_loot(id: int) -> void:
	if not is_instance_id_valid(id):
		return
	var body := instance_from_id(id) as RigidBody3D
	if is_instance_valid(body) and body.linear_velocity.length() < 0.05:
		body.freeze = true

func _free_debris(id: int) -> void:
	if is_instance_id_valid(id):
		var body := instance_from_id(id) as RigidBody3D
		if is_instance_valid(body):
			body.queue_free()
