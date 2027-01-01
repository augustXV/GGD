extends SceneTree
const WALL := preload("res://scripts/building/base_wall_visual.gd")
var failed := 0
func _initialize() -> void:
	call_deferred("_run")
func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		print("FAIL: ", label)
func _run() -> void:
	var center := Vector3.ZERO
	var camera := Vector3(0, 1, 1).normalized()
	var near := WALL.cut_height(Vector3(0, 0, 0.35), 0, 2.7, center, camera)
	var far := WALL.cut_height(Vector3(0, 0, 1.75), 0, 2.7, center, camera)
	check(near < 0.4 and near < far, "cut grows when approaching wall")
	check(is_equal_approx(WALL.cut_height(Vector3(0, 0, -1), 0, 2.7, center, camera), 2.7), "wall behind player")
	check(is_equal_approx(WALL.cut_height(Vector3(2, 0, 1), 0, 2.7, center, camera), 2.7), "wall beside player")
	check(is_equal_approx(WALL.cut_height(Vector3(0, 0, 4), 0, 2.7, center, camera), 2.7), "wall beyond sightline")
	check(is_equal_approx(WALL.cut_height(Vector3(0, 4, 1), 4, 2.7, center, camera), 2.7), "other floor")
	var surface := preload("res://scripts/building/base_surface.gd")
	var wall: MeshInstance3D = surface.wall_visual(Vector3(0.2, 2.7, 4), "wall_base_apartment_wallpaper")
	check(bool((wall.material_override as ShaderMaterial).get_shader_parameter("cutaway_enabled")), "interior wall enabled")
	wall.free()
	print("WALL_PROJECTION_TEST failures=", failed)
	quit(failed)
