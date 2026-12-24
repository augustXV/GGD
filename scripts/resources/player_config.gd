class_name PlayerConfig
extends Resource

@export_group("Движение")
@export var move_speed: float = 5.0
@export var sprint_speed_mult: float = 1.65
@export var crouch_speed_mult: float = 0.55
@export var sprint_noise_radius: float = 12.0
@export var acceleration: float = 25.0
@export var rotation_speed: float = 15.0

@export_group("Изометрическая камера")
@export var camera_follow_speed: float = 8.0
@export var floor_transition_duration: float = 0.45
@export var raycast_length: float = 1000.0
@export var zoom_min_size: float = 10.0
@export var zoom_max_size: float = 36.0
@export var zoom_step: float = 2.2
@export var zoom_lerp_speed: float = 10.0
