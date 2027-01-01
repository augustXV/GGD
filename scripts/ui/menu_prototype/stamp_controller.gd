extends Node3D

const G = preload("res://scripts/ui/menu_prototype/geometry.gd")
const HOME := Vector3(2.18, 0.806, 0.08)
const PAD := Vector3(2.35, 0.91, -0.48)
var handle: Node3D

func _ready() -> void:
	position = HOME
	var wood := G.material(Color("65402a"), preload("res://assets/ui/menu_prototype/cover_warden.png"), 0.52)
	var metal := G.material(Color("92744a"), null, 0.43, 0.70)
	var rubber := G.material(Color("272727"), null, 0.95)
	G.box(self, Vector3(0, 0.014, 0), Vector3(0.27, 0.028, 0.17), rubber)
	G.box(self, Vector3(0, 0.045, 0), Vector3(0.28, 0.045, 0.18), wood)
	handle = Node3D.new()
	handle.position.y = 0.063
	add_child(handle)
	G.cylinder(handle, Vector3(0, 0.027, 0), 0.045, 0.055, 0.054, metal)
	G.cylinder(handle, Vector3(0, 0.12, 0), 0.034, 0.042, 0.16, wood)
	G.sphere(handle, Vector3(0, 0.22, 0), Vector3(0.13, 0.15, 0.13), wood)

func hover(amount: float) -> void:
	if handle:
		handle.rotation.z = -0.10 * amount

func pose(progress: float, target: Vector3, rest: Vector3) -> void:
	var t := clampf(progress, 0, 1)
	var lift := Vector3(0, 0.52, 0)
	if t < 0.25:
		var a := smoothstep(0.0, 0.25, t)
		position = rest.lerp(PAD, a) + lift * sin(a * PI)
	elif t < 0.52:
		var a := smoothstep(0.25, 0.52, t)
		position = PAD.lerp(target + lift, a)
	elif t < 0.62:
		position = (target + lift).lerp(target, smoothstep(0.52, 0.62, t))
	elif t < 0.76:
		position = target + Vector3(0, 0.18 * smoothstep(0.62, 0.76, t), 0)
	else:
		var a := smoothstep(0.76, 1.0, t)
		position = (target + Vector3(0, 0.18, 0)).lerp(rest, a) + lift * sin(a * PI)
