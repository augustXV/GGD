class_name WallMaterialLibrary
extends RefCounted

const DIR := "res://assets/textures/walls/expedition/"

static var _cache: Dictionary = {}

static func get_material(base_name: String) -> StandardMaterial3D:
	var tex_name: String = base_name
	if ResourceLoader.exists(DIR + base_name + "_1.png") and randi() % 2 == 0:
		tex_name = base_name + "_1"
	if _cache.has(tex_name):
		return _cache[tex_name] as StandardMaterial3D
	var albedo_path: String = DIR + tex_name + "_albedo.png"
	if not ResourceLoader.exists(albedo_path):
		albedo_path = DIR + tex_name + ".png"
	if not ResourceLoader.exists(albedo_path):
		_cache[tex_name] = null
		return null
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(albedo_path) as Texture2D
	var normal_path: String = DIR + tex_name + "_normal.png"
	if ResourceLoader.exists(normal_path):
		mat.normal_enabled = true
		mat.normal_texture = load(normal_path) as Texture2D
	var roughness_path: String = DIR + tex_name + "_roughness.png"
	if ResourceLoader.exists(roughness_path):
		mat.roughness_texture = load(roughness_path) as Texture2D
	mat.uv1_triplanar = true
	_cache[tex_name] = mat
	return mat

static func paint(node: Node, base_name: String) -> void:
	var mat: StandardMaterial3D = get_material(base_name)
	if mat != null:
		_paint_recursive(node, mat)

static func _paint_recursive(node: Node, mat: StandardMaterial3D) -> void:
	if node is CSGBox3D:
		(node as CSGBox3D).material = mat
	elif node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for child: Node in node.get_children():
		_paint_recursive(child, mat)
