class_name PhysicalEnemy
extends CharacterBody3D

enum EnemyType { MUTANT, SHATUN, LIQUIDATOR }

@export var enemy_type: EnemyType = EnemyType.MUTANT
@export var move_speed: float = 2.4
@export var attack_damage: int = 12

var current_hp: int = 55
var knockback_velocity: Vector3 = Vector3.ZERO
var _attack_timer: float = 0.0
var _sense_timer := 0.0
var _target: Node3D
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

func _ready() -> void:
	collision_layer = 4
	collision_mask = 11
	add_to_group("enemies")
	add_to_group("physics_enemies")
	var appearance: Array = ["mutant_lore" if ResourceLoader.exists("res://assets/characters/mutant_lore.glb") else "mutant", Color.WHITE, 2.0]
	if enemy_type == EnemyType.SHATUN:
		appearance = ["hoodie", Color("#626658"), 1.76]
	elif enemy_type == EnemyType.LIQUIDATOR:
		appearance = ["hazmat", Color("#b0b9a0"), 1.84]
	var actor_visual = preload("res://scripts/visual/actor_visual.gd")
	var skin = actor_visual.mount(self, self, appearance, false)
	if skin != null:
		$MeshInstance3D.hide()
	else:
		$MeshInstance3D.material_override = _make_material()
	var title: String = ["Мутант", "Шатун", "Ликвидатор"][enemy_type]
	preload("res://scripts/visual/enemy_nameplate.gd").mount(self, title, float(appearance[2]))

func _physics_process(delta: float) -> void:
	if DialogueManager.is_dialogue_active or GameManager.is_game_over:
		velocity = Vector3.ZERO
		return
	_attack_timer = maxf(0.0, _attack_timer - delta)
	if not is_on_floor():
		velocity.y -= _gravity * delta
	_sense_timer -= delta
	if _sense_timer <= 0.0:
		_sense_timer = 0.22
		_target = _find_target()
	var target: Node3D = _target if is_instance_valid(_target) else null
	var direction: Vector3 = Vector3.ZERO
	if target != null:
		direction = target.global_position - global_position
		direction.y = 0.0
		if direction.length() > 1.2:
			direction = direction.normalized()
			velocity.x = move_toward(velocity.x, direction.x * move_speed, 7.0 * delta)
			velocity.z = move_toward(velocity.z, direction.z * move_speed, 7.0 * delta)
			visualize_movement(direction)
		else:
			velocity.x = 0.0
			velocity.z = 0.0
			if _attack_timer <= 0.0:
				_attack_timer = 1.0
				AudioManager.play_at("enemy_attack",global_position,-6.0,20.0)
				if target.has_method("take_damage"):
					target.take_damage(attack_damage)
				var skin := get_node_or_null("ActorVisual")
				if skin != null:
					skin.perform_attack()
	else:
		velocity.x = move_toward(velocity.x, 0.0, 6.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 6.0 * delta)
	velocity += knockback_velocity
	knockback_velocity = knockback_velocity.move_toward(Vector3.ZERO, 18.0 * delta)
	move_and_slide()

func take_damage(amount: int) -> void:
	current_hp = maxi(0, current_hp - amount)
	if current_hp>0 and amount>0:
		AudioManager.play_at("enemy_hit",global_position,-10.0,22.0)
	knockback_velocity = -global_transform.basis.z * 3.0
	if current_hp <= 0:
		_die()

func _die() -> void:
	GameManager.register_kill()
	AudioManager.play_at("enemy_death",global_position,-6.0,24.0)
	PhysicsManager.spawn_debris(get_parent(), global_position, 3, 0.3, 3.0)
	queue_free()

func _find_target() -> Node3D:
	var best: Node3D = null
	var best_distance: float = 18.0
	var senses := preload("res://scripts/npc/monster_senses.gd")
	for candidate in senses.players(self,18.0):
		var distance: float = candidate.global_position.distance_to(global_position)
		if distance < best_distance and senses.clear(self,global_position+Vector3.UP,candidate.global_position+Vector3.UP):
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
