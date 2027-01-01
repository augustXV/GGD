extends Node3D

const G := preload("res://scripts/ui/menu_prototype/geometry.gd")
const METAL := preload("res://assets/ui/menu_prototype/metal.png")
static var _crackle: AudioStreamWAV
var lamp: StandardMaterial3D
var speaker: AudioStreamPlayer3D
var pending := false

static func crackle() -> AudioStreamWAV:
	if _crackle != null: return _crackle
	var rate := 22050
	var count := int(rate * 0.24)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 37192
	var low := 0.0
	for i in count:
		var t := float(i) / rate
		var white := rng.randf_range(-1.0, 1.0)
		low = lerpf(low, white, 0.18)
		var envelope := sin(PI * float(i) / count) * (0.65 + 0.35 * sin(t * 92.0))
		data.encode_s16(i * 2, int(clampf((white - low) * envelope * 0.22, -1, 1) * 32767))
	_crackle = AudioStreamWAV.new()
	_crackle.format = AudioStreamWAV.FORMAT_16_BITS
	_crackle.mix_rate = rate
	_crackle.data = data
	return _crackle

static func face(parent: Node3D, words: String, at: Vector3, size: float, ink: Color) -> Label3D:
	var label := Label3D.new()
	label.font = G.FONT
	label.font_size = 48
	label.pixel_size = size / 48.0
	label.text = words
	label.modulate = ink
	label.outline_size = 0
	label.position = at
	parent.add_child(label)
	return label

func _ready() -> void:
	var enamel := G.material(Color("71805c"), METAL, 0.62, 0.38)
	var rim := G.material(Color("586147"), METAL, 0.55, 0.42)
	var rubber := G.material(Color("171b18"), null, 0.78, 0.08)
	var brass := G.material(Color("a08b58"), null, 0.48, 0.65)
	var dial := G.material(Color("5c3614"), null, 0.40, 0.20)
	dial.emission_enabled = true
	dial.emission = Color("a45418")
	dial.emission_energy_multiplier = 0.38
	var ink := Color("e5c58c")
	G.bevel_box(self, Vector3(0, 0.31, 0), Vector3(1.22, 0.62, 0.31), enamel, 0.035)
	G.bevel_box(self, Vector3(0, 0.31, 0.158), Vector3(1.17, 0.57, 0.035), rim, 0.015)
	_edge_wear()
	G.bevel_box(self, Vector3(0.19, 0.40, 0.184), Vector3(0.67, 0.19, 0.035), brass, 0.012)
	G.box(self, Vector3(0.19, 0.40, 0.205), Vector3(0.62, 0.145, 0.012), dial)
	face(self, "ДИСПЕТЧЕРСКАЯ СВЯЗЬ", Vector3(0.10, 0.555, 0.185), 0.035, ink)
	face(self, "КВ      4   5   6   7   8   9", Vector3(0.19, 0.427, 0.214), 0.019, ink)
	for i in 31:
		var x := -0.095 + i * 0.019
		G.box(self, Vector3(x, 0.373, 0.214), Vector3(0.003, 0.022 if i % 5 == 0 else 0.011, 0.004), brass)
	var needle := G.material(Color("ff9b42"))
	needle.emission_enabled = true
	needle.emission = Color("ff7026")
	needle.emission_energy_multiplier = 1.5
	G.box(self, Vector3(0.24, 0.386, 0.218), Vector3(0.006, 0.095, 0.004), needle)
	for i in 7:
		G.bevel_box(self, Vector3(-0.245, 0.48 - i * 0.039, 0.184), Vector3(0.29, 0.023, 0.016), rubber, 0.007)
	for x in [-0.55, 0.55]:
		for y in [0.065, 0.555]:
			var screw := G.cylinder(self, Vector3(x, y, 0.19), 0.018, 0.018, 0.015, brass)
			screw.rotation.x = PI / 2
			G.box(self, Vector3(x, y, 0.201), Vector3(0.022, 0.003, 0.003), rubber)
	for k in 3:
		var x := 0.02 + k * 0.23
		var knob := G.cylinder(self, Vector3(x, 0.22, 0.215), 0.065, 0.065, 0.075, rubber)
		knob.rotation.x = PI / 2
		for j in 16:
			var a := TAU * j / 16
			var ridge := G.box(self, Vector3(x + cos(a) * 0.064, 0.22 + sin(a) * 0.064, 0.22), Vector3(0.009, 0.016, 0.055), rim)
			ridge.rotation.z = a
		G.box(self, Vector3(x, 0.245, 0.256), Vector3(0.007, 0.029, 0.005), brass)
	face(self, "ГРОМКОСТЬ       КАНАЛ       НАСТРОЙКА", Vector3(0.23, 0.11, 0.19), 0.020, ink)
	# Handset, strain relief and the coiled cable.
	G.bevel_box(self, Vector3(-0.475, 0.32, 0.225), Vector3(0.085, 0.32, 0.075), rubber, 0.03)
	for y in [0.13, 0.51]:
		G.bevel_box(self, Vector3(-0.475, y, 0.23), Vector3(0.15, 0.12, 0.10), rubber, 0.035)
	var coil := TorusMesh.new()
	coil.inner_radius = 0.025
	coil.outer_radius = 0.036
	for i in 18:
		var ring := G.mesh(self, coil, Vector3(-0.50 - sin(float(i) / 18 * PI) * 0.07, 0.075 - i * 0.007, 0.20 - i * 0.014), rubber)
		ring.rotation.x = PI / 2
	lamp = G.material(Color("6d1b0e"), null, 0.30)
	lamp.emission_enabled = true
	lamp.emission = Color("ff3014")
	lamp.emission_energy_multiplier = 0.35
	G.sphere(self, Vector3(-0.31, 0.115, 0.203), Vector3(0.065, 0.065, 0.036), lamp)
	G.cylinder(self, Vector3(-0.32,0.621,0.075), 0.034,0.037,0.014,brass)
	G.sphere(self, Vector3(-0.32,0.634,0.075), Vector3(0.050,0.036,0.050), lamp)
	face(self, "ВЫЗОВ", Vector3(-0.31, 0.057, 0.197), 0.018, ink)
	speaker = AudioStreamPlayer3D.new()
	speaker.bus = "World"
	speaker.stream = crackle()
	speaker.volume_db = -15
	speaker.max_distance = 10
	add_child(speaker)
	set_process(false)

func set_pending(value: bool, announce := false) -> void:
	pending = value
	set_process(value)
	if lamp: lamp.emission_energy_multiplier = 0.35 if value else 0.0
	if announce and value and is_instance_valid(speaker) and DisplayServer.get_name() != "headless":
		speaker.stop()
		speaker.play()

func _process(_delta: float) -> void:
	if lamp:
		lamp.emission_energy_multiplier = 0.45 + 1.5 * (0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004))

func _edge_wear() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4281
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_normal(Vector3.BACK)
	for i in 54:
		var x := rng.randf_range(-0.55, 0.55)
		var y := (0.05 if i % 2 == 0 else 0.575) + rng.randf_range(-0.009,0.009)
		var w := rng.randf_range(0.003,0.020)
		var h := rng.randf_range(0.001,0.004)
		for p in [Vector3(x,y,0.178),Vector3(x+w,y+h,0.178),Vector3(x+w*0.7,y-h,0.178)]:
			surface.add_vertex(p)
	var wear := G.material(Color("8b7957"), METAL, 0.72, 0.38)
	wear.cull_mode = BaseMaterial3D.CULL_DISABLED
	G.mesh(self, surface.commit(), Vector3.ZERO, wear)
