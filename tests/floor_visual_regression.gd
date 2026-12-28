extends Node
const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ", message)
	if not ok:
		failures += 1

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _run() -> void:
	var hall := SURFACE.floor_material("hall")
	check(hall.get_shader_parameter("period_pattern") is Texture2D and hall.get_shader_parameter("pattern_mix") > 0.7, "Readable period hall seams preserved over PBR")
	check(hall.get_shader_parameter("slab_edge_texture") is Texture2D, "Concrete texture bound on vertical slab edges")
	var paper := SURFACE.wall_material("wall_base_apartment_wallpaper", 2.5)
	check(paper.get_shader_parameter("wallpaper_print") > 0.0, "Readable wallpaper motif enabled")
	var work := SURFACE.floor_material("workshop")
	check(work.get_shader_parameter("period_pattern") is Texture2D and work.get_shader_parameter("pattern_mix") > 0.3, "Concrete floor has wear and visible seams")
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	EconomyManager.add_resource("fuel",30)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false), "Launch real residential floor")
	await frames(35)
	var sector := ExpeditionManager.active_sector
	if sector == null:
		get_tree().quit(1)
		return
	while sector.nav_region.is_baking():
		await get_tree().process_frame
	var count := 0
	var unculled := 0
	var textured := 0
	var supports := 0
	var aligned := 0
	var slabs := 0
	for node in get_tree().get_nodes_in_group("structural_floor_visuals"):
		if not sector.is_ancestor_of(node):
			continue
		var mesh := node as MeshInstance3D
		count += 1
		if mesh.visibility_range_begin == 0 and mesh.visibility_range_end == 0:
			unculled += 1
		if mesh.material_override is ShaderMaterial and mesh.material_override.shader == hall.shader:
			textured += 1
		if mesh.name == "StructuralFloorSupport":
			supports += 1
			check(mesh.get_child_count() == 0, "Support is visual only")
		if mesh.name == "StructuralFloor":
			var body := mesh.get_parent() as StaticBody3D
			var collider := body.get_child(0) as CollisionShape3D
			var size := (collider.shape as BoxShape3D).size
			var visible := (mesh.mesh as BoxMesh).size
			slabs += 1
			if is_equal_approx(mesh.position.y + visible.y * 0.5, collider.position.y + size.y * 0.5) and visible.y >= size.y:
				aligned += 1
	check(count > 30 and count == unculled, "Every stair, ramp, slab and room floor stays visible: %d/%d" % [unculled,count])
	check(count == textured, "All structural surfaces use tiled material: %d/%d" % [textured,count])
	check(slabs > 0 and aligned == slabs, "Visual slab tops unchanged relative to colliders: %d/%d" % [aligned,slabs])
	check(supports > 0, "Residential crossing foundations close the exposed void")
	print("FLOOR VISUAL RESULT: ", failures)
	get_tree().quit(failures)
