extends Node3D

const G = preload("res://scripts/ui/menu_prototype/geometry.gd")
const PAPER = preload("res://assets/ui/menu_prototype/paper.png")
const RoleDocument = preload("res://scripts/ui/menu_prototype/role_document.gd")

var document: RoleDocument
var portrait_override: Texture2D
var role := 0
var hinge: Node3D
var visual: Node3D
var ink: Node3D
var hover := 0.0
var opening := 0.0

func _ready() -> void:
	visual = Node3D.new()
	add_child(visual)
	var cover := G.material(Color.WHITE, document.cover, 0.83)
	var paper := G.material(Color.WHITE, PAPER, 0.94)
	var edge := G.material(Color("74634b"), PAPER, 0.95)
	var steel := G.material(Color("837964"), null, 0.47, 0.65)
	G.bevel_box(visual, Vector3(0, 0.012, 0), Vector3(1.19, 0.025, 1.46), cover, 0.009)
	G.box(visual, Vector3(0, 0.047, 0), Vector3(1.12, 0.052, 1.39), edge)
	G.box(visual, Vector3(0, 0.066, 0), Vector3(1.10, 0.018, 1.37), paper)
	# The document stays on the desk as the thick cover rotates around its spine.
	var portrait := G.material(Color.WHITE, portrait_override if portrait_override else document.portrait, 0.9)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["Courier New", "Noto Sans Mono", "monospace"])
	mono.font_weight = 600
	var doc := G.label(visual, "УДОСТОВЕРЕНИЕ\n" + document.credential_title + "\n№ " + document.number + "\nПодпись ______",
		Vector3(0, 0.079, -0.29), 46, Color("3f352a"), 0.00165)
	doc.font = mono
	var note := G.label(visual, document.summary, Vector3(0, 0.080, 0.19), 33, Color("4d4031"), 0.00165)
	note.font = mono
	# Blank space is reserved for the stamp at the foot of the document.
	ink = Node3D.new()
	ink.position = Vector3(0.24, 0.083, 0.55)
	visual.add_child(ink)
	var ink_mat := G.material(Color("423b60"))
	ink_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for z in [-0.075, 0.075]:
		for i in 12:
			if i not in [2, 9]:
				G.box(ink, Vector3(-0.22 + i * 0.04, 0, z), Vector3(0.038, 0.001, 0.008), ink_mat)
	for x in [-0.24, 0.24]:
		G.box(ink, Vector3(x, 0, 0), Vector3(0.008, 0.001, 0.15), ink_mat)
	G.label(ink, document.stamp_word, Vector3(0, 0.002, 0), 43, Color("423b60"), 0.00145)
	ink.rotation.y = -0.055 if role == 0 else 0.045
	ink.visible = false

	hinge = Node3D.new()
	hinge.position = Vector3(-0.595, 0.098, 0)
	visual.add_child(hinge)
	G.bevel_box(hinge, Vector3(0.595, 0, 0), Vector3(1.19, 0.032, 1.46), cover, 0.012)
	G.quad(hinge, Vector3(0.595, 0.018, -0.20), Vector2(0.36, 0.48), portrait, true)
	G.label(hinge, "ЛИЧНОЕ ДЕЛО", Vector3(0.595, 0.019, -0.56), 34, Color("d6c19b"), 0.00135)
	G.label(hinge, document.title, Vector3(0.595, 0.019, 0.31), 75, Color("e0caa1"), 0.00145)
	G.label(hinge, document.department,
		Vector3(0.595, 0.019, 0.53), 26, Color("c9b490"), 0.0011)
	var lining := G.quad(hinge, Vector3(0.595, -0.017, 0), Vector2(1.10, 1.36), paper, true)
	lining.rotation.x = PI / 2.0
	# The inner cover becomes the left page when the spine opens.
	var inside := Node3D.new()
	inside.position = Vector3(0.595, -0.020, 0)
	inside.basis = Basis(Vector3.RIGHT, PI / 2.0) * Basis(Vector3.BACK, PI)
	hinge.add_child(inside)
	G.quad(inside, Vector3(0, 0.04, 0.001), Vector2(0.53, 0.70), edge)
	G.quad(inside, Vector3(0, 0.04, 0.002), Vector2(0.50, 0.67), portrait)
	var photo_title := G.label(inside, "ЛИЧНОЕ ДЕЛО", Vector3(0, 0.51, 0.003), 40, Color("4d4031"), 0.0015)
	photo_title.rotation = Vector3.ZERO
	var photo_caption := G.label(inside, "ФОТОГРАФИЯ", Vector3(0, -0.42, 0.003), 30, Color("574a38"), 0.0013)
	photo_caption.rotation = Vector3.ZERO
	for z in [-0.53, 0.53]:
		G.sphere(hinge, Vector3(0.08, 0.023, z), Vector3(0.045, 0.014, 0.045), steel)
	set_open(0.0)

func set_open(amount: float) -> void:
	opening = clampf(amount, 0, 1)
	if hinge:
		hinge.rotation.z = PI * opening

func set_hover(amount: float) -> void:
	hover = clampf(amount, 0, 1)
	if visual:
		visual.position = Vector3(0, 0.065 * hover, 0.16 * hover * (1.0 - opening))
		visual.rotation.x = -0.075 * hover * (1.0 - opening)

func mark() -> void:
	if ink:
		ink.visible = true

func reset_mark() -> void:
	if ink:
		ink.visible = false
