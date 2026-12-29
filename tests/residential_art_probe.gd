extends Node

# Controlled visual A/B with fixed cameras and original real scenes. Captures
# are optional; measurements are diagnostic, not FPS acceptance thresholds.
const SURFACE := preload("res://scripts/building/base_surface.gd")
var tag := "a"
func _ready():
	process_mode=Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")
func frames(n):
	for i in n: await get_tree().physics_frame
func snap(name):
	for i in 12: await RenderingServer.frame_post_draw
	if "--capture" not in OS.get_cmdline_user_args():
		return
	var path := preload("res://tests/test_artifacts.gd").path("res://.godot/ggd-art-"+tag+"-"+str(get_viewport().size.y)+"-"+name+".png")
	if FileAccess.file_exists(path):
		print("FAIL refusing to overwrite capture ", path)
		get_tree().quit(1)
		return
	get_viewport().get_texture().get_image().save_png(path)
func choose_flat(room: Node):
	var flats:=room.find_children("Flat*","Node3D",true,false)
	for f in flats:
		if f.is_in_group("expedition_flats") and f.get_meta("wear",0)>=2: return f
	return flats[0]
func choose_tile(flat: Node):
	for c in flat.get_children():
		if c.is_in_group("audio_floor_tiles") and c.get_meta("audio_surface")=="parquet": return c
	return flat
func _run():
	if DisplayServer.get_name()=="headless":
		print("FAIL visual probe requires GPU")
		get_tree().quit(1)
		return
	var version := preload("res://scripts/expedition/residential_art_pilot.gd").version()
	if version>0: tag="b" if version==1 else "v2"
	if "--preview" in OS.get_cmdline_user_args():
		var scene=preload("res://scenes/room_preview.tscn").instantiate()
		add_child(scene)
		while not is_instance_valid(scene.room): await get_tree().process_frame
		for i in scene.biome.item_count:
			if scene.biome.get_item_text(i)=="RESIDENTIAL": scene.biome.select(i)
		for i in scene.variant.item_count:
			if scene.variant.get_item_text(i)=="apartments": scene.variant.select(i)
		for i in scene.modules.item_count:
			if scene.modules.get_item_text(i)=="room_template_1x1": scene.modules.select(i)
		scene.rebuild()
		await frames(20)
		for layer in scene.find_children("*","CanvasLayer",true,false): layer.hide()
		var flat=choose_flat(scene.room)
		var tile=choose_tile(flat)
		var at:Vector3=tile.global_position
		scene.camera.h_offset=0
		scene.camera.global_position=at+Vector3(10,12,10)
		scene.camera.look_at(at)
		scene.camera.size=14
		await snap("preview")
		get_tree().quit()
		return
	GameManager.current_floor_id="54321"
	var main=preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene=main
	await frames(30)
	EconomyManager.add_resource("fuel",30)
	var start:=Time.get_ticks_usec()
	if not ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false,54320):
		print("FAIL start")
		get_tree().quit(1)
		return
	var s:=ExpeditionManager.active_sector
	var deadline := Time.get_ticks_msec()+15000
	while s.nav_region.is_baking() or s.nav_region.navigation_mesh.get_polygon_count()==0:
		if Time.get_ticks_msec()>deadline:
			print("FAIL nav bake timeout")
			get_tree().quit(1)
			return
		await get_tree().process_frame
	await get_tree().physics_frame
	print("ART_READY ",Time.get_ticks_usec()-start," ",s.fill_usec)
	var room:ModularRoom
	for r in s.generator._placed_rooms:
		if r.has_meta("flat_count"):
			room=r
			break
	var flat=choose_flat(room)
	var tile=choose_tile(flat)
	var at:Vector3=tile.global_position+Vector3.UP*0.25
	print("ART_VIEW ",room.room_id," ",flat.name," ",tile.name," ",at)
	var player=ExpeditionManager.squad_manager.get_active_leader()
	var cam=get_viewport().get_camera_3d()
	get_tree().paused=true
	for layer in main.find_children("*","CanvasLayer",true,false): layer.hide()
	player.global_position=at
	player.velocity=Vector3.ZERO
	player.visual_pivot.rotation.y=0
	cam.global_position=at+Vector3(10,12,10)
	cam.look_at(at)
	cam.size=14
	SURFACE.update_wall_fade(at,cam.global_basis.z)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),true)
	for phase in ["steady","alarm","flashlight"]:
		GameManager.current_phase=GameManager.Phase.SAMOSBOR if phase=="alarm" else GameManager.Phase.DAY
		player.set_flashlight_enabled(phase=="flashlight")
		s.lighting.clock=10
		s.lighting.timer=0
		s.lighting.refresh_left=0
		s.lighting.last_focus=Vector3.INF
		s.lighting.invalidate_lamp_schedule()
		for light in s.lighting.pool: light.hide()
		s.lighting.assigned.clear()
		s.lighting._process(0.075)
		await snap(phase)
		for lap in 3:
			var ts:Array[float]=[]
			var gpu:=0.0
			var cpu:=0.0
			var draws:=0.0
			var tris:=0.0
			for i in 180:
				var t:=Time.get_ticks_usec()
				s.lighting._process(1.0/60)
				await get_tree().process_frame
				if i<36: continue
				ts.append((Time.get_ticks_usec()-t)/1000.0)
				gpu+=RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
				cpu+=RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid())
				draws+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
				tris+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
			ts.sort()
			print("ART_SAMPLE ",JSON.stringify({"mode":phase,"lap":lap,"viewport":str(get_viewport().size),"gpu":gpu/144,"render_cpu":cpu/144,"p95":ts[int(ts.size()*0.95)],"draws":draws/144,"tris":tris/144,"ram":Performance.get_monitor(Performance.MEMORY_STATIC)/1048576.0,"vram":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0}))
	get_tree().paused=false
	get_tree().quit()
