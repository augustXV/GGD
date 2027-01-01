extends Node3D

const STAGE := preload("res://tests/worksite_variants_test.gd")
const PLAN := preload("res://scripts/expedition/worksite_plan.gd")
const LIB := preload("res://scripts/expedition/worksite_variants.gd")
const INNER := preload("res://scripts/expedition/inner_rooms.gd")
const ART := preload("res://tests/test_artifacts.gd")

func _ready() -> void:
	call_deferred("capture")

func capture() -> void:
	if DisplayServer.get_name()=="headless":
		print("Worksite preview requires a renderer")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.godot/dev-tests/worksite-stage6"))
	var env := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("282c30")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("e0d5c0")
	settings.ambient_light_energy = 0.65
	env.environment = settings
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-62,-28,0)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	add_child(sun)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	camera.current = true
	var errors := 0
	for activity: String in ["repair","clinic","seed"]:
		for option: Dictionary in LIB.PROFILES[activity]:
			var ctx: Array = [option.get("styles",[STAGE.CONTEXT[activity][0]])[0],option.get("biomes",[STAGE.CONTEXT[activity][1]])[0]]
			var chosen: Dictionary = {}
			var point := Vector3.ZERO
			var seed_value := -1
			for trial in 8192:
				if PLAN.select_profile(trial,0,activity,ctx[0],ctx[1],INNER.PURPOSES).get("id","")!=option.id:
					continue
				var data := STAGE.stage(self,activity,trial,0,{},ctx)
				var candidate: ModularRoom = data.room
				for zone: Dictionary in candidate.get_meta("inner_zones"):
					if zone.profile.get("id","")==option.id:
						var p: Vector2 = (zone.start+Vector2(zone.side_cut,zone.cut))*0.5*zone.side
						point = Vector3(p.x,0,p.y)
						chosen = data
						seed_value = trial
						break
				if not chosen.is_empty():
					break
				candidate.free()
			if chosen.is_empty():
				print("PREVIEW FAIL ",activity,"/",option.id)
				errors += 1
				continue
			var room: ModularRoom = chosen.room
			# Overview is a cutaway; collision and all interior walls remain intact.
			for child: Node in room.get_children():
				if child is Node3D and child.name not in ["Floor","FunctionalInterior"]:
					child.visible = false
			for detail in [false,true]:
				var focus := point if detail else Vector3.ZERO
				camera.size = 19 if detail else 54
				camera.position = focus+Vector3(13,21,17) if detail else Vector3(35,53,42)
				camera.look_at(focus,Vector3.UP)
				for frame in 10:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var suffix := "detail" if detail else "overview"
				var path := ART.path("res://.godot/dev-tests/worksite-stage6/worksite-"+activity+"-"+str(option.id)+"-"+suffix+".png")
				var result := get_viewport().get_texture().get_image().save_png(path)
				print("PREVIEW ",activity,"/",option.id," seed=",seed_value," ",suffix," result=",result," ",path)
				if result!=OK:
					errors += 1
			room.free()
	print("WORKSITE PREVIEW errors=",errors)
	get_tree().quit(1 if errors else 0)
