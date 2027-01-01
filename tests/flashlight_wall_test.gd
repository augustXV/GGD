extends Node

const SURFACE = preload("res://scripts/building/base_surface.gd")
var failures := 0
func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, text: String) -> void:
	print("PASS: " if ok else "FAIL: ", text)
	if not ok:
		failures += 1

func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame
func _draw(n: int) -> void:
	for i in range(n):
		await RenderingServer.frame_post_draw
func _sample(img: Image, p: Vector2) -> float:
	var result := 0.0
	for x in range(-4, 5):
		for y in range(-4, 5):
			result += img.get_pixel(int(p.x) + x, int(p.y) + y).get_luminance()
	return result / 81.0

func _run() -> void:
	var fixture := Node3D.new()
	get_tree().root.add_child(fixture)
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03,0.03,0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.08
	world.environment = env
	fixture.add_child(world)
	var floor_mesh := MeshInstance3D.new()
	var floor_box := BoxMesh.new()
	floor_box.size = Vector3(9,0.1,10)
	floor_mesh.mesh = floor_box
	floor_mesh.position.y = -0.05
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.7,0.7,0.7)
	mat.roughness = 1.0
	floor_mesh.material_override = mat
	fixture.add_child(floor_mesh)
	var wall := SURFACE.wall_visual(Vector3(8,2.7,0.30), "wall_shared_concrete_panel")
	wall.position = Vector3(0,1.35,0)
	fixture.add_child(wall)
	SURFACE.update_wall_fade(Vector3(0,0.4,-0.7), Vector3(0.577,0.577,0.577))
	check(wall.call("opacity_at", Vector3(0,2.0,0.05)) < 0.05, "Wall visually hidden at near distance")
	var spot := SpotLight3D.new()
	spot.position = Vector3(0,1.4,3.5)
	spot.spot_range = 15.0
	spot.spot_angle = 48.0
	spot.light_energy = 5.0
	spot.shadow_enabled = true
	spot.shadow_bias = 0.035
	spot.shadow_normal_bias = 0.2
	fixture.add_child(spot)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 10.0
	cam.position = Vector3(0,11,0)
	cam.rotation.x = -PI * 0.5
	fixture.add_child(cam)
	cam.make_current()
	await _frames(4)
	if DisplayServer.get_name() != "headless":
		spot.hide()
		await _draw(6)
		var off := get_viewport().get_texture().get_image()
		spot.show()
		await _draw(8)
		var on := get_viewport().get_texture().get_image()
		var a := cam.unproject_position(Vector3(0,0.01,0.65))
		var b := cam.unproject_position(Vector3(0,0.01,-2.3))
		var front_delta := _sample(on,a)-_sample(off,a)
		var back_delta := _sample(on,b)-_sample(off,b)
		print("LIGHT TEST front=",front_delta," behind=",back_delta)
		on.save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/flashlight_occlusion.png"))
		check(front_delta > 0.06, "Flashlight actually illuminates near side")
		check(back_delta < maxf(0.018,front_delta*0.10), "Hidden wall blocks light on far side")
	fixture.queue_free()
	await get_tree().process_frame
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await _frames(10)
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var cap := player.get_node("CollisionShape3D").shape as CapsuleShape3D
	var light_offset := player.to_local(player.flashlight.global_position)
	check(Vector2(light_offset.x,light_offset.z).length() < cap.radius - 0.02, "Flashlight origin stays inside collision radius against wall")
	player.set_crouching(true)
	var crouch_offset := player.to_local(player.flashlight.global_position)
	check(Vector2(crouch_offset.x,crouch_offset.z).length() < cap.radius - 0.02, "Crouching flashlight also remains inside collision radius")
	player.set_crouching(false)
	if DisplayServer.get_name() != "headless":
		player.global_position = Vector3(0,0.25,0)
		player.set_physics_process(false)
		player.visual_pivot.rotation.y = 0.0
		await _frames(35)
		var actual_cam := get_viewport().get_camera_3d()
		var residents := get_tree().get_nodes_in_group("residents")
		for resident in residents:
			resident.set_physics_process(false)
		player.flashlight.hide()
		await _draw(6)
		var off := get_viewport().get_texture().get_image()
		player.flashlight.show()
		await _draw(8)
		var on := get_viewport().get_texture().get_image()
		var best := 0.0
		var lit_samples := 0
		for zz in range(1,7):
			for xx in range(-2,3):
				var point := player.global_position + Vector3(float(xx),-0.23,-float(zz))
				var pixel := actual_cam.unproject_position(point)
				var delta := _sample(on,pixel)-_sample(off,pixel)
				best = maxf(best,delta)
				if delta > 0.035:
					lit_samples += 1
		print("ACTUAL PLAYER LIGHT max=",best," lit samples=",lit_samples)
		check(best > 0.06 and lit_samples >= 2, "Real Warden model does not block its own flashlight")
		on.save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/flashlight_base_actual.png"))
		for resident in residents:
			resident.set_physics_process(true)
		player.set_physics_process(true)
	var base_total := 0
	var base_shadows := 0
	for visual: MeshInstance3D in get_tree().get_nodes_in_group("base_wall_visuals"):
		base_total += 1
		var shadow := visual.get_node_or_null("WallShadowCaster") as MeshInstance3D
		if shadow != null and shadow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			base_shadows += 1
	check(base_total > 0 and base_shadows == base_total, "Base all visually fading walls have opaque shadow geometry")
	EconomyManager.add_resource("fuel", 30)
	var d: Dictionary = ExpeditionManager.get_floor_destinations()[0]
	check(ExpeditionManager.start_destination(str(d.floor_number), [], true, false), "Real numbered raid starts")
	await _frames(10)
	var sector := ExpeditionManager.active_sector
	var total := 0
	var shadows := 0
	for room: ModularRoom in sector._get_all_modular_rooms():
		for container_name in ["Walls", "Sockets"]:
			var container := room.get_node_or_null(container_name)
			if container == null:
				continue
			for wall_node: CSGBox3D in container.find_children("*","CSGBox3D",true,false):
				if not wall_node.visible or wall_node.is_queued_for_deletion():
					continue
				total += 1
				var shadow := wall_node.get_node_or_null("WallShadowCaster") as MeshInstance3D
				if shadow != null and shadow.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
					shadows += 1
	check(total > 0 and total == shadows, "All visible CSG walls cast shadow through separate opaque geometry (%d/%d)" % [shadows,total])
	while sector.nav_region.is_baking():
		await get_tree().process_frame
	ExpeditionManager.evacuate()
	await _frames(2)
	print("FLASHLIGHT WALL RESULT: ",failures," failures")
	get_tree().quit(failures)
