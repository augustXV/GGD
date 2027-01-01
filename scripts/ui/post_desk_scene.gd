extends Node3D

const G := preload("res://scripts/ui/menu_prototype/geometry.gd")
const Radio := preload("res://scripts/visual/post_radio.gd")
const DESK := preload("res://assets/ui/menu_prototype/desk.png")
const PAPER := preload("res://assets/ui/menu_prototype/paper.png")
const METAL := preload("res://assets/ui/menu_prototype/metal.png")
var camera: Camera3D
var radio
var pose := 0.0
var _aspect := 16.0 / 9.0

func _ready() -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("141d19")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("ded2bb")
	env.ambient_light_energy = 0.85
	world.environment = env
	add_child(world)
	var key := DirectionalLight3D.new()
	key.light_color = Color("b8cbd1")
	key.light_energy = 0.78
	key.rotation_degrees = Vector3(-48, -35, 0)
	key.shadow_enabled = true
	add_child(key)
	var green := G.material(Color.WHITE, DESK, 0.78)
	var iron := G.material(Color("a5ad91"), METAL, 0.65, 0.38)
	var black := G.material(Color("242a25"), METAL, 0.71, 0.25)
	var brass := G.material(Color("958153"), null, 0.48, 0.65)
	var paper := G.material(Color("fff8ed"), PAPER, 0.94)
	paper.emission_enabled = true
	paper.emission = Color("d5b88b")
	paper.emission_energy_multiplier = 0.16
	var edge := G.material(Color("ad956a"), PAPER, 0.98)
	var leather := G.material(Color("674832"), METAL, 0.83)
	var plaster := G.material(Color("a9b4ad"), preload("res://assets/textures/polyhaven/painted_plaster_wall_albedo.jpg"), 0.89)
	var paint := G.material(Color("60786c"), METAL, 0.83)
	G.bevel_box(self, Vector3(0,-0.09,0), Vector3(4.4,0.14,2.8), black, 0.035)
	G.bevel_box(self, Vector3(0,-0.025,0), Vector3(4.3,0.05,2.7), green, 0.018)
	G.box(self, Vector3(0,0.78,-1.18), Vector3(5.4,1.8,0.18), plaster)
	G.box(self, Vector3(0,0.25,-1.07), Vector3(5.4,0.63,0.035), paint)
	G.box(self, Vector3(0,0.58,-1.05), Vector3(5.4,0.025,0.04), iron)
	# The door and wall stay behind the same desk in both views.
	G.bevel_box(self, Vector3(0.96,0.76,-1.03), Vector3(0.91,1.52,0.16), black, 0.025)
	G.bevel_box(self, Vector3(0.96,0.76,-0.93), Vector3(0.80,1.42,0.10), paint, 0.025)
	var wheel := TorusMesh.new()
	wheel.inner_radius = 0.105
	wheel.outer_radius = 0.13
	var handle := G.mesh(self, wheel, Vector3(0.95,0.72,-0.85), iron)
	handle.rotation.x = PI / 2
	Radio.face(self, "ГЕРМОДВЕРЬ", Vector3(0.96,1.22,-0.87), 0.045, Color("c9b27e"))
	Radio.face(self, "ПОСТ 42", Vector3(0.60,1.05,-1.075), 0.085, Color("a76e4e"))
	radio = Radio.new()
	radio.position = Vector3(-0.20,0.008,-0.43)
	add_child(radio)
	radio.set_pending(true)
	radio.set_process(false)
	# Layered cover, page edges and two slightly separated leaves.
	G.bevel_box(self, Vector3(0,0.020,0.19), Vector3(1.43,0.035,0.79), leather, 0.012)
	for side in [-1, 1]:
		var x: float = side * 0.355
		for layer in 4:
			G.bevel_box(self, Vector3(x,0.040 + layer*0.008,0.19), Vector3(0.68,0.007,0.744), edge, 0.002)
		G.bevel_box(self, Vector3(x,0.070,0.19), Vector3(0.69,0.010,0.746), edge, 0.004)
		_page_surface(side, paper)
	G.box(self, Vector3(0,0.078,0.19), Vector3(0.014,0.012,0.735), leather)
	for i in 8:
		G.box(self, Vector3(0,0.085,-0.12+i*0.085), Vector3(0.025,0.003,0.006), edge)
	var pencil := G.cylinder(self, Vector3(0.49,0.065,-0.24), 0.012, 0.012, 0.43, G.material(Color("a25a34"), METAL))
	pencil.rotation.z = PI / 2
	pencil.rotation.y = -0.08
	var tip := G.cylinder(self, Vector3(0.71,0.065,-0.24), 0.002, 0.012, 0.045, brass)
	tip.rotation.z = -PI / 2
	# Enamel task lamp, warm pool on the paper, cool room fill.
	G.cylinder(self, Vector3(-1.02,0.036,-0.47), 0.15, 0.18, 0.06, black)
	G.cylinder(self, Vector3(-1.02,0.35,-0.47), 0.025, 0.025, 0.60, iron)
	var shade := SphereMesh.new()
	shade.is_hemisphere = true
	shade.radius = 0.20
	shade.height = 0.22
	G.mesh(self, shade, Vector3(-0.93,0.65,-0.40), paint)
	var glow := G.material(Color("ffbd72"))
	glow.emission_enabled = true
	glow.emission = Color("ffb45d")
	glow.emission_energy_multiplier = 1.8
	G.sphere(self, Vector3(-0.93,0.65,-0.40), Vector3(0.10,0.06,0.10), glow)
	var light := SpotLight3D.new()
	light.position = Vector3(-0.91,0.64,-0.39)
	light.light_color = Color("ffc582")
	light.light_energy = 2.2
	light.spot_angle_attenuation = 1.7
	light.spot_range = 3.0
	light.spot_angle = 65.0
	light.shadow_enabled = true
	add_child(light)
	light.look_at(Vector3(0,0.07,0.17))
	# Tea glass sits outside the writing area.
	G.cylinder(self, Vector3(0.91,0.045,0.23), 0.11, 0.12, 0.07, brass)
	G.cylinder(self, Vector3(0.91,0.15,0.23), 0.078, 0.069, 0.19, G.material(Color("965a28")))
	camera = Camera3D.new()
	camera.near = 0.04
	camera.far = 12.0
	add_child(camera)
	camera.make_current()
	set_pose(0.0)

func set_pose(value: float, aspect := 16.0 / 9.0) -> void:
	pose = clampf(value, 0.0, 1.0)
	_aspect = maxf(aspect, 0.5)
	if not is_instance_valid(camera): return
	var e := smoothstep(0.0, 1.0, pose)
	var eye := Vector3(0.85,0.84,1.50).lerp(Vector3(0,1.52,0.30), e)
	var target := Vector3(0.38,0.28,-0.13).lerp(Vector3(0,0.07,0.19), e)
	camera.position = eye
	camera.look_at(target)
	var base_fov := lerpf(32.0, 36.0, e)
	camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(base_fov) * 0.5) * maxf(1.0, (16.0 / 9.0) / _aspect)))

func page_rect(left: bool) -> Rect2:
	var a := Vector3(-0.665 if left else 0.043, 0.09, -0.151)
	var b := Vector3(-0.043 if left else 0.665, 0.09, 0.531)
	var p := camera.unproject_position(a)
	var q := camera.unproject_position(b)
	return Rect2(p, q - p).abs()

# A shallow curve catches light at the binding without hiding the text.
func _page_surface(side: int, paper: Material) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points: Array = []
	for z in 2:
		for i in 17:
			var u := float(i) / 16.0
			var x := side * 0.355 - 0.345 + u * 0.69
			var bend := exp(-absf(x) / 0.075)
			var y := 0.087 - 0.009 * bend
			var normal := Vector3(-signf(x) * 0.12 * bend, 1, 0).normalized()
			points.append([Vector3(x,y,-0.183 + z * 0.746), normal, Vector2(u,float(z))])
	for i in 16:
		for index in [i,i+18,i+1,i,i+17,i+18]:
			var point: Array = points[index]
			surface.set_normal(point[1])
			surface.set_uv(point[2])
			surface.add_vertex(point[0])
	G.mesh(self, surface.commit(), Vector3.ZERO, paper)
