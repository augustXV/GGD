extends MeshInstance3D

func _ready() -> void:
	add_to_group("base_wall_visuals")

# CPU reference of the shader for the visibility regression test.
func opacity_at(world_point: Vector3, screen_uv: Vector2 = Vector2(0.5, 0.5)) -> float:
	return wall_opacity(self, world_point, screen_uv)

static func wall_opacity(wall: GeometryInstance3D, world_point: Vector3, _screen_uv: Vector2) -> float:
	var mat: ShaderMaterial
	if wall is CSGBox3D:
		mat = wall.material as ShaderMaterial
	elif wall is MeshInstance3D:
		mat = wall.material_override as ShaderMaterial
	if mat == null:
		return 1.0
	var center_value = mat.get_shader_parameter("fade_center")
	var camera_value = mat.get_shader_parameter("fade_camera")
	if not center_value is Vector3 or not camera_value is Vector3:
		return 1.0
	var center: Vector3 = center_value
	var camera: Vector3 = camera_value
	var dir := Vector2(camera.x, camera.z).normalized()
	var offset := Vector2(world_point.x - center.x, world_point.z - center.z)
	var forward := offset.dot(dir)
	var height: float = mat.get_shader_parameter("wall_height")
	var bottom: float = mat.get_shader_parameter("wall_bottom")
	var reach := (height + bottom) * Vector2(camera.x, camera.z).length() / maxf(camera.y, 0.2)
	var distance_to_projection := (offset - dir * clampf(forward, 0.0, reach)).length()
	var local_height := wall.to_local(world_point).y + height * 0.5 + bottom
	var same_floor := 1.0 - smoothstep(0.9, 1.5, absf(world_point.y - local_height - center.y))
	var reveal := (1.0 - smoothstep(float(mat.get_shader_parameter("fade_inner")), float(mat.get_shader_parameter("fade_radius")), distance_to_projection)) * same_floor
	var clip: Vector4 = mat.get_shader_parameter("room_clip")
	if clip.z>clip.x:
		var lo := Vector2(world_point.x-clip.x,world_point.z-clip.y)
		var hi := Vector2(clip.z-world_point.x,clip.w-world_point.z)
		var edge := Vector2(hi.x if dir.x>=0 else lo.x,hi.y if dir.y>=0 else lo.y)
		var inside := minf(minf(lo.x,lo.y),minf(hi.x,hi.y))>=-0.34
		var front := (absf(edge.x)<0.36 and absf(dir.x)>0.01) or (absf(edge.y)<0.36 and absf(dir.y)>0.01)
		reveal = 1.0 if inside and front else 0.0
	var cut_height := lerpf(height + bottom + 0.18, 0.27, reveal)
	var above := smoothstep(cut_height - 0.09, cut_height + 0.14, local_height)
	return 1.0 - (1.0 - float(mat.get_shader_parameter("min_opacity"))) * above * smoothstep(0.0, 0.30, reveal)