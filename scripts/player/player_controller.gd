class_name PlayerController
extends CharacterBody3D

@export var config: PlayerConfig
@export var camera_rig: IsoCameraRig

@onready var visual_pivot: Node3D = $VisualPivot
@onready var flashlight: SpotLight3D = $VisualPivot/Flashlight

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	assert(config != null, "Не назначен PlayerConfig в PlayerController!")
	assert(camera_rig != null, "Не назначен IsoCameraRig в PlayerController!")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_flashlight"):
		flashlight.visible = not flashlight.visible


func _physics_process(delta: float) -> void:
	_apply_gravity(delta)
	_handle_movement(delta)
	_handle_aim_rotation(delta)
	move_and_slide()


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta


func _handle_movement(delta: float) -> void:
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var cam: Camera3D = camera_rig.get_active_camera()
	
	# Берём базис камеры и проецируем его на горизонтальную плоскость, чтобы WASD совпадал с изометрией
	var cam_basis: Basis = cam.global_transform.basis
	var forward: Vector3 = Vector3(cam_basis.z.x, 0.0, cam_basis.z.z).normalized()
	var right: Vector3 = Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
	
	var move_direction: Vector3 = (forward * input_dir.y + right * input_dir.x).normalized()
	var target_velocity: Vector3 = move_direction * config.move_speed
	
	velocity.x = move_toward(velocity.x, target_velocity.x, config.acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, config.acceleration * delta)


func _handle_aim_rotation(delta: float) -> void:
	var cam: Camera3D = camera_rig.get_active_camera()
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	
	var ray_origin: Vector3 = cam.project_ray_origin(mouse_pos)
	var ray_dir: Vector3 = cam.project_ray_normal(mouse_pos)
	
	# Математическая плоскость на уровне груди персонажа (без лишних физических коллайдеров)
	var aim_plane: Plane = Plane(Vector3.UP, visual_pivot.global_position.y)
	var intersection: Variant = aim_plane.intersects_ray(ray_origin, ray_dir)
	
	if intersection is Vector3:
		var look_target: Vector3 = intersection as Vector3
		var direction: Vector3 = (look_target - visual_pivot.global_position).normalized()
		direction.y = 0.0
		
		if direction.length_squared() > 0.001:
			var target_angle: float = atan2(-direction.x, -direction.z)
			visual_pivot.rotation.y = lerp_angle(visual_pivot.rotation.y, target_angle, config.rotation_speed * delta)
