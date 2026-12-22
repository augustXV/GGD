class_name StairBreachSpawner
extends Node3D

const CONFIG_PATH := "res://data/default_floor_layout_config.tres"
const ENEMY_SCENE_PATH := "res://scenes/enemy_possessed.tscn"

var _config: FloorLayoutConfig
var _timer: float = 0.0

func _ready() -> void:
	_config = load(CONFIG_PATH) as FloorLayoutConfig
	assert(_config != null, "Не найден FloorLayoutConfig: " + CONFIG_PATH)
	GameManager.phase_changed.connect(_on_phase_changed)

func _on_phase_changed(phase: int, _day: int) -> void:
	if phase == GameManager.Phase.SAMOSBOR:
		_timer = _config.stair_spawn_interval
		_spawn_wave()

func _process(delta: float) -> void:
	if GameManager.is_game_over or GameManager.current_phase != GameManager.Phase.SAMOSBOR:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = _config.stair_spawn_interval
		_spawn_wave()

func _spawn_wave() -> void:
	var floor_node: BuildingFloor = FloorLayout.get_floor_of(self)
	var alive: int = 0
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var enemy: PossessedEnemy = node as PossessedEnemy
		if enemy != null and floor_node != null and enemy.get_floor_index() == floor_node.floor_index:
			alive += 1
	var enemy_scene: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	var spawned: int = 0
	for i: int in range(_config.stair_spawn_count):
		if alive + spawned >= _config.stair_spawn_max:
			break
		var enemy: PossessedEnemy = enemy_scene.instantiate() as PossessedEnemy
		get_parent().add_child(enemy)
		enemy.global_position = global_position + Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-0.5, 0.5))
		spawned += 1
	if spawned > 0:
		EconomyManager.status_message.emit("Из лестничного завала лезут Одержимые!")
