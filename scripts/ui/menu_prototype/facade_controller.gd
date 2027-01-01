extends Node3D

signal distant_signal

const G = preload("res://scripts/ui/menu_prototype/geometry.gd")
const FACADE = preload("res://assets/ui/menu_prototype/facade_hd.jpg")
const FACADE_LOW = preload("res://assets/ui/menu_prototype/facade.png")
const LIGHTING = preload("res://assets/ui/menu_prototype/facade_lighting.gdshader")
@export_range(0.25, 4.0) var event_interval_scale := 1.0

var levels := PackedFloat32Array()
var goals := PackedFloat32Array()
var steam: Array[Sprite3D] = []
var shader: ShaderMaterial
var clocks := [12.0, 18.0, 35.0, 23.0, 14.0, 130.0, 180.0]
var steam_age := 99.0
var silhouette_age := 99.0
var silhouette_index := -1
var blackout := 0.0

func _ready() -> void:
	var pixels := [Vector2(90,115), Vector2(520,115), Vector2(700,115), Vector2(1084,115),
		Vector2(1247,115), Vector2(90,330), Vector2(520,330), Vector2(700,330),
		Vector2(1084,330), Vector2(1247,330), Vector2(90,545), Vector2(520,545),
		Vector2(700,545), Vector2(1084,545), Vector2(1247,545), Vector2(520,760),
		Vector2(700,760), Vector2(1084,760)]
	var panes := PackedVector4Array()
	for p: Vector2 in pixels:
		panes.append(Vector4(p.x / 1672.0, p.y / 941.0, 40.0 / 1672.0, 46.0 / 941.0))
		levels.append(0.0)
		goals.append(0.0)
	shader = ShaderMaterial.new()
	shader.shader = LIGHTING
	shader.set_shader_parameter("facade", FACADE)
	shader.set_shader_parameter("panes", panes)
	for i in [2, 6, 10, 14]:
		goals[i] = 0.55
		levels[i] = 0.55
	shader.set_shader_parameter("levels", levels)
	G.quad(self, Vector3(0, 3, -15), Vector2(32, 18), shader)
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.68, 0.72, 0.68, 0.27))
	gradient.set_color(1, Color(0.68, 0.72, 0.68, 0.0))
	var puff := GradientTexture2D.new()
	puff.gradient = gradient
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(1, 0.5)
	for i in 7:
		var s := Sprite3D.new()
		s.texture = puff
		s.pixel_size = 0.018
		s.visible = false
		add_child(s)
		steam.append(s)
	for i in clocks.size():
		clocks[i] *= event_interval_scale

func _process(delta: float) -> void:
	for i in clocks.size():
		clocks[i] -= delta
		if clocks[i] <= 0.0:
			match i:
				0:
					goals[randi_range(0, goals.size() - 1)] = randf_range(0.55, 0.85)
					clocks[i] = randf_range(8, 25)
				1:
					goals[randi_range(0, goals.size() - 1)] = 0.0
					clocks[i] = randf_range(10, 35)
				2:
					silhouette_index = randi_range(0, goals.size() - 1)
					goals[silhouette_index] = 0.70
					silhouette_age = 0.0
					clocks[i] = randf_range(25, 70)
				3:
					var k := randi_range(0, goals.size() - 1)
					if goals[k] > 0:
						levels[k] = 0.0
					clocks[i] = randf_range(15, 45)
				4:
					steam_age = 0.0
					clocks[i] = randf_range(8, 20)
				5:
					blackout = 4.0
					clocks[i] = randf_range(90, 240)
				6:
					distant_signal.emit()
					clocks[i] = randf_range(160, 260)
			clocks[i] *= event_interval_scale
	blackout = maxf(0.0, blackout - delta)
	for i in levels.size():
		var target := 0.0 if blackout > 0.0 and i % 5 == 0 else goals[i]
		levels[i] = move_toward(levels[i], target, delta * 0.5)
	silhouette_age += delta
	shader.set_shader_parameter("levels", levels)
	shader.set_shader_parameter("silhouette", silhouette_index)
	shader.set_shader_parameter("silhouette_alpha", maxf(0.0, 1.0 - silhouette_age / 4.0))
	steam_age += delta
	for i in steam.size():
		var age := steam_age - i * 0.27
		var s := steam[i]
		s.visible = age > 0.0 and age < 3.3
		if s.visible:
			s.position = Vector3(6.1 + age * 0.46, 5.0 + age * 0.34, -14.75 + age * 0.025)
			s.scale = Vector3.ONE * (0.6 + age * 0.70)
			s.modulate.a = sin(age / 3.3 * PI) * 0.46

func set_quality(high: bool) -> void:
	if shader:
		shader.set_shader_parameter("facade", FACADE if high else FACADE_LOW)
