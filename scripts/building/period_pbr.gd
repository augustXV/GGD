extends RefCounted
const DIR := "res://assets/textures/polyhaven/"
# [asset, photographed span in metres, roughness floor, normal strength]
const FLOORS := {
	"hall": ["terrazzo_tiles", 2.0, 0.72, 0.32],
	"living": ["old_linoleum_flooring_01", 1.99, 0.68, 0.28],
	"parquet": ["herringbone_parquet", 3.4, 0.58, 0.30],
	"boards": ["wood_floor_worn", 2.0, 0.72, 0.35],
	"kitchen": ["floor_tiles_08", 1.5, 0.74, 0.36],
	"bath": ["interior_tiles", 1.9, 0.66, 0.38],
	"cold": ["square_floor", 2.0, 0.71, 0.32],
	"workshop": ["concrete_floor_worn_001", 3.0, 0.85, 0.38],
	"storage": ["concrete_floor_painted", 2.0, 0.79, 0.35],
	"ruins": ["concrete_floor_damaged_01", 5.0, 0.91, 0.46],
}
# Authored wallpaper, half-painted walls and mortar remain the primary colour layer.
const WALLS := {
	"wall_base_apartment_wallpaper": ["painted_plaster_wall", 2.0, 0.86, 0.20],
	"wall_base_apartment_wallpaper_1": ["painted_plaster_wall", 2.0, 0.88, 0.23],
	"wall_base_hallway_teal": ["painted_plaster_wall", 2.0, 0.76, 0.28],
	"wall_base_hallway_teal_1": ["painted_plaster_wall", 2.0, 0.79, 0.30],
	"wall_base_medbay_mint": ["interior_tiles", 1.9, 0.62, 0.18],
	"wall_base_mushroom_tile": ["floor_tiles_08", 1.5, 0.70, 0.20],
	"wall_shared_concrete_panel": ["concrete_floor_worn_001", 3.0, 0.85, 0.35],
	"wall_shared_utility_pipes": ["blue_metal_plate", 2.5, 0.73, 0.34],
	"wall_shared_utility_pipes_1": ["rusty_painted_metal", 2.2, 0.85, 0.38],
	"wall_shared_vent_rust": ["rusty_painted_metal", 2.2, 0.86, 0.38],
	"wall_shared_bulkhead_steel": ["blue_metal_plate", 2.5, 0.76, 0.35],
	"wall_exp_ruined_soot": ["concrete_floor_damaged_01", 5.0, 0.92, 0.43],
	"wall_exp_ruined_dry": ["concrete_floor_damaged_01", 5.0, 0.93, 0.44],
	"wall_exp_mold": ["concrete_floor_damaged_01", 5.0, 0.80, 0.44],
	"wall_exp_samosbor_flesh": ["concrete_floor_damaged_01", 5.0, 0.78, 0.42],
}
static var _textures: Dictionary = {}

static func maps(asset: String) -> Array:
	if not _textures.has(asset):
		var result: Array = []
		for suffix in ["albedo", "normal", "roughness"]:
			var path: String = DIR + asset + "_" + suffix + ".jpg"
			if not ResourceLoader.exists(path):
				return []
			result.append(load(path) as Texture2D)
		_textures[asset] = result
	return _textures[asset]

static func set_floor(material: ShaderMaterial, kind: String) -> void:
	var profile: Array = FLOORS.get(kind, [])
	if profile.is_empty():
		return
	var textures := maps(profile[0])
	if textures.is_empty():
		return
	material.set_shader_parameter("floor_texture", textures[0])
	material.set_shader_parameter("floor_normal", textures[1])
	material.set_shader_parameter("floor_roughness", textures[2])
	material.set_shader_parameter("tile_span", profile[1])
	material.set_shader_parameter("rough_floor", profile[2])
	material.set_shader_parameter("normal_strength", profile[3])
	material.set_shader_parameter("has_pbr", true)
	if kind in ["hall", "workshop", "storage"]:
		# Retain the readable period seams/repairs over photographed micro-detail.
		var pattern := load("res://assets/textures/floors/%s.png" % kind) as Texture2D
		material.set_shader_parameter("period_pattern", pattern)
		material.set_shader_parameter("pattern_mix", 0.78 if kind == "hall" else 0.46)
		material.set_shader_parameter("pattern_span", 2.4 if kind == "hall" else 4.0)
	if kind == "hall":
		material.set_shader_parameter("desaturate", 0.65)
		material.set_shader_parameter("floor_tint", Color(0.97, 1.0, 0.99))
	if kind == "cold":
		material.set_shader_parameter("floor_tint", Color(0.84, 0.93, 1.0))
