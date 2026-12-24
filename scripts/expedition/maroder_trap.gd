class_name MaroderTrap
extends Area3D

enum TrapType { CONSERVA, MOLE_CAP, HANGING_LOAD, FALSE_CACHE }

@export var trap_type: TrapType = TrapType.CONSERVA
@export var noise_radius: float = 12.0

var triggered: bool = false

func _ready() -> void:
	add_to_group("maroder_traps")
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node3D) -> void:
	if triggered or body.get("resident_data") == null:
		return
	var data: ResidentData = body.resident_data as ResidentData
	if data != null and data.ignore_noise_traps:
		return
	triggered = true
	match trap_type:
		TrapType.FALSE_CACHE:
			GameManager.emit_noise(global_position, noise_radius)
			_spawn_bandits(2)
		TrapType.HANGING_LOAD, TrapType.MOLE_CAP:
			if body.has_method("take_damage"):
				body.take_damage(25)
			GameManager.emit_noise(global_position, noise_radius)
			if trap_type == TrapType.HANGING_LOAD:
				_spawn_falling_beam(body)
			elif trap_type == TrapType.MOLE_CAP:
				_apply_mole_trap(body)
		_:
			GameManager.emit_noise(global_position, noise_radius * 0.7)
			_spawn_conserved_cans()
	queue_free()

func _spawn_conserved_cans() -> void:
	for i: int in range(5):
		var can := RigidBody3D.new()
		can.name = "TrapCan_%d" % i
		can.mass = 0.15
		can.continuous_cd = true
		can.collision_layer = PhysicsManager.PROP_LAYER
		can.collision_mask = PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.PROP_LAYER
		var shape := CollisionShape3D.new()
		var cylinder := CylinderShape3D.new()
		cylinder.radius = 0.08
		cylinder.height = 0.22
		shape.shape = cylinder
		can.add_child(shape)
		get_parent().add_child(can)
		can.global_position = global_position + Vector3.UP * 0.5
		can.apply_central_impulse(Vector3(randf_range(-4.0, 4.0), randf_range(2.0, 5.0), randf_range(-4.0, 4.0)))
		get_tree().create_timer(3.0).timeout.connect(func() -> void:
			if is_instance_valid(can):
				can.queue_free()
		)

func _spawn_falling_beam(_body: Node3D) -> void:
	var beam := RigidBody3D.new()
	beam.name = "FallingBeam"
	beam.mass = 80.0
	beam.continuous_cd = true
	beam.can_sleep = false
	beam.collision_layer = PhysicsManager.HEAVY_CARGO_LAYER
	beam.collision_mask = PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.PROP_LAYER
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 0.25, 0.25)
	shape.shape = box
	beam.add_child(shape)
	get_parent().add_child(beam)
	beam.global_position = global_position + Vector3.UP * 3.0
	beam.freeze = false

func _apply_mole_trap(body: Node3D) -> void:
	var player: PlayerController = body as PlayerController
	if player == null:
		return
	player.is_input_locked = true
	player.velocity = Vector3.ZERO
	get_tree().create_timer(3.0).timeout.connect(func() -> void:
		if is_instance_valid(player):
			player.is_input_locked = false
	)

func _spawn_bandits(count: int) -> void:
	if not ResourceLoader.exists("res://scenes/enemy_possessed.tscn"):
		return
	var packed: PackedScene = load("res://scenes/enemy_possessed.tscn") as PackedScene
	for i: int in range(count):
		var enemy: PossessedEnemy = packed.instantiate() as PossessedEnemy
		get_parent().add_child(enemy)
		enemy.global_position = global_position + Vector3(float(i + 1) * 1.5, 0.2, 0.0)
