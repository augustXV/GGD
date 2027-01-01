extends MeshInstance3D

func _ready() -> void:
	add_to_group("base_wall_visuals")

# CPU counterpart of base_wall.gdshader, used for wall-mounted details.
const CUT_RADIUS := 8.0
static func cut_weight(point: Vector3, floor_y: float, height: float, center: Vector3, camera: Vector3) -> float:
	var flat := Vector2(camera.x, camera.z)
	var horizontal := flat.length()
	if horizontal < 0.01 or not center.is_finite():
		return 0.0
	var dir := flat / horizontal
	var d := Vector2(point.x - center.x, point.z - center.z)
	var forward := d.dot(dir)
	var lateral := absf(d.x * dir.y - d.y * dir.x)
	var slope := maxf(camera.y / horizontal, 0.12)
	var reach := clampf((floor_y + height - center.y - 0.08) / slope, 0.0, CUT_RADIUS)
	if reach <= 0.0:
		return 0.0
	var front := smoothstep(-0.45, -0.08, forward)
	var side := 1.0 - smoothstep(0.35, 0.90, lateral)
	var depth := 1.0 - smoothstep(maxf(0.0, reach - 0.35), reach + 0.05, forward)
	var floor_match := 1.0 - smoothstep(0.7, 1.3, absf(floor_y - center.y))
	return front * side * depth * floor_match

static func cut_height(point: Vector3, floor_y: float, height: float, center: Vector3, camera: Vector3) -> float:
	var weight := cut_weight(point, floor_y, height, center, camera)
	if weight <= 0.0:
		return height
	var flat := Vector2(camera.x, camera.z)
	var dir := flat.normalized()
	var forward := Vector2(point.x - center.x, point.z - center.z).dot(dir)
	var slope := maxf(camera.y / flat.length(), 0.12)
	var clear_height := clampf(center.y + maxf(forward, 0.0) * slope - floor_y - 0.08, minf(0.15, height), height)
	return lerpf(height, clear_height, weight)

func opacity_at(world_point: Vector3, screen_uv: Vector2 = Vector2(0.5, 0.5)) -> float:
	return wall_opacity(self, world_point, screen_uv)

static func wall_opacity(wall: GeometryInstance3D, point: Vector3, _screen_uv: Vector2) -> float:
	var mat: ShaderMaterial
	if wall is CSGBox3D:
		mat = wall.material as ShaderMaterial
	elif wall is MeshInstance3D:
		mat = wall.material_override as ShaderMaterial
	if mat == null or not bool(mat.get_shader_parameter("cutaway_enabled")):
		return 1.0
	var center_value: Variant = mat.get_shader_parameter("fade_center")
	var camera_value: Variant = mat.get_shader_parameter("fade_camera")
	if not center_value is Vector3 or not camera_value is Vector3:
		return 1.0
	var center: Vector3 = center_value
	var camera: Vector3 = camera_value
	var height: float = mat.get_shader_parameter("wall_height")
	var floor_y := wall.to_global(Vector3(0, -height * 0.5, 0)).y
	var edges: Vector4 = mat.get_shader_parameter("room_edges")
	var top := floor_y + height
	if edges.z > edges.x and edges.w > edges.y:
		# Sample the supporting wall rather than the projecting lamp or plaque.
		var local := wall.to_local(point)
		var size := wall.get_aabb().size
		local[0 if size.x < size.z else 2] = 0.0
		var p := wall.to_global(local)
		var faces_x := (absf(wall.global_basis.x.x)>0.5) == (size.x<size.z)
		var front_x := faces_x and absf(camera.x)>0.05 and absf(p.x-(edges.z if camera.x>=0 else edges.x))<=0.68 and p.z>=edges.y-0.12 and p.z<=edges.w+0.12
		var front_z := not faces_x and absf(camera.z)>0.05 and absf(p.z-(edges.w if camera.z>=0 else edges.y))<=0.68 and p.x>=edges.x-0.12 and p.x<=edges.z+0.12
		if (front_x or front_z) and absf(floor_y-center.y)<1.05:
			top = floor_y + minf(0.48,height)
	else:
		top = floor_y + cut_height(point, floor_y, height, center, camera)
	return 1.0 - smoothstep(top - 0.06, top + 0.06, point.y)
