extends Node

const DRESSING := preload("res://scripts/building/room_dressing.gd")
const PART := preload("res://scripts/expedition/interior_parts.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	print("PASS: " if ok else "FAIL: ",message)
	if not ok: failures += 1

func verify_geometry(scope: Node, name_: String) -> void:
	var count := 0
	var limited := 0
	for mesh: MeshInstance3D in scope.find_children("*","MeshInstance3D",true,false):
		count += 1
		if mesh.visibility_range_begin != 0.0 or mesh.visibility_range_end != 0.0:
			limited += 1
	check(count>100 and limited==0,"%s: %d meshes, %d artificial distance limits" % [name_,count,limited])

func render_probe() -> void:
	if DisplayServer.get_name()=="headless": return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(640,360)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var root := Node3D.new()
	viewport.add_child(root)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 36
	root.add_child(camera)
	camera.position = Vector3(10,12,10)
	camera.look_at(Vector3.ZERO)
	camera.make_current()
	var point := Vector3(-12,0,-12)
	var prop := DRESSING.prop(root,"bunker_carton",point,Vector3(1,1,1))
	var red := StandardMaterial3D.new()
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.albedo_color = Color(1,0,0)
	for mesh: MeshInstance3D in prop.find_children("*","MeshInstance3D",true,false):
		mesh.material_override = red
	var count := 0
	for shift in [Vector3(-10,0,-10),Vector3.ZERO]:
		camera.position = Vector3(10,12,10)+shift
		camera.look_at(shift)
		for i in 3: await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := viewport.get_texture().get_image()
		var pixels := 0
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x,y)
				if c.r>0.6 and c.g<0.2 and c.b<0.2: pixels+=1
		print("RENDER carton camera_distance=",camera.global_position.distance_to(point)," red_pixels=",pixels)
		if pixels>8: count+=1
		img.save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/object_visibility_%d.png" % int(camera.global_position.distance_to(point))))
	check(count==2,"Same carton actually renders near and far at max zoom")
	viewport.queue_free()

func _run() -> void:
	await render_probe()
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25: await get_tree().physics_frame
	var base := main.get_node("BuildingManager").get_child(0)
	verify_geometry(base,"Base")
	EconomyManager.add_resource("fuel",30)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Expedition started")
	var sector := ExpeditionManager.active_sector
	for i in 35: await get_tree().physics_frame
	while sector.nav_region.is_baking(): await get_tree().process_frame
	verify_geometry(sector,"Expedition")
	var lamps := get_tree().get_nodes_in_group("raid_lamps")
	var visible_lamps := 0
	for lamp in lamps:
		if is_instance_valid(lamp.visual) and lamp.visual.is_visible_in_tree(): visible_lamps+=1
	check(lamps.size()>100 and visible_lamps==lamps.size(),"All physical lamp bodies exist, including distant ones (%d/%d)" % [visible_lamps,lamps.size()])
	var actor := ExpeditionManager.squad_manager.get_active_leader()
	var old := actor.global_position
	actor.set_physics_process(false)
	var rooms := sector._get_non_entry_rooms()
	actor.global_position = rooms.back().global_position + Vector3.UP*0.2
	for i in 35: await get_tree().physics_frame
	var remaining := 0
	for lamp in lamps:
		if is_instance_valid(lamp.visual) and lamp.visual.is_visible_in_tree():remaining+=1
	check(remaining==lamps.size(),"Moving across the floor does not delete or hide lamp bodies")
	actor.global_position = old
	print("OBJECT VISIBILITY RESULT: ",failures)
	get_tree().quit(failures)