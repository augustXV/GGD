extends Node

const SURFACE := preload("res://scripts/building/base_surface.gd")
const WALL := preload("res://scripts/building/base_wall_visual.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label)

func _run() -> void:
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 20: await get_tree().physics_frame
	var wall: MeshInstance3D
	for candidate: MeshInstance3D in get_tree().get_nodes_in_group("base_wall_visuals"):
		var mat := candidate.material_override as ShaderMaterial
		if mat and bool(mat.get_shader_parameter("cutaway_enabled")):
			wall = candidate
			break
	check(is_instance_valid(wall), "Structural wall exists")
	if not is_instance_valid(wall):
		get_tree().quit(1)
		return
	var direction := Vector3(1, 1, 1).normalized()
	var toward := Vector3(direction.x, 0, direction.z).normalized()
	var mat := wall.material_override as ShaderMaterial
	var height: float = mat.get_shader_parameter("wall_height")
	var floor_y := wall.global_position.y - height * 0.5
	var top := Vector3(wall.global_position.x, floor_y + height * 0.8, wall.global_position.z)
	var foot := Vector3(top.x, floor_y + 0.1, top.z)
	var focus := Vector3(top.x, floor_y + 0.4, top.z) - toward * 1.2
	SURFACE.update_wall_fade(focus, direction)
	check(WALL.wall_opacity(wall, top, Vector2.ZERO) < 0.02, "Occluding upper wall is cut")
	check(WALL.wall_opacity(wall, foot, Vector2.ZERO) > 0.98, "Footing remains")
	check(WALL.wall_opacity(wall, top, Vector2.ONE) == WALL.wall_opacity(wall, top, Vector2.ZERO), "No screen-edge clipping")
	SURFACE.update_wall_fade(focus + Vector3.UP * 4, direction)
	check(WALL.wall_opacity(wall, top, Vector2.ZERO) > 0.98, "Other floors remain intact")
	SURFACE.update_wall_fade(focus + toward * 12, direction)
	check(WALL.wall_opacity(wall, top, Vector2.ZERO) > 0.98, "Wall restores away from player")
	print("WALL CUTAWAY: ", failures)
	get_tree().quit(failures)
