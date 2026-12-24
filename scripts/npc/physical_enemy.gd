class_name PhysicalEnemy
extends CharacterBody3D

enum EnemyType { MUTANT, SHATUN, LIQUIDATOR }

@export var enemy_type: EnemyType = EnemyType.MUTANT
@export var move_speed: float = 2.4
@export var attack_damage: int = 12

var current_hp: int = 55
var knockback_velocity: Vector3 = Vector3.ZERO
var _attack_timer: float = 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

func _ready() -> void:
	collision_layer = 4
	collision_mask = 11
	add_to_group("enemies")
	add_to_group("physics_enemies")
	$MeshInstance3D.material_override = _make_material()

func _physics_process(delta: float) -> void:
	_attack_timer = maxf(0.0, _attack_timer - delta)
	if not is_on_floor():
		velocity.y -= _gravity * delta
	var target: Node3D = _find_target()
	var direction: Vector3 = Vector3.ZERO
	if target != null:
		direction = target.global_position - global_position
		direction.y = 0.0
		if direction.length() > 1.2:
			direction = direction.normalized()
			velocity.x = move_toward(velocity.x, direction.x * move_speed, 7.0 * delta)
			velocity.z = move_toward(velocity.z, direction.z * move_speed, 7.0 * delta)
			visualize_movement(direction)
		elif _attack_timer <= 0.0:
			_attack_timer = 1.0
			if target.has_method("take_damage"):
				target.take_damage(attack_damage)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 6.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 6.0 * delta)
	velocity += knockback_velocity
	knockback_velocity = knockback_velocity.move_toward(Vector3.ZERO, 18.0 * delta)
	move_and_slide()

func take_damage(amount: int) -> void:
	current_hp = maxi(0, current_hp - amount)
	knockback_velocity = -global_transform.basis.z * 3.0
	if current_hp <= 0:
		_die()

func _die() -> void:
	GameManager.register_kill()
	PhysicsManager.spawn_debris(get_parent(), global_position, 3, 0.3, 3.0)
	queue_free()

func _find_target() -> Node3D:
	var best: Node3D = null
	var best_distance: float = 18.0
	for node: Node in get_tree().get_nodes_in_group("player"):
		var candidate: Node3D = node as Node3D
		if candidate != null:
			var distance: float = candidate.global_position.distance_to(global_position)
			if distance < best_distance:
				best = candidate
				best_distance = distance
	return best

func visualize_movement(direction: Vector3) -> void:
	if direction.length_squared() > 0.001:
		rotation.y = atan2(-direction.x, -direction.z)

func _make_material() -> StandardMaterial3D:
	var color: Color = Color(0.25, 0.08, 0.08)
	if enemy_type == EnemyType.SHATUN:
		color = Color(0.12, 0.14, 0.11)
	elif enemy_type == EnemyType.LIQUIDATOR:
		color = Color(0.35, 0.38, 0.40)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.65
	return material
