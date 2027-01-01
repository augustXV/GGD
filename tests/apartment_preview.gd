extends Node3D

const PLAN := preload("res://scripts/expedition/apartment_plan.gd")
const CATALOG := preload("res://scripts/expedition/apartment_catalog.gd")
const STAGE := preload("res://tests/apartment_catalog_test.gd")
const ART := preload("res://tests/test_artifacts.gd")

func _ready() -> void:
	call_deferred("_capture")

func _capture() -> void:
	if DisplayServer.get_name()=="headless":
		print("Preview requires a renderer")
		get_tree().quit(1)
		return
	var env := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("282c30")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("e0d5c0")
	settings.ambient_light_energy = 0.55
	env.environment = settings
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62,-28,0)
	sun.light_energy = 0.75
	sun.shadow_enabled = true
	add_child(sun)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	camera.current = true
	for plan: Dictionary in CATALOG.PLANS:
		var width := 8.9 if plan["size"]=="compact" else 17.8
		var compiled := PLAN.compile_plan(plan,width,false,false)
		if compiled.is_empty():
			print("FAIL preview ",plan.id)
			get_tree().quit(1)
			return
		for seed_value: int in ([41,0,7,92] if plan.id=="book" else [41]):
			var room := STAGE.stage(self,compiled,width,seed_value)
			camera.size = 15 if width<10 else 22
			camera.position = Vector3(width/2+4,31,13.5)
			camera.look_at(Vector3(width/2,0,4.5),Vector3.UP)
			for frame in 12:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var suffix := "" if seed_value==41 else "-seed-"+str(seed_value)
			var path := ART.path("res://.godot/dev-tests/apartment-"+str(plan.id)+suffix+".png")
			var err := get_viewport().get_texture().get_image().save_png(path)
			print("PREVIEW ",plan.id," seed=",seed_value," ",path," result=",err)
			room.free()
	get_tree().quit()
