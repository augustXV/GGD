class_name AnomalyZone
extends Area3D

@export var contamination_per_sec: float = 4.0
@export var slow_mult: float = 0.5

var _player_inside: bool = false
var _contam_acc: float = 0.0
var _warned: bool = false

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _process(delta: float) -> void:
	if not _player_inside or GameManager.is_game_over:
		return
	_contam_acc += contamination_per_sec * delta
	if _contam_acc >= 1.0:
		var amount: int = int(_contam_acc)
		_contam_acc -= float(amount)
		var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
		if player != null:
			player.add_contamination(amount)

func _on_body_entered(body: Node3D) -> void:
	if body is PlayerController:
		var player: PlayerController = body as PlayerController
		_player_inside = true
		player.slow_mult = slow_mult
		if not _warned:
			_warned = true
			EconomyManager.status_message.emit("Споровая плесень! Она замедляет вас и поднимает Фон.")

func _on_body_exited(body: Node3D) -> void:
	if body is PlayerController:
		var player: PlayerController = body as PlayerController
		_player_inside = false
		player.slow_mult = 1.0
