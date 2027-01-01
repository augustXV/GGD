extends Node3D

const CFG := preload("res://data/default_expedition_config.tres")
const ART := preload("res://tests/test_artifacts.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ",label)

func _ready() -> void:
	call_deferred("run")

# Standalone visual probe; the actual walk test never moves a player by hand.
func run() -> void:
	if DisplayServer.get_name()=="headless":
		print("Greenhouse visual probe requires a renderer")
		get_tree().quit(1)
		return
	var env := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("15191c")
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	settings.ambient_light_color = Color("a7a9ae")
	settings.ambient_light_energy = 0.48
	env.environment = settings
	add_child(env)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	add_child(camera)
	camera.current = true
	var sector := ExpeditionSector.new()
	sector.building_config = load(ExpeditionManager.BUILDING_CONFIG_PATH)
	sector.systems_enabled = false
	add_child(sector)
	sector.build("deep",CFG,"GREENHOUSE",78533)
	var landmark: ModularRoom = sector._landmark
	check(is_instance_valid(landmark),"greenhouse landmark")
	if not is_instance_valid(landmark):
		get_tree().quit(1)
		return
	var focus := Node3D.new()
	focus.name = "PreviewFocus"
	add_child(focus)
	focus.add_to_group("player")
	focus.global_position = landmark.to_global(Vector3(21,0.1,19))
	ExpeditionManager.active_sector = sector
	var grid = sector.lighting
	var panel: TechPanel = grid.sectors[landmark]
	grid.switch(panel,true,false)
	var lamp: Node3D
	for candidate in get_tree().get_nodes_in_group("raid_lamps"):
		if sector.is_ancestor_of(candidate) and candidate.phyto_material!=null:
			lamp = candidate
			if candidate.room==landmark:
				break
	check(is_instance_valid(lamp),"real phytolamp")
	if not is_instance_valid(lamp):
		ExpeditionManager.active_sector = null
		get_tree().quit(1)
		return
	for view in ["hall","lamp"]:
		var point: Vector3 = landmark.to_global(Vector3(21,0.1,19)) if view=="hall" else lamp.global_position-Vector3.UP*1.3
		focus.global_position = point
		camera.size = 32 if view=="hall" else 11
		camera.global_position = point+Vector3(12,17,14)
		camera.look_at(point)
		grid.last_focus = Vector3.INF
		for i in 30:
			await get_tree().process_frame
		check(lamp.phyto_material.emission_energy_multiplier>=0,"phytolamp material")
		var start := Time.get_ticks_usec()
		for i in 60:
			await RenderingServer.frame_post_draw
		var seconds := (Time.get_ticks_usec()-start)/1000000.0
		print("GREENHOUSE VISUAL ",view," fps=",60.0/maxf(seconds,0.001)," pool=",grid.pool.size(),
			" material=",lamp.phyto_material.resource_path," glow=",lamp.glow,
			" draw_calls=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var path := ART.path("res://.godot/dev-tests/traces-patrol-stage8/greenhouse-"+view+".png")
		check(get_viewport().get_texture().get_image().save_png(path)==OK,"save "+view)
	ExpeditionManager.active_sector = null
	print("GREENHOUSE VISUAL failures=",failures)
	get_tree().quit(1 if failures else 0)
