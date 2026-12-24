class_name LampovikEnemy
extends CharacterBody3D

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("lampoviki")

func take_damage(amount: int) -> void:
	pass
