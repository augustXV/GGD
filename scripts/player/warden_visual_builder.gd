class_name WardenVisualBuilder
extends Node3D

## Процедурная 3D-модель Управдома (канон v19.0: без нашивок и повязок,
## брезентовая куртка, свитер с высоким горлом, кирзовые сапоги, наплечный фонарь и связка ключей).

var _left_leg: Node3D
var _right_leg: Node3D
var _left_knee: Node3D
var _right_knee: Node3D
var _left_arm: Node3D
var _right_arm: Node3D
var _torso: Node3D
var _head: Node3D
var _keys: Node3D
var _walk_phase: float = 0.0
var _crouch_blend: float = 0.0
var _owner_body: CharacterBody3D

func _ready() -> void:
	_owner_body = get_parent().get_parent() as CharacterBody3D
	_build_character_mesh()

func _build_character_mesh() -> void:
	var mat_jacket := _make_mat(Color(0.24, 0.27, 0.21), 0.92)    # Выцветший брезент / ватник
	var mat_sweater := _make_mat(Color(0.42, 0.38, 0.28), 0.95)   # Грубый шерстяной свитер
	var mat_pants := _make_mat(Color(0.18, 0.19, 0.20), 0.90)     # Тёмно-серые рабочие брюки
	var mat_boots := _make_mat(Color(0.11, 0.10, 0.09), 0.78)     # Пыльные кирзовые сапоги
	var mat_skin := _make_mat(Color(0.72, 0.58, 0.49), 0.75)      # Бледная кожа лица и кистей
	var mat_hair := _make_mat(Color(0.22, 0.19, 0.16), 0.88)      # Тёмно-русые волосы с проседью
	var mat_metal := _make_mat(Color(0.45, 0.47, 0.49), 0.35, 0.7) # Жесть фонаря, пряжка и ключи
	var mat_bag := _make_mat(Color(0.32, 0.29, 0.22), 0.94)       # Брезентовый вещмешок
	var mat_lens := _make_mat(Color(1.0, 0.92, 0.65), 0.2, 0.0, Color(1.0, 0.88, 0.45), 1.8)

	# 1. Ноги (шарниры от таза Y = 0.86)
	_left_leg = _create_leg(Vector3(-0.12, 0.86, 0.0), mat_pants, mat_boots)
	_right_leg = _create_leg(Vector3(0.12, 0.86, 0.0), mat_pants, mat_boots)

	# 2. Торс (слегка сутулый наклон вперёд)
	_torso = Node3D.new()
	_torso.name = "Torso"
	_torso.position = Vector3(0.0, 0.86, 0.0)
	_torso.rotation.x = deg_to_rad(-5.0)
	add_child(_torso)

	# Куртка-штормовка
	var chest := _add_box(_torso, Vector3(0.42, 0.56, 0.26), Vector3(0.0, 0.28, 0.0), mat_jacket)
	chest.name = "Jacket"
	# Полы куртки ниже пояса
	_add_box(_torso, Vector3(0.44, 0.18, 0.28), Vector3(0.0, 0.04, 0.0), mat_jacket)
	# Поднятый воротник и горловина свитера
	_add_box(_torso, Vector3(0.22, 0.10, 0.20), Vector3(0.0, 0.58, 0.01), mat_jacket)
	_add_cylinder(_torso, 0.085, 0.12, Vector3(0.0, 0.60, -0.01), mat_sweater)

	# Поясной ремень, пряжка и связка ключей справа
	_add_box(_torso, Vector3(0.45, 0.06, 0.29), Vector3(0.0, 0.12, 0.0), mat_boots)
	_add_box(_torso, Vector3(0.07, 0.07, 0.03), Vector3(0.0, 0.12, -0.15), mat_metal)
	_keys = Node3D.new()
	_keys.position = Vector3(0.23, 0.10, -0.04)
	_torso.add_child(_keys)
	_add_box(_keys, Vector3(0.03, 0.12, 0.02), Vector3(0.0, -0.06, 0.0), mat_metal)
	_add_box(_keys, Vector3(0.02, 0.10, 0.03), Vector3(0.01, -0.05, -0.01), mat_metal)

	# Респиратор на груди и вещмешок за спиной
	_add_box(_torso, Vector3(0.14, 0.10, 0.06), Vector3(0.0, 0.45, -0.14), mat_sweater)
	_add_box(_torso, Vector3(0.32, 0.38, 0.14), Vector3(0.0, 0.30, 0.18), mat_bag)

	# Наплечный советский фонарь на левом плече (смотрит вперёд по -Z)
	var lamp_body := _add_box(_torso, Vector3(0.11, 0.13, 0.15), Vector3(-0.19, 0.54, -0.10), mat_metal)
	lamp_body.name = "ShoulderLamp"
	lamp_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lamp_lens := _add_box(_torso, Vector3(0.09, 0.10, 0.02), Vector3(-0.19, 0.54, -0.18), mat_lens)
	lamp_lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 3. Голова и лицо
	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0.0, 0.66, -0.02)
	_torso.add_child(_head)

	_add_box(_head, Vector3(0.20, 0.24, 0.22), Vector3(0.0, 0.12, 0.0), mat_skin)
	# Волосы и затылок
	_add_box(_head, Vector3(0.215, 0.10, 0.235), Vector3(0.0, 0.21, 0.01), mat_hair)
	_add_box(_head, Vector3(0.21, 0.16, 0.08), Vector3(0.0, 0.13, 0.09), mat_hair)
	# Нос и надбровные дуги (читаемость взгляда сверху)
	_add_box(_head, Vector3(0.04, 0.06, 0.04), Vector3(0.0, 0.11, -0.12), mat_skin)
	_add_box(_head, Vector3(0.16, 0.025, 0.03), Vector3(0.0, 0.15, -0.11), mat_hair)

	# 4. Руки (шарниры в плечах)
	_left_arm = _create_arm(Vector3(-0.26, 0.50, 0.0), mat_jacket, mat_skin)
	_right_arm = _create_arm(Vector3(0.26, 0.50, 0.0), mat_jacket, mat_skin)
func _create_leg(hip_pos: Vector3, mat_pants: StandardMaterial3D, mat_boots: StandardMaterial3D) -> Node3D:
	var hip_pivot := Node3D.new()
	hip_pivot.position = hip_pos
	add_child(hip_pivot)
	_add_box(hip_pivot, Vector3(0.15, 0.44, 0.16), Vector3(0.0, -0.22, 0.0), mat_pants)

	var knee_pivot := Node3D.new()
	knee_pivot.position = Vector3(0.0, -0.44, 0.0)
	hip_pivot.add_child(knee_pivot)
	_add_box(knee_pivot, Vector3(0.14, 0.36, 0.15), Vector3(0.0, -0.18, 0.0), mat_boots)
	_add_box(knee_pivot, Vector3(0.15, 0.09, 0.23), Vector3(0.0, -0.37, -0.04), mat_boots)

	if hip_pos.x < 0.0:
		_left_knee = knee_pivot
	else:
		_right_knee = knee_pivot
	return hip_pivot

func _create_arm(shoulder_pos: Vector3, mat_jacket: StandardMaterial3D, mat_skin: StandardMaterial3D) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = shoulder_pos
	_torso.add_child(pivot)
	_add_box(pivot, Vector3(0.12, 0.30, 0.12), Vector3(0.0, -0.14, 0.0), mat_jacket)
	_add_box(pivot, Vector3(0.10, 0.24, 0.10), Vector3(0.0, -0.38, -0.02), mat_skin)
	return pivot

func _add_box(parent: Node3D, box_size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box_size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _make_mat(albedo: Color, rough: float, metallic: float = 0.0, emission: Color = Color.BLACK, emission_energy: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = rough
	mat.metallic = metallic
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emission_energy
	return mat

func _process(delta: float) -> void:
	if _owner_body == null:
		return
	var want_crouch: bool = bool(_owner_body.get("is_crouching"))
	_crouch_blend = lerpf(_crouch_blend, 1.0 if want_crouch else 0.0, 12.0 * delta)

	# Базовая высота таза при приседе опускается на 0.34 м, колени сгибаются
	var hip_y: float = lerpf(0.86, 0.52, _crouch_blend)
	var crouch_hip_angle: float = deg_to_rad(52.0) * _crouch_blend
	var crouch_knee_angle: float = deg_to_rad(-96.0) * _crouch_blend
	_left_leg.position.y = hip_y
	_right_leg.position.y = hip_y
	_torso.rotation.x = lerpf(deg_to_rad(-5.0), deg_to_rad(-20.0), _crouch_blend)

	var speed: float = Vector2(_owner_body.velocity.x, _owner_body.velocity.z).length()
	if speed > 0.25:
		_walk_phase += delta * clampf(speed * 2.2, 4.0, 14.0)
		var amp_scale: float = lerpf(1.0, 0.65, _crouch_blend)
		var swing: float = sin(_walk_phase) * clampf(speed * 0.09, 0.15, 0.65) * amp_scale
		_left_leg.rotation.x = crouch_hip_angle + swing
		_right_leg.rotation.x = crouch_hip_angle - swing
		if _left_knee != null:
			_left_knee.rotation.x = crouch_knee_angle - maxf(0.0, -swing) * 0.5
		if _right_knee != null:
			_right_knee.rotation.x = crouch_knee_angle - maxf(0.0, swing) * 0.5
		_left_arm.rotation.x = -swing * 0.75 + deg_to_rad(14.0) * _crouch_blend
		_right_arm.rotation.x = swing * 0.75 + deg_to_rad(14.0) * _crouch_blend
		_torso.position.y = hip_y + absf(cos(_walk_phase)) * (0.035 * amp_scale)
		_keys.rotation.z = sin(_walk_phase * 2.0) * 0.22
	else:
		_walk_phase += delta * 1.8
		_left_leg.rotation.x = lerpf(_left_leg.rotation.x, crouch_hip_angle, 10.0 * delta)
		_right_leg.rotation.x = lerpf(_right_leg.rotation.x, crouch_hip_angle, 10.0 * delta)
		if _left_knee != null:
			_left_knee.rotation.x = lerpf(_left_knee.rotation.x, crouch_knee_angle, 10.0 * delta)
		if _right_knee != null:
			_right_knee.rotation.x = lerpf(_right_knee.rotation.x, crouch_knee_angle, 10.0 * delta)
		_left_arm.rotation.x = lerpf(_left_arm.rotation.x, deg_to_rad(12.0) * _crouch_blend, 10.0 * delta)
		_right_arm.rotation.x = lerpf(_right_arm.rotation.x, deg_to_rad(12.0) * _crouch_blend, 10.0 * delta)
		_torso.position.y = hip_y + sin(_walk_phase) * 0.012
		_keys.rotation.z = lerpf(_keys.rotation.z, 0.0, 8.0 * delta)
