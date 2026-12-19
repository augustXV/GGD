class_name BuildingFloor
extends Node3D

@export var building_config: BuildingConfig
@export var floor_display_name: String = "Этаж 401"

var floor_index: int = 0

func _ready() -> void:
	assert(building_config != null, "Не назначен BuildingConfig в BuildingFloor!")

func setup_floor(index: int) -> void:
	floor_index = index

func update_visibility(active_camera_floor: int) -> void:
	# Скрываем этажи строго выше активного, чтобы потолки не закрывали обзор,
	# но оставляем видимыми текущий и нижние этажи (для обзора в лестничный пролёт).
	visible = (floor_index <= active_camera_floor)
