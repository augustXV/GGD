class_name EnemySpawner
extends Node3D

const ENEMY_CONFIG_PATH := "res://data/default_enemy_config.tres"

@export var enemy_scene: PackedScene
@export var config: EnemyConfig

var _timer: float = 0.0

func _ready() -> void:
	assert(enemy_scene != null, "Не назначен enemy_scene в EnemySpawner!")
	if config == null:
		config = load(ENEMY_CONFIG_PATH) as EnemyConfig
	assert(config != null, "Не найден EnemyConfig: " + ENEMY_CONFIG_PATH)
	_timer = config.initial_spawn_delay

func _process(delta: float) -> void:
	if GameManager.is_game_over:
		return
	if GameManager.current_phase != GameManager.Phase.DAY:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = config.spawn_interval
	if get_tree().get_nodes_in_group("enemies").size() >= config.max_alive:
		return

	var spawn_pos: Vector3 = global_position
	var points: Array[Node3D] = []
	for child: Node in get_children():
		if child is Marker3D:
			points.append(child as Marker3D)
	if not points.is_empty():
		spawn_pos = points[randi() % points.size()].global_position

	var enemy: PossessedEnemy = enemy_scene.instantiate() as PossessedEnemy
	get_parent().add_child(enemy)
	enemy.global_position = spawn_pos
