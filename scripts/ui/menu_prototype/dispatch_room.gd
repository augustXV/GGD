extends Node3D

const G = preload("res://scripts/ui/menu_prototype/geometry.gd")
const DESK = preload("res://assets/ui/menu_prototype/desk.png")
const PAPER = preload("res://assets/ui/menu_prototype/paper.png")
const METAL = preload("res://assets/ui/menu_prototype/metal.png")

var lamp: SpotLight3D
var glass: StandardMaterial3D
var tea_steam: Array[Sprite3D] = []

func _ready() -> void:
	var iron := G.material(Color.WHITE, METAL, 0.68, 0.55)
	var black := G.material(Color("242a27"), null, 0.65, 0.30)
	var brass := G.material(Color("937444"), null, 0.42, 0.75)
	var green := G.material(Color("ffffff"), DESK, 0.78)
	var enamel := G.material(Color("c0ceaa"), METAL, 0.58, 0.40)
	var paper := G.material(Color("ffffff"), PAPER, 0.93)
	var wall := G.material(Color("c2c5b6"), preload("res://assets/textures/polyhaven/painted_plaster_wall_albedo.jpg"), 0.90)
	wall.normal_enabled = true
	wall.normal_texture = preload("res://assets/textures/polyhaven/painted_plaster_wall_normal.jpg")
	wall.normal_scale = 0.45
	wall.uv1_scale = Vector3(5, 2, 1)
	var wood := G.material(Color("b7a18d"), preload("res://assets/textures/polyhaven/rosewood_veneer_02_albedo.jpg"), 0.55)
	wood.normal_enabled = true
	wood.normal_texture = preload("res://assets/textures/polyhaven/rosewood_veneer_02_normal.jpg")
	wood.normal_scale = 0.35
	wood.uv1_scale = Vector3(2, 1, 1)
	var dark := G.material(Color("677263"), METAL, 0.85)

	# The window is a real opening: the camera travels through it, not through a picture.
	G.box(self, Vector3(0, 0.55, -3.02), Vector3(13, 1.85, 0.32), wall)
	G.box(self, Vector3(0, 4.65, -3.02), Vector3(13, 0.75, 0.32), wall)
	for x in [-4.95, 4.95]:
		G.box(self, Vector3(x, 2.9, -3.02), Vector3(3.5, 3.0, 0.32), wall)
	for x in [-3.20, 3.20]:
		G.box(self, Vector3(x, 2.88, -2.81), Vector3(0.16, 3.15, 0.30), enamel)
	for x in [-1.06, 1.06]:
		G.box(self, Vector3(x, 2.88, -2.80), Vector3(0.075, 2.91, 0.19), enamel)
	G.box(self, Vector3(0, 3.92, -2.80), Vector3(6.35, 0.065, 0.18), enamel)
	for y in [1.39, 4.36]:
		G.box(self, Vector3(0, y, -2.81), Vector3(6.55, 0.16, 0.30), enamel)
	G.box(self, Vector3(0, 1.32, -2.66), Vector3(6.8, 0.13, 0.64), wood)
	var panel := wall.duplicate() as StandardMaterial3D
	panel.albedo_color = Color("778271")
	G.box(self, Vector3(0, 1.02, -2.84), Vector3(12.85, 0.40, 0.035), panel)
	G.box(self, Vector3(0, 1.22, -2.81), Vector3(12.85, 0.035, 0.05), wood)
	for x in [-3.2, 3.2]:
		for y in [1.57, 4.18]:
			G.sphere(self, Vector3(x, y, -2.63), Vector3(0.045, 0.045, 0.025), brass)
	glass = G.material(Color(0.65, 0.73, 0.71, 0.025), null, 0.18)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pane := G.quad(self, Vector3(0, 2.87, -2.94), Vector2(6.27, 2.82), glass)
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Desk, inset felt and metal lip.
	G.bevel_box(self, Vector3(0, 0.68, 0.05), Vector3(6.50, 0.18, 3.92), dark, 0.035)
	G.bevel_box(self, Vector3(0, 0.754, 0.05), Vector3(6.46, 0.045, 3.89), wood, 0.02)
	G.bevel_box(self, Vector3(0, 0.775, 0.05), Vector3(6.03, 0.055, 3.47), green, 0.018)
	for z in [-1.72, 1.82]:
		G.box(self, Vector3(0, 0.779, z), Vector3(6.15, 0.005, 0.012), brass)
	for x in [-3.07, 3.07]:
		G.box(self, Vector3(x, 0.779, 0.05), Vector3(0.012, 0.005, 3.54), brass)
	G.box(self, Vector3(0, 1.20, -2.83), Vector3(12.8, 0.035, 0.07), iron)
	G.box(self, Vector3(0, 0.68, 2.02), Vector3(6.5, 0.08, 0.04), iron)

	# Adjustable enamel desk lamp.
	G.cylinder(self, Vector3(-2.28, 0.84, -0.90), 0.31, 0.34, 0.08, black)
	G.cylinder(self, Vector3(-2.28, 0.91, -0.90), 0.13, 0.24, 0.09, enamel)
	G.cylinder(self, Vector3(-2.28, 1.28, -0.90), 0.035, 0.043, 0.70, iron)
	var arm := G.cylinder(self, Vector3(-2.02, 1.65, -0.90), 0.033, 0.033, 0.61, iron)
	arm.rotation.z = -0.95
	G.sphere(self, Vector3(-1.77, 1.85, -0.90), Vector3(0.12, 0.12, 0.12), brass)
	var shade := SphereMesh.new()
	shade.is_hemisphere = true
	shade.radius = 0.31
	shade.height = 0.40
	shade.radial_segments = 48
	shade.rings = 16
	var shade_mat := enamel.duplicate() as StandardMaterial3D
	shade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	G.mesh(self, shade, Vector3(-1.72, 1.635, -0.90), shade_mat)
	var rim := TorusMesh.new()
	rim.outer_radius = 0.315
	rim.inner_radius = 0.298
	G.mesh(self, rim, Vector3(-1.72, 1.635, -0.90), brass)
	G.cylinder(self, Vector3(-1.72, 1.83, -0.90), 0.065, 0.09, 0.06, brass)
	G.cylinder(self, Vector3(-2.28, 1.04, -0.90), 0.055, 0.055, 0.045, brass)
	var bulb := G.material(Color("ffcd80"))
	bulb.emission_enabled = true
	bulb.emission = Color("ffbc68")
	bulb.emission_energy_multiplier = 1.6
	G.sphere(self, Vector3(-1.72, 1.635, -0.90), Vector3(0.16, 0.07, 0.16), bulb)
	lamp = SpotLight3D.new()
	lamp.position = Vector3(-1.70, 1.61, -0.87)
	lamp.light_color = Color("ffbd72")
	lamp.light_energy = 4.2
	lamp.spot_range = 5.0
	lamp.spot_angle = 65.0
	lamp.shadow_enabled = true
	lamp.shadow_bias = 0.04
	add_child(lamp)
	lamp.look_at(Vector3(0.0, 0.8, 0.1), Vector3.UP)

	# Faceted tea glass in a metal holder.
	var tea := G.material(Color("95541d"), null, 0.28, 0.08)
	var clear := G.material(Color(0.75, 0.82, 0.75, 0.075), null, 0.18)
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	G.cylinder(self, Vector3(2.55, 0.84, -1.13), 0.16, 0.17, 0.06, brass)
	G.cylinder(self, Vector3(2.55, 1.02, -1.13), 0.11, 0.12, 0.30, tea)
	G.cylinder(self, Vector3(2.55, 1.03, -1.13), 0.13, 0.14, 0.34, clear)
	G.cylinder(self, Vector3(2.55, 0.90, -1.13), 0.15, 0.15, 0.055, brass)
	for i in 8:
		var a := TAU * i / 8.0
		G.cylinder(self, Vector3(2.55 + cos(a) * 0.14, 1.02, -1.13 + sin(a) * 0.14), 0.012, 0.012, 0.22, brass)
	var steam_gradient := Gradient.new()
	steam_gradient.set_color(0, Color(0.85, 0.83, 0.73, 0.11))
	steam_gradient.set_color(1, Color(0.85, 0.83, 0.73, 0.0))
	var steam_tex := GradientTexture2D.new()
	steam_tex.gradient = steam_gradient
	steam_tex.fill = GradientTexture2D.FILL_RADIAL
	steam_tex.fill_from = Vector2(0.5, 0.5)
	steam_tex.fill_to = Vector2(1, 0.5)
	for i in 4:
		var puff := Sprite3D.new()
		puff.texture = steam_tex
		puff.pixel_size = 0.0022
		add_child(puff)
		tea_steam.append(puff)
	var handle := G.mesh(self, TorusMesh.new(), Vector3(2.73, 1.01, -1.13), brass)
	handle.scale = Vector3(0.10, 0.10, 0.10)
	handle.rotation.x = PI / 2.0

	# Paperwork stays to the sides of the two dossiers.
	var sheet := G.box(self, Vector3(-2.45, 0.818, 0.75), Vector3(0.64, 0.018, 0.87), paper)
	sheet.rotation.y = -0.13
	G.label(self, "ЖУРНАЛ СМЕНЫ", Vector3(-2.45, 0.835, 0.60), 35, Color("564a37"), 0.0011).rotation.y = -0.13
	var notebook := G.bevel_box(self, Vector3(2.47, 0.85, 0.85), Vector3(0.56, 0.10, 0.73), dark, 0.015)
	notebook.rotation.y = 0.10
	G.label(self, "ЖУРНАЛ", Vector3(2.47, 0.907, 0.83), 28, Color("b5a184"), 0.0012)
	# Keys and a small ring stay clear of the interactive dossiers.
	var ring := G.mesh(self, TorusMesh.new(), Vector3(-2.03, 0.825, 1.20), brass)
	ring.scale = Vector3.ONE * 0.075
	for i in 2:
		var key := G.bevel_box(self, Vector3(-1.93 + i * 0.06, 0.825, 1.29 + i * 0.04), Vector3(0.035, 0.018, 0.17), brass, 0.008)
		key.rotation.y = -0.45 + i * 0.3
	var pencil := G.cylinder(self, Vector3(-2.50, 0.88, 1.32), 0.022, 0.022, 0.60, brass)
	pencil.rotation.z = PI / 2.0
	var pad := G.box(self, Vector3(2.35, 0.84, -0.48), Vector3(0.38, 0.09, 0.27), black)
	pad.rotation.y = 0.08
	G.box(self, Vector3(2.35, 0.895, -0.48), Vector3(0.32, 0.018, 0.22), G.material(Color("39334a")))

func set_motion_light(t: float) -> void:
	if lamp:
		lamp.light_energy = 4.2 * (1.0 - 0.012 * maxf(0.0, sin(t * 2.9) * sin(t * 0.63)))
	for i in tea_steam.size():
		var a := fposmod(t * 0.16 + i * 0.25, 1.0)
		tea_steam[i].position = Vector3(2.55 + sin(t * 1.4 + i * 1.8) * 0.035, 1.18 + a * 0.42, -1.13)
		tea_steam[i].scale = Vector3(0.7 + a, 0.9 + a * 1.8, 1)
		tea_steam[i].modulate.a = sin(a * PI) * 0.48
