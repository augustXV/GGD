extends Node

const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func _run() -> void:
	var paths := {}
	for kind in ["hall","living","parquet","boards","kitchen","bath","cold","workshop","storage","ruins"]:
		var material := SURFACE.floor_material(kind)
		var texture := material.get_shader_parameter("floor_texture") as Texture2D
		_check(texture != null and texture.get_size() == Vector2(1024,1024) and texture.resource_path.contains("polyhaven/"), "Floor texture: " + kind)
		if texture != null:
			paths[texture.resource_path] = true
		_check(material.get_shader_parameter("has_pbr") and material.get_shader_parameter("floor_normal") is Texture2D and material.get_shader_parameter("floor_roughness") is Texture2D, "PBR floor maps: " + kind)
		_check(SURFACE.floor_material(kind) == material, "Shared floor: " + kind)
	_check(paths.size() == 10, "Ten distinct floor materials")
	for old_name in WallMaterialLibrary.ART:
		var mat := WallMaterialLibrary.get_material(old_name,false)
		_check(mat != null and mat.has_meta("pbr_profile") and mat.normal_enabled and mat.roughness_texture != null, "Period wall PBR: " + old_name)
		var authored := mat.get_meta("authored_albedo") as Texture2D
		_check(authored != null and authored.resource_path.contains("wall_art_"), "Authored period art retained: " + old_name)
		var shader := SURFACE.wall_material(old_name,2.5)
		_check(shader.get_shader_parameter("has_pbr") and shader.get_shader_parameter("detail_normal") is Texture2D, "Wall shader PBR: " + old_name)
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 30:
		await get_tree().physics_frame
	var wall := get_tree().get_first_node_in_group("glass_block_visuals") as MeshInstance3D
	_check(wall != null, "Glass block partition in home base")
	if wall != null:
		var material := wall.material_override as ShaderMaterial
		_check(material != null and material.get_shader_parameter("glass_blocks") == true, "Real mesh uses glass-block material")
		_check(wall.get_node_or_null("WallShadowCaster") != null, "Opaque shadow proxy retained")
		var body := wall.get_parent() as StaticBody3D
		_check(body != null and body.get_child(0) is CollisionShape3D, "Full glass wall collider")
		var pos := wall.global_position
		var query := PhysicsRayQueryParameters3D.create(pos - Vector3.BACK * 0.5, pos + Vector3.BACK * 0.5)
		var hit := wall.get_world_3d().direct_space_state.intersect_ray(query)
		_check(hit.get("collider") == body, "Ray stops at glass partition")
		if DisplayServer.get_name() != "headless":
			for floor_: BuildingFloor in main.find_children("*","BuildingFloor",true,false):
				floor_.set_process(false)
			var camera := Camera3D.new()
			camera.projection = Camera3D.PROJECTION_ORTHOGONAL
			camera.size = 8.6
			get_tree().root.add_child(camera)
			camera.global_position = pos + Vector3(5,5.8,-8)
			camera.look_at(pos + Vector3(0,0,0.45))
			camera.make_current()
			SURFACE.update_wall_fade(Vector3(10000,0,10000),camera.global_basis.z)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/period_base_glass.png"))
	var stall_root := Node3D.new()
	stall_root.position = Vector3(300,0,300)
	add_child(stall_root)
	preload("res://scripts/expedition/hall_stalls.gd").build(stall_root,Vector3.ZERO,0,"texture_test",{})
	await get_tree().physics_frame
	var medical_glass := 0
	for panel: MeshInstance3D in get_tree().get_nodes_in_group("glass_block_visuals"):
		if stall_root.is_ancestor_of(panel):
			medical_glass += 1
	_check(medical_glass == 1, "Medical station uses glass-block partition")
	print("PERIOD ART: ", "OK" if failures == 0 else "FAIL", " | failures=",failures)
	get_tree().quit(failures)
