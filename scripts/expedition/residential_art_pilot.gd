extends RefCounted

# A localized finish palette for the RESIDENTIAL apartments. Instance uniforms
# leave the shared materials, fade uniforms, and base/other biomes untouched.
const SURFACE := preload("res://scripts/building/base_surface.gd")
const WALL := preload("res://scripts/building/wall_material_library.gd")
const FLOOR_PALETTE := {
	"hall": Vector4(1.10, 1.18, 1.20, 0.55),
	"parquet": Vector4(1.10, 1.02, 0.90, 0.85),
	"boards": Vector4(1.12, 1.03, 0.91, 0.85),
	"living": Vector4(1.06, 1.02, 0.90, 0.75),
	"kitchen": Vector4(1.06, 1.04, 0.98, 0.48),
	"bath": Vector4(0.98, 1.06, 1.04, 0.48),
}
const WALL_PALETTE := {
	"wall_base_apartment_wallpaper": Vector4(1.16, 1.10, 0.96, 0.86),
	"wall_base_apartment_wallpaper_1": Vector4(1.08, 1.12, 0.96, 0.88),
	"wall_base_hallway_teal": Vector4(1.14, 1.07, 0.95, 0.65),
	"wall_base_hallway_teal_1": Vector4(1.10, 1.07, 0.96, 0.65),
	"wall_base_mushroom_tile": Vector4(1.06, 1.03, 0.98, 0.45),
}

# V2 keeps the original texture resolution and palette-based scope. Cooler,
# cleaner circulation, muted timber and variation from existing apartment wear.
const FLOOR_PALETTE_V2 := {
	"hall": Vector4(1.12, 1.24, 1.28, 0.68),
	"parquet": Vector4(0.99, 1.05, 0.97, 0.68),
	"boards": Vector4(1.08, 1.04, 0.96, 0.72),
	"living": Vector4(1.08, 1.05, 0.98, 0.62),
	"kitchen": Vector4(1.13, 1.10, 1.01, 0.40),
	"bath": Vector4(1.00, 1.11, 1.13, 0.45),
}
const WALL_PALETTE_V2 := {
	"wall_base_apartment_wallpaper": Vector4(1.13, 1.10, 1.00, 0.72),
	"wall_base_apartment_wallpaper_1": Vector4(1.03, 1.10, 1.00, 0.82),
	"wall_base_hallway_teal": Vector4(1.08, 1.10, 1.04, 0.48),
	"wall_base_hallway_teal_1": Vector4(1.06, 1.12, 1.08, 0.48),
	"wall_base_mushroom_tile": Vector4(1.10, 1.09, 1.02, 0.35),
}
# These existing pixel-art GLBs use nearest mip filtering, which produces
# high-frequency chromatic noise at the normal isometric distance. Preserve
# original textures and material semantics; use a local filtered finish.
const FURNITURE_TINT := {
	"retro_closet": Color(0.78, 0.96, 0.97),
	"retro_sofa": Color(0.82, 0.96, 0.95),
	"retro_table": Color(0.84, 0.96, 0.94),
	"retro_fridge": Color(0.96, 0.97, 0.95),
	"retro_stove": Color(0.94, 0.96, 0.95),
	"bunker_bookshelf": Color(1.02, 1.01, 0.98),
}

static func version() -> int:
	return SURFACE.residential_art_version(OS.get_cmdline_user_args())

static func enabled() -> bool:
	return version() > 0

static func _flat_wear(node: Node, room: ModularRoom) -> float:
	var parent := node.get_parent()
	while parent != null and parent != room:
		if parent.is_in_group("expedition_flats"):
			return clampf(float(parent.get_meta("wear",2))/4.0,0.25,1.0)
		parent = parent.get_parent()
	return 0.55

static func _furniture(room: ModularRoom, copies: Dictionary) -> void:
	for prop in room.find_children("Prop_*","Node3D",true,false):
		var key: String = prop.get_meta("prop_key","")
		if not FURNITURE_TINT.has(key):
			continue
		for mesh: MeshInstance3D in prop.find_children("*","MeshInstance3D",true,false):
			if mesh.mesh == null:
				continue
			for i in mesh.mesh.get_surface_count():
				var original := mesh.get_active_material(i) as StandardMaterial3D
				if original == null or original.albedo_texture == null or original.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					continue
				var cache_key := [original.get_instance_id(),key]
				if not copies.has(cache_key):
					var finish := original.duplicate() as StandardMaterial3D
					finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					finish.albedo_color *= FURNITURE_TINT[key]
					copies[cache_key] = finish
				mesh.set_surface_override_material(i,copies[cache_key])

static func apply(rooms: Array[ModularRoom]) -> int:
	if not enabled():
		return 0
	var v2 := version()==2
	var floors: Dictionary = FLOOR_PALETTE_V2 if v2 else FLOOR_PALETTE
	var walls: Dictionary = WALL_PALETTE_V2 if v2 else WALL_PALETTE
	var kinds := {}
	var copies := {}
	var profiles := {}
	for kind in floors:
		var mat: ShaderMaterial = SURFACE._cache.get(kind)
		if mat != null:
			profiles[mat.get_instance_id()] = floors[kind]
			kinds[mat.get_instance_id()] = kind
	var sources := {}
	var source_kinds := {}
	for kind in walls:
		var mat: StandardMaterial3D = WALL._cache.get(kind)
		if mat != null:
			sources[mat.get_instance_id()] = walls[kind]
			source_kinds[mat.get_instance_id()] = kind
	for key in SURFACE._walls:
		var id := int(str(key).get_slice(":",0))
		if sources.has(id):
			var mat: ShaderMaterial = SURFACE._walls[key]
			profiles[mat.get_instance_id()] = sources[id]
			kinds[mat.get_instance_id()] = source_kinds[id]
	var changed := 0
	for room in rooms:
		if room.get_meta("floor_biome","")!="RESIDENTIAL" or room.get_meta("room_style","")!="apartments":
			continue
		if v2:
			_furniture(room,copies)
		for node in room.find_children("*","GeometryInstance3D",true,false):
			var mat: Material
			if node is CSGBox3D:
				mat = node.material
			elif node is MeshInstance3D:
				mat = node.material_override
			if mat == null or not profiles.has(mat.get_instance_id()):
				continue
			var palette: Vector4 = profiles[mat.get_instance_id()]
			if v2:
				var kind: String = kinds[mat.get_instance_id()]
				var wear := _flat_wear(node,room)
				palette.w *= 0.65+0.35*wear
				if floors.has(kind):
					if node is MeshInstance3D and node.mesh is BoxMesh and node.is_in_group("audio_floor_tiles"):
						var half: Vector3 = node.mesh.size*0.5
						var category := 1.0 if kind=="hall" else (2.0 if kind in ["parquet","boards","living"] else 3.0)
						node.set_instance_shader_parameter("residential_region",Vector4(half.x,half.z,category,wear))
				else:
					var style := 1.0 if kind.begins_with("wall_base_apartment_wallpaper") else (2.0 if kind.begins_with("wall_base_hallway") else 3.0)
					var stripe := 1.0 if kind=="wall_base_apartment_wallpaper_1" else 0.0
					node.set_instance_shader_parameter("residential_finish",Vector4(style,wear,stripe,0.0))
			node.set_instance_shader_parameter("residential_palette",palette)
			changed += 1
	return changed
