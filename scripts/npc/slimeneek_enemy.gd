class_name SlimeneekEnemy
extends CharacterBody3D

var contamination_damage: int = 8

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("slimeneeks")

func take_damage(amount: int) -> void:
	pass

func apply_fire_damage(amount: int) -> void:
	queue_free()
