extends Node
const LAB := preload("res://scenes/dev_fight.tscn")
const WAYPOINTS := [Vector3(-10,0,-6),Vector3(-8,0,-6),Vector3(-8,0,6),Vector3(-10,0,6)]
var lab: Node
var moving:=false
var waypoint:=0
var warmup:=10.0
var sample:=30.0
var repetitions:=3
var only:=""
var contact:=false
var uncapped:=false
var target_pixels:=Vector2i.ZERO
var failures:=0
var clock_values: Array[float]=[]

func _ready() -> void:
	call_deferred("_run")

func _physics_process(_dt: float) -> void:
	if not moving or not is_instance_valid(lab.squad) or GameManager.is_game_over:
		return
	var actor: PlayerController=lab.squad.get_active_leader()
	if not is_instance_valid(actor): return
	var target: Vector3=WAYPOINTS[waypoint]
	var offset:=target-actor.global_position
	offset.y=0
	if offset.length()<1.6:
		waypoint=(waypoint+1)%WAYPOINTS.size()
		offset=WAYPOINTS[waypoint]-actor.global_position
		offset.y=0
	var basis: Basis=lab.rig.get_active_camera().global_basis
	var right:=Vector3(basis.x.x,0,basis.x.z).normalized()
	var back:=Vector3(basis.z.x,0,basis.z.z).normalized()
	var d:=offset.normalized()
	_set_axis("move_left","move_right",d.dot(right))
	_set_axis("move_forward","move_backward",d.dot(back))
	Input.action_press("sprint")

func _set_axis(negative: String, positive: String, value: float) -> void:
	if value<0:
		Input.action_release(positive)
		Input.action_press(negative,-value)
	else:
		Input.action_release(negative)
		Input.action_press(positive,value)

func _release() -> void:
	moving=false
	for key in ["move_left","move_right","move_forward","move_backward","sprint"]: Input.action_release(key)

func percentile(values: Array,q: float) -> float:
	var sorted:=values.duplicate()
	sorted.sort()
	return float(sorted[int((sorted.size()-1)*q)]) if not sorted.is_empty() else 0.0

func stats(values: Array) -> Array:
	return [snappedf(percentile(values,.5),.001),snappedf(percentile(values,.95),.001),snappedf(percentile(values,.99),.001)]

func _run() -> void:
	if DisplayServer.get_name()=="headless":
		print("FAIL: GPU profile requires actual renderer")
		get_tree().quit(1)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--warmup="): warmup=float(arg.get_slice("=",1))
		elif arg.begins_with("--sample="): sample=float(arg.get_slice("=",1))
		elif arg.begins_with("--repeat="): repetitions=int(arg.get_slice("=",1))
		elif arg.begins_with("--only="): only=arg.get_slice("=",1)
		elif arg=="--contact": contact=true
		elif arg=="--uncapped": uncapped=true
		elif arg.begins_with("--target-render="):
			var parts:=arg.get_slice("=",1).split("x")
			target_pixels=Vector2i(int(parts[0]),int(parts[1]))
	if uncapped: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var cold_started:=Time.get_ticks_usec()
	lab=LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test: await get_tree().process_frame
	for i in range(5): await RenderingServer.frame_post_draw
	var cold_ms:=(Time.get_ticks_usec()-cold_started)/1000.0
	var rendered: Vector2i=get_viewport().get_texture().get_image().get_size()
	if target_pixels!=Vector2i.ZERO and rendered!=target_pixels:
		# Verify physical image size, not merely OS window or logical UI dimensions.
		for i in range(2):
			get_window().size=Vector2i(Vector2(get_window().size)*Vector2(target_pixels)/Vector2(rendered))
			for j in range(10): await RenderingServer.frame_post_draw
			rendered=get_viewport().get_texture().get_image().get_size()
			if rendered==target_pixels: break
	var rid:=get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid,true)
	print("FIGHT_PERF_CONFIG ",JSON.stringify({"window":str(get_window().size),"logical_viewport":str(get_viewport().get_visible_rect().size),"render_texture":str(get_viewport().get_texture().get_size()),"pixel_image":str(rendered),"target_pixels":str(target_pixels),"cold_scene_first_draw_ms":cold_ms,"renderer":RenderingServer.get_current_rendering_method(),"gpu":RenderingServer.get_video_adapter_name(),"vsync":DisplayServer.window_get_vsync_mode(),"physics_hz":Engine.physics_ticks_per_second,"max_fps":Engine.max_fps,"warm_s":warmup,"sample_s":sample,"repetitions":repetitions,"profile":"original close combat, ammo 24" if contact else "sustained active patrols and moving squad, no ammo, separation by distance (no gameplay overrides)"}))
	for squad in [1,3]:
		for count in [1,5,10,20]:
			if not only.is_empty() and only!="%d:%d"%[squad,count]: continue
			for attempt in range(repetitions):
				await _lap(squad,count,attempt,rid)
	_release()
	ExpeditionManager.squad_manager=null
	ExpeditionManager.is_expedition_active=false
	lab.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(.6).timeout
	print("FIGHT_PERF_RESULT ",failures)
	get_tree().quit(1 if failures else 0)

func _lap(squad_size: int,count: int,attempt: int,rid: RID) -> void:
	_release()
	var reset_started:=Time.get_ticks_usec()
	await lab.rebuild({"seed":12345,"squad":squad_size,"enemies":count,"kind":0,"scenario":2 if contact else 0,"ammo":24 if contact else 0,"meds":6})
	lab.panel.hide()
	lab.rig.camera.size=14.0
	lab.rig._target_zoom_size=14.0
	waypoint=0
	if not contact:
		# Normal patrol AI on the far side: maintain all active bodies for 40 s
		# without invulnerability, disabling AI, or repeatedly resetting HP.
		for i in range(lab.squad.members.size()):
			var actor: PlayerController=lab.squad.members[i]
			actor.position=Vector3(-9.5,0.05,(-1+i)*1.3)
			actor.velocity=Vector3.ZERO
		for i in range(lab.foes.size()):
			var foe: PossessedEnemy=lab.foes[i]
			var origin:=Vector3(5.2+float(i%4)*1.45,0.05,-5.5+float(i/4)*2.1)
			foe.position=origin
			foe.velocity=Vector3.ZERO
			foe.patrol=[origin,origin+Vector3(0,0,3.2 if origin.z<1.5 else -3.2)]
		moving=true
	var warm_start:=Time.get_ticks_usec()
	while Time.get_ticks_usec()-warm_start<int(warmup*1000000):
		await RenderingServer.frame_post_draw
	GameManager.begin_combat_profile()
	var frame: Array=[]
	var engine_frame: Array=[]
	var process: Array=[]
	var physics: Array=[]
	var cpu: Array=[]
	var gpu: Array=[]
	var draws: Array=[]
	var ram: Array=[]
	var vram: Array=[]
	var enemies: Array=[]
	var actors: Array=[]
	var active_objects: Array=[]
	var collisions: Array=[]
	var started:=Time.get_ticks_usec()
	var prev:=started
	var phys_start:=Engine.get_physics_frames()
	while Time.get_ticks_usec()-started<int(sample*1000000):
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		frame.append((now-prev)/1000.0)
		engine_frame.append(get_process_delta_time()*1000.0)
		prev=now
		process.append(Performance.get_monitor(Performance.TIME_PROCESS)*1000.0)
		physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0)
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		ram.append(OS.get_static_memory_usage()/1048576.0)
		vram.append(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0)
		active_objects.append(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS))
		collisions.append(Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS))
		var e:=0
		for foe in lab.foes:
			if is_instance_valid(foe) and not foe.is_queued_for_deletion() and foe.is_physics_processing(): e+=1
		var a:=0
		for member: PlayerController in lab.squad.members:
			if member.is_combat_available(): a+=1
		enemies.append(e)
		actors.append(a)
	_release()
	var elapsed:=(Time.get_ticks_usec()-started)/1000000.0
	var result:={"squad":squad_size,"enemies":count,"repeat":attempt+1,"seed":12345,"samples":frame.size(),"elapsed_s":elapsed,"fps":frame.size()/elapsed,"frame_ms":stats(frame),"engine_frame_ms":stats(engine_frame),"process_ms":stats(process),"physics_ms":stats(physics),"render_cpu_ms":stats(cpu),"render_gpu_ms":stats(gpu),"draw_calls":stats(draws),"ram_mib":stats(ram),"vram_mib":stats(vram),"active_enemies_min":enemies.min(),"active_enemies_max":enemies.max(),"active_actors_min":actors.min(),"active_actors_max":actors.max(),"active_physics_objects":stats(active_objects),"physics_collision_pairs":stats(collisions),"physics_ticks":Engine.get_physics_frames()-phys_start,"game_over":GameManager.is_game_over,"end_hp":lab.squad.members.map(func(x):return x.current_hp),"end_pos":str(lab.squad.members[0].global_position),"warmup_s":warmup,"startup_to_warm_ms":(warm_start-reset_started)/1000.0}
	result["combat_queries"]=GameManager.combat_profile_snapshot()
	if contact: result["ending"]=lab.snapshot()
	print("FIGHT_PERF ",JSON.stringify(result))
	if not contact and (result.game_over or result.active_enemies_min!=count or result.active_actors_min!=squad_size):
		print("FAIL: sustained scenario changed actor count; report as incomplete load")
		failures+=1
