class_name AnomalyZone
extends Area3D

@export var contamination_per_sec: float = 4.0
@export var slow_mult: float = 0.5
@export var cold_damage_per_sec: float = 0.0

var _inside: Dictionary = {}

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _process(delta: float) -> void:
	if GameManager.is_game_over:
		return
	for id: int in _inside.keys():
		var player := instance_from_id(id) as PlayerController if is_instance_id_valid(id) else null
		if not is_instance_valid(player):
			_inside.erase(id)
			continue
		var accrued := float(_inside[id]) + (cold_damage_per_sec if cold_damage_per_sec > 0.0 else contamination_per_sec) * delta
		var amount := int(accrued)
		_inside[id] = accrued - float(amount)
		if amount > 0:
			if cold_damage_per_sec > 0.0:
				player.take_damage(amount)
			else:
				player.add_contamination(amount)

func _on_body_entered(body: Node3D) -> void:
	var player := body as PlayerController
	if player != null:
		player.set_meta("field_hazard_count", int(player.get_meta("field_hazard_count", 0)) + 1)
		_inside[player.get_instance_id()] = 0.0
		player.slow_mult = minf(player.slow_mult, slow_mult)
		EconomyManager.status_message.emit("Обледенение: от холода теряется здоровье!" if cold_damage_per_sec > 0.0 else "Споровый очаг: Фон растёт, движение затруднено.")

func _on_body_exited(body: Node3D) -> void:
	var player := body as PlayerController
	if player != null:
		_inside.erase(player.get_instance_id())
		var count := maxi(0, int(player.get_meta("field_hazard_count", 1)) - 1)
		player.set_meta("field_hazard_count", count)
		if count == 0:
			player.slow_mult = 1.0
