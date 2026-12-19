class_name PlayerController
extends CharacterBody3D

signal interaction_prompt_changed(prompt_text: String)

@export var config: PlayerConfig
@export var camera_rig: IsoCameraRig

@onready var visual_pivot: Node3D = $VisualPivot
@onready var flashlight: SpotLight3D = $VisualPivot/Flashlight
@onready var interaction_zone: Area3D = $VisualPivot/InteractionZone

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _current_target: Node = null

func _ready() -> void:
	assert(config != null, "Не назначен PlayerConfig в PlayerController!")
	if camera_rig == null:
		camera_rig = get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if camera_rig == null:
		camera_rig = _find_camera_rig(get_tree().current_scene)
	if camera_rig == null:
		push_warning("PlayerController: IsoCameraRig не найден на текущей сцене.")
	if interaction_zone != null:
		interaction_zone.body_entered.connect(_on_interactable_entered)
		interaction_zone.body_exited.connect(_on_interactable_exited)
		interaction_zone.area_entered.connect(_on_interactable_entered)
		interaction_zone.area_exited.connect(_on_interactable_exited)

func _unhandled_input(event: InputEvent) -> void:
	if DialogueManager.is_dialogue_active:
		return
	if event.is_action_pressed("toggle_flashlight"):
		flashlight.visible = not flashlight.visible
	elif event.is_action_pressed("interact") and is_instance_valid(_current_target):
		_current_target.interact(self)

func _physics_process(delta: float) -> void:
	if DialogueManager.is_dialogue_active or camera_rig == null:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	_handle_movement(delta)
	_handle_aim_rotation(delta)
	move_and_slide()

func _handle_movement(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var cam_basis: Basis = camera_rig.global_transform.basis
	var forward: Vector3 = Vector3(cam_basis.z.x, 0.0, cam_basis.z.z).normalized()
	var right: Vector3 = Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
	var direction: Vector3 = (right * input_dir.x + forward * input_dir.y).normalized()

	if direction != Vector3.ZERO:
		velocity.x = move_toward(velocity.x, direction.x * config.move_speed, config.acceleration * delta)
		velocity.z = move_toward(velocity.z, direction.z * config.move_speed, config.acceleration * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, config.acceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, config.acceleration * delta)

func _handle_aim_rotation(delta: float) -> void:
	var camera: Camera3D = camera_rig.get_active_camera()
	if camera == null:
		return

	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var ray_origin: Vector3 = camera.project_ray_origin(mouse_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(mouse_pos)

	var aim_plane: Plane = Plane(Vector3.UP, visual_pivot.global_position.y)
	var hit_point: Variant = aim_plane.intersects_ray(ray_origin, ray_dir)

	if hit_point != null:
		var look_target: Vector3 = hit_point as Vector3
		var direction: Vector3 = (look_target - visual_pivot.global_position)
		direction.y = 0.0

		if direction.length_squared() > 0.001:
			var target_angle: float = atan2(-direction.x, -direction.z)
			visual_pivot.rotation.y = lerp_angle(visual_pivot.rotation.y, target_angle, config.rotation_speed * delta)

func _on_interactable_entered(node: Node3D) -> void:
	if node.has_method("interact") and node.has_method("get_prompt_text"):
		_set_current_interactable(node)

func _on_interactable_exited(node: Node3D) -> void:
	if node == _current_target:
		_set_current_interactable(null)

func _set_current_interactable(target: Node) -> void:
	if is_instance_valid(_current_target) and _current_target.has_signal("prompt_changed") and _current_target.prompt_changed.is_connected(_on_target_prompt_updated):
		_current_target.prompt_changed.disconnect(_on_target_prompt_updated)
	_current_target = target
	if is_instance_valid(_current_target):
		if _current_target.has_signal("prompt_changed"):
			_current_target.prompt_changed.connect(_on_target_prompt_updated)
		interaction_prompt_changed.emit(_current_target.get_prompt_text())
	else:
		interaction_prompt_changed.emit("")

func _on_target_prompt_updated(new_text: String) -> void:
	interaction_prompt_changed.emit(new_text)

func _find_camera_rig(node: Node) -> IsoCameraRig:
	if node is IsoCameraRig:
		return node as IsoCameraRig
	for child: Node in node.get_children():
		var found: IsoCameraRig = _find_camera_rig(child)
		if found != null:
			return found
	return null
