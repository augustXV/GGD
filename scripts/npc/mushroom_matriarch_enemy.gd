class_name MushroomMatriarchEnemy
extends CharacterBody3D

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("mushroom_matriarchs")

func take_damage(amount: int) -> void:
	_spore_burst()

func _spore_burst() -> void:
	for node: Node in get_tree().get_nodes_in_group("player"):
		var player: PlayerController = node as PlayerController
		if player != null and player.global_position.distance_to(global_position) <= 8.0:
			player.add_contamination(20)
	queue_free()
