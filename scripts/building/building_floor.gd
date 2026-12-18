class_name BuildingFloor
extends Node3D

@export var building_config: BuildingConfig
@export var floor_index: int = 0
@export var floor_display_name: String = "Этаж 401"

func _ready() -> void:
	assert(building_config != null, "Не назначен BuildingConfig в BuildingFloor!")

func update_visibility(active_camera_floor: int) -> void:
	# Показываем только тот этаж, на который сейчас смотрит камера (остальные скрываем, чтобы не попадали в кадр)
	visible = (floor_index == active_camera_floor)
