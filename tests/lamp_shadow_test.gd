extends Node

const SURFACE := preload("res://scripts/building/base_surface.gd")
const GRID := preload("res://scripts/expedition/raid_lighting.gd")
const PART := preload("res://scripts/expedition/interior_parts.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok:
		failures += 1

func draw_frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw

func brightness(img: Image, pos: Vector2) -> float:
	var value := 0.0
	for x in range(-4,5):
		for y in range(-4,5):
			value += img.get_pixel(int(pos.x)+x,int(pos.y)+y).get_luminance()
	return value/81.0

func _run() -> void:
	var root := Node3D.new()
	add_child(root)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.03,0.03,0.03)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.05
	root.add_child(world)
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(8,0.1,8)
	mesh.mesh = box
	mesh.position.y = -0.05
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.7,0.7,0.7)
	material.roughness = 1.0
	mesh.material_override = material
	root.add_child(mesh)
	var wall := SURFACE.wall_visual(Vector3(8,2.7,0.3),"wall_shared_concrete_panel")
	wall.position = Vector3(0,1.35,0)
	root.add_child(wall)
	SURFACE.update_wall_fade(Vector3(0,0.4,1.7),Vector3(0,1,0))
	check(wall.call("opacity_at",Vector3(0,2,0.05))<0.05,"Wall visually hides")
	var block := PART.solid(root,Vector3(3,0.5,3),Vector3.ONE)
	var block_visual := PART.part(block,Vector3.ZERO,Vector3.ONE,PART.STEEL)
	var trim := PART.part(block,Vector3.ZERO,Vector3(1.02,0.1,1.02),PART.IVORY)
	check(block_visual.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON,"Large physical block casts lamp shadow")
	check(trim.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,"Thin decorative trim stays cheap")
	var lights: Array[OmniLight3D] = []
	for i in 14:
		var light := GRID.make_source(i)
		light.position = Vector3(float(i-7)*0.30,2.25,1.7)
		light.omni_range = 6
		light.light_energy = 2.0/14.0
		root.add_child(light)
		lights.append(light)
	check(lights.all(func(light: OmniLight3D) -> bool: return light.shadow_enabled and light.omni_shadow_mode==OmniLight3D.SHADOW_CUBE),"All production lamp slots have cube shadows")
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 8
	camera.position = Vector3(0,9,0)
	camera.rotation.x = -PI*0.5
	root.add_child(camera)
	camera.make_current()
	if DisplayServer.get_name()!="headless":
		await draw_frames(8)
		var off := get_viewport().get_texture().get_image()
		var near := camera.unproject_position(Vector3(0,0.01,0.7))
		var far := camera.unproject_position(Vector3(0,0.01,-0.85))
		for index in [0,1,13]:
			var light := lights[index]
			light.light_energy = 2.0
			light.show()
			await draw_frames(8)
			var on := get_viewport().get_texture().get_image()
			var front := brightness(on,near)-brightness(off,near)
			var behind := brightness(on,far)-brightness(off,far)
			print("LAMP CUBE slot=",index," front=",front," behind=",behind)
			check(front>0.06,"Production lamp %s illuminates near side" % index)
			check(behind<maxf(0.025,front*0.12),"Hidden wall blocks lamp slot %s" % index)
			light.hide()
			light.light_energy = 2.0/14.0
		for light in lights: light.show()
		await draw_frames(20)
		var on_all := get_viewport().get_texture().get_image()
		var front := brightness(on_all,near)-brightness(off,near)
		var behind := brightness(on_all,far)-brightness(off,far)
		print("LAMP CUBE simultaneous 14 front=",front," behind=",behind)
		check(front>0.06,"Fourteen active lights illuminate near side")
		check(behind<maxf(0.025,front*0.12),"Fourteen active lights do not leak through hidden wall")
		on_all.save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/lamp_cube_occlusion_14.png"))
	print("LAMP SHADOW RESULT ",failures)
	get_tree().quit(failures)