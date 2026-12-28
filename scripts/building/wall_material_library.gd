class_name WallMaterialLibrary
extends RefCounted

const DIR := "res://assets/textures/walls/expedition/"
const PBR := preload("res://scripts/building/period_pbr.gd")

# Original procedural artwork, with the previous textures kept as fallbacks.
const ART := {
	"wall_base_apartment_wallpaper": "wall_art_paper_ochre",
	"wall_base_apartment_wallpaper_1": "wall_art_paper_sage",
	"wall_base_hallway_teal": "wall_art_oilpaint_teal",
	"wall_base_hallway_teal_1": "wall_art_oilpaint_blue",
	"wall_base_medbay_mint": "wall_art_tile_clinic",
	"wall_base_mushroom_tile": "wall_art_tile_kitchen",
	"wall_shared_concrete_panel": "wall_art_concrete",
	"wall_shared_utility_pipes": "wall_art_industrial",
	"wall_shared_utility_pipes_1": "wall_art_rust",
	"wall_shared_vent_rust": "wall_art_rust",
	"wall_shared_bulkhead_steel": "wall_art_industrial",
	"wall_exp_ruined_soot": "wall_art_soot",
	"wall_exp_ruined_dry": "wall_art_concrete",
	"wall_exp_mold": "wall_art_soot",
}

static var _cache: Dictionary = {}

static func get_material(base_name: String, allow_variant: bool = true) -> StandardMaterial3D:
	var tex_name: String = base_name
	if allow_variant and ResourceLoader.exists(DIR + base_name + "_1.png") and posmod(hash(base_name), 2) == 0:
		tex_name = base_name + "_1"
	if _cache.has(tex_name):
		return _cache[tex_name] as StandardMaterial3D
	var albedo_path: String = DIR + tex_name + "_albedo.png"
	if not ResourceLoader.exists(albedo_path):
		albedo_path = DIR + tex_name + ".png"
	var art_path := DIR + str(ART.get(tex_name, tex_name)) + ".png"
	if ResourceLoader.exists(art_path):
		albedo_path = art_path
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
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var profile: Array = PBR.WALLS.get(tex_name, [])
	if not profile.is_empty():
		var textures := PBR.maps(profile[0])
		if not textures.is_empty():
			mat.set_meta("pbr_profile", profile)
			if tex_name.begins_with("wall_base_apartment_wallpaper"):
				mat.set_meta("wallpaper_print", 0.32 if tex_name.ends_with("_1") else 0.27)
			if tex_name == "wall_exp_mold":
				mat.set_meta("organic_wear", true)
			mat.set_meta("pbr_albedo", textures[0])
			mat.set_meta("authored_albedo", mat.albedo_texture)
			mat.normal_enabled = true
			mat.normal_texture = textures[1]
			mat.normal_scale = profile[3]
			mat.roughness = 1.0
			mat.roughness_texture = textures[2]
			mat.uv1_scale = Vector3.ONE / float(profile[1])
			if tex_name in ["wall_base_medbay_mint", "wall_base_mushroom_tile"]:
				mat.albedo_texture = textures[0]
				mat.albedo_color = Color(0.83, 1.0, 0.91) if tex_name == "wall_base_medbay_mint" else Color(1.0, 0.98, 0.89)
				mat.set_meta("photo_mix", 1.0)
			elif tex_name.begins_with("wall_shared_") or tex_name == "wall_exp_ruined_dry":
				mat.albedo_texture = textures[0]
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
