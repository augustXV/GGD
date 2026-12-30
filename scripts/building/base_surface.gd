extends RefCounted
const WALL_VISUAL := preload("res://scripts/building/base_wall_visual.gd")
const PBR := preload("res://scripts/building/period_pbr.gd")
const SURFACE_SHADER := preload("res://assets/textures/base_floor.gdshader")
const WALL_SHADER := preload("res://assets/textures/base_wall.gdshader")
static var _cache: Dictionary = {}
static var _walls: Dictionary = {}
const FADE_RADIUS := 6.0
static var _max_top := 0.0
static var _room_clip := Vector4.ZERO
static var _fade_center := Vector3.INF
static var _fade_camera := Vector3.INF
static var _fade_range_sq := INF
static var _shadow_material: StandardMaterial3D
static var _shadow_meshes: Dictionary = {}
static var _pilot_shader_prepared := false

# Approved V2 is the default. Keep the explicit original and historic V1
# comparisons, with A taking precedence over V2, then V1 if flags conflict.
static func residential_art_version(args: PackedStringArray) -> int:
	if "--residential-art-original" in args:
		return 0
	if "--residential-art-pilot-v2" in args:
		return 2
	if "--residential-art-pilot-v1" in args or "--residential-art-pilot" in args:
		return 1
	return 2

# Compile the selected branch once, retaining the same shared Shader identity
# for fade and coplanar checks. Per-instance palettes are still residential-only.
static func _prepare_pilot_shader() -> void:
	if _pilot_shader_prepared:
		return
	_pilot_shader_prepared = true
	var version := residential_art_version(OS.get_cmdline_user_args())
	if version > 0:
		var floor_shader: Shader = SURFACE_SHADER
		var wall_shader: Shader = WALL_SHADER
		var defines := "#define RESIDENTIAL_PILOT\n"
		if version == 2:
			defines += "#define RESIDENTIAL_PILOT_V2\n"
		floor_shader.code = defines + floor_shader.code
		wall_shader.code = defines + wall_shader.code


# An authored StandardMaterial3D source may disappear after conversion to a
# fade ShaderMaterial. Keep all live fade materials in _walls, because
# update_wall_fade() broadcasts its uniforms through this dictionary.
# A dead source and exactly two references (cache + this local variable)
# prove the generated material cannot be reused or attached to a wall.
static func prune_unused_wall_materials() -> int:
	var removed := 0
	for key in _walls.keys():
		var source_id := int(str(key).get_slice(":",0))
		if source_id==0 or is_instance_id_valid(source_id):
			continue
		var material: ShaderMaterial = _walls[key]
		if material==null or material.get_reference_count()==2:
			_walls.erase(key)
			removed += 1
	return removed


static func wall_material(kind: String, height: float) -> ShaderMaterial:
	if kind == "wall_glass_block":
		return wall_material_from(null, height, 0.0, true)
	return wall_material_from(WallMaterialLibrary.get_material(kind, false), height)

static func wall_material_from(source: StandardMaterial3D, height: float, bottom: float = 0.0, glass_blocks: bool = false, greenhouse_band: bool = false) -> ShaderMaterial:
	_prepare_pilot_shader()
	var key: String = "%s:%.2f:%.2f:%s" % [source.get_instance_id() if source != null else 0, height, bottom, glass_blocks]
	if greenhouse_band:
		key += ":greenhouse"
	if _walls.has(key):
		return _walls[key]
	var mat := ShaderMaterial.new()
	mat.shader = WALL_SHADER
	mat.set_shader_parameter("glass_blocks", glass_blocks)
	mat.set_shader_parameter("greenhouse_band",greenhouse_band)
	if source != null:
		if source.albedo_texture != null:
			mat.set_shader_parameter("wall_texture", source.get_meta("authored_albedo", source.albedo_texture))
		mat.set_shader_parameter("tint", source.albedo_color)
		if source.has_meta("pbr_profile"):
			var profile: Array = source.get_meta("pbr_profile")
			mat.set_shader_parameter("has_pbr", true)
			mat.set_shader_parameter("detail_texture", source.get_meta("pbr_albedo"))
			mat.set_shader_parameter("detail_normal", source.normal_texture)
			mat.set_shader_parameter("detail_roughness", source.roughness_texture)
			mat.set_shader_parameter("detail_span", profile[1])
			mat.set_shader_parameter("rough_floor", profile[2])
			mat.set_shader_parameter("normal_strength", profile[3])
			mat.set_shader_parameter("photo_mix", source.get_meta("photo_mix", 0.44 if source.albedo_texture != source.get_meta("authored_albedo") else 0.0))
			mat.set_shader_parameter("organic_wear", source.get_meta("organic_wear", false))
			mat.set_shader_parameter("wallpaper_print", source.get_meta("wallpaper_print", 0.0))
	else:
		mat.set_shader_parameter("tint", Color(0.43, 0.42, 0.37))
	mat.set_shader_parameter("wall_height", height)
	mat.set_shader_parameter("wall_bottom", bottom)
	mat.set_shader_parameter("fade_inner", 3.8)
	mat.set_shader_parameter("fade_radius", FADE_RADIUS)
	mat.set_shader_parameter("min_opacity", 0.0)
	mat.set_shader_parameter("room_clip",_room_clip)
	_max_top = maxf(_max_top, height + bottom)
	if _fade_center.is_finite():
		mat.set_shader_parameter("fade_center", _fade_center)
		mat.set_shader_parameter("fade_camera", _fade_camera)
		_update_fade_range()
	_walls[key] = mat
	return mat

static func update_wall_fade(center: Vector3, camera_direction: Vector3 = Vector3(0.57735, 0.57735, 0.57735), bounds := Rect2()) -> void:
	var clip := Vector4(bounds.position.x,bounds.position.y,bounds.end.x,bounds.end.y)
	var changed := clip != _room_clip
	_room_clip = clip
	var moved := center != _fade_center
	var turned := camera_direction != _fade_camera
	if not moved and not turned and not changed:
		return
	_fade_center = center
	_fade_camera = camera_direction
	if turned or changed or clip!=Vector4.ZERO:
		_update_fade_range()
	for mat: ShaderMaterial in _walls.values():
		if changed: mat.set_shader_parameter("room_clip",clip)
		if moved:
			mat.set_shader_parameter("fade_center", center)
		if turned:
			mat.set_shader_parameter("fade_camera", camera_direction)
	load("res://scripts/building/wall_attachment.gd").refresh_near()

static func _update_fade_range() -> void:
	if _room_clip.z>_room_clip.x:
		_fade_range_sq = Vector2(_room_clip.z-_room_clip.x+1,_room_clip.w-_room_clip.y+1).length_squared()
		return
	# Bound the shader's entire projected segment, including its rounded far end.
	var reach := _max_top * Vector2(_fade_camera.x, _fade_camera.z).length() / maxf(_fade_camera.y, 0.2)
	_fade_range_sq = (reach + FADE_RADIUS) * (reach + FADE_RADIUS)

static func outside_fade(point: Vector3) -> bool:
	var offset := point - _fade_center
	return offset.x * offset.x + offset.z * offset.z > _fade_range_sq

static func wall_visual(size: Vector3, kind: String) -> MeshInstance3D:
	var visual := WALL_VISUAL.new()
	var mesh := _wall_box(size)
	visual.mesh = mesh
	visual.material_override = wall_material(kind, size.y)
	if kind == "wall_glass_block":
		visual.add_to_group("glass_block_visuals")
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	attach_wall_shadow(visual, size, mesh)
	return visual

# Transparency affects only camera visibility. An opaque, shadow-only surface
# keeps the light occlusion identical to the full physical wall.
static func attach_wall_shadow(wall: Node3D, size: Vector3, existing_mesh: BoxMesh = null) -> MeshInstance3D:
	var previous := wall.get_node_or_null("WallShadowCaster") as MeshInstance3D
	if previous != null:
		return previous
	if _shadow_material == null:
		_shadow_material = StandardMaterial3D.new()
		_shadow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var proxy := MeshInstance3D.new()
	proxy.name = "WallShadowCaster"
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	proxy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var mesh := existing_mesh
	if mesh == null:
		mesh = _wall_box(size)
	proxy.mesh = mesh
	proxy.material_override = _shadow_material
	wall.add_child(proxy)
	return proxy

# Wall visuals and shadow proxies are identical immutable boxes of the same size.
static func _wall_box(size: Vector3) -> BoxMesh:
	if not _shadow_meshes.has(size):
		if _shadow_meshes.size() >= 4096:
			_shadow_meshes.clear()
		var shared := BoxMesh.new()
		shared.size = size
		_shadow_meshes[size] = shared
	return _shadow_meshes[size]

static func floor_material(kind: String) -> ShaderMaterial:
	_prepare_pilot_shader()
	if _cache.has(kind):
		return _cache[kind]
	var mat := ShaderMaterial.new()
	mat.shader = SURFACE_SHADER
	var path := "res://assets/textures/floors/%s.png" % kind
	if not ResourceLoader.exists(path):
		path = "res://assets/textures/floors/hall.png"
	mat.set_shader_parameter("floor_texture", load(path) as Texture2D)
	mat.set_shader_parameter("slab_edge_texture", preload("res://assets/textures/walls/expedition/wall_art_concrete.png"))
	mat.set_shader_parameter("tile_span", 4.0 if kind in ["workshop", "storage", "ruins"] else 2.4)
	PBR.set_floor(mat, kind)
	_cache[kind] = mat
	return mat
