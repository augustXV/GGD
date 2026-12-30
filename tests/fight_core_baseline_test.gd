extends Node
const LAB := preload("res://scenes/dev_fight.tscn")
var lab: Node
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1

func frames(n: int) -> void:
	for i: int in range(n):
		await get_tree().physics_frame

func _attack(actor: PlayerController, at: Vector3) -> void:
	var direction := at - actor.global_position
	actor.visual_pivot.rotation.y = atan2(-direction.x,-direction.z)
	var event := InputEventAction.new()
	event.action = "attack"
	event.pressed = true
	actor._unhandled_input(event)

func _run() -> void:
	lab = LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test:
		await get_tree().process_frame
	check(lab.squad.members.size()==3 and lab.foes.size()==1,"F6 default: real 3-person squad, possessed")
	check(lab.region.navigation_mesh.get_polygon_count()>0,"Navmesh present")
	check(lab.hud is HudController,"Real HUD present")
	check(lab.panel.visible and get_tree().paused,"Initial selection pauses arena")
	if DisplayServer.get_name()!="headless" and "--fight-capture" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://.godot/fight-stage1-panel.png")
	var result: Array = []
	for attempt: int in range(3):
		await lab.rebuild({"seed":12345,"squad":1,"enemies":1,"scenario":0,"kind":0,"ammo":10})
		var actor: PlayerController = lab.squad.members[0]
		var enemy: PossessedEnemy = lab.foes[0]
		enemy.set_physics_process(false)
		actor.set_physics_process(false)
		actor.position = Vector3(-3,0.05,0)
		enemy.position = Vector3(0,0.05,0)
		await frames(2)
		var hp := enemy.current_hp
		var ammo := EconomyManager.get_amount("ammo")
		lab._input_started = Time.get_ticks_usec()
		_attack(actor,enemy.global_position)
		var gun := Armory.weapon(actor)
		result.append([enemy.current_hp, EconomyManager.get_amount("ammo"), int(gun.shots),GameManager.kill_count])
		check(enemy.current_hp<hp and EconomyManager.get_amount("ammo")==ammo-1 and gun.shots==1,"Real single input: hit, ammo, one shot (%d)" % (attempt+1))
		check(lab._last_input_ms>=0,"Input handler to noise measured")
		check(lab.arena.get_children().any(func(n: Node): return str(n.name).begins_with("ShotEffects")),"Actual stock VFX created")
		print("BASELINE hit=",hp-enemy.current_hp," ammo=",EconomyManager.get_amount("ammo")," input_to_noise_ms=",lab._last_input_ms)
	check(result[0]==result[1] and result[1]==result[2],"Three identical controlled outcomes after reset")
	await lab.rebuild({"squad":1,"enemies":1,"ammo":10})
	var input_actor: PlayerController = lab.squad.members[0]
	var input_enemy: PossessedEnemy = lab.foes[0]
	input_actor.set_physics_process(false)
	input_enemy.set_physics_process(false)
	input_actor.position = Vector3(-3,0.05,0)
	input_enemy.position = Vector3(0,0.05,0)
	input_actor.visual_pivot.rotation.y = -PI/2
	await frames(2)
	var input_event := InputEventAction.new()
	input_event.action = "attack"
	input_event.pressed = true
	var sent := Time.get_ticks_usec()
	Input.parse_input_event(input_event)
	Input.flush_buffered_events()
	await get_tree().process_frame
	check(Armory.weapon(input_actor).shots==1 and EconomyManager.get_amount("ammo")==9,"Input.parse_input_event reaches real controller exactly once")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		print("BASELINE dispatch_to_frame_ms=",(Time.get_ticks_usec()-sent)/1000.0," input_to_noise_ms=",lab._last_input_ms)
	var release_event := InputEventAction.new()
	release_event.action = "attack"
	release_event.pressed = false
	Input.parse_input_event(release_event)
	Input.flush_buffered_events()
	await lab.rebuild({"squad":1,"enemies":1,"scenario":1,"ammo":10})
	var actor: PlayerController = lab.squad.members[0]
	var enemy: PossessedEnemy = lab.foes[0]
	actor.set_physics_process(false)
	enemy.set_physics_process(false)
	actor.position = Vector3(-2,0.05,-3)
	enemy.position = Vector3(2,0.05,-3)
	await frames(2)
	var hp := enemy.current_hp
	_attack(actor,enemy.position)
	check(enemy.current_hp==hp and EconomyManager.get_amount("ammo")==9,"Wall blocks actual ranged attack")
	print("BASELINE door=",lab.door," active=",is_instance_valid(lab.door)," state=",lab.door.is_open if is_instance_valid(lab.door) else false," hp=",lab.door.current_hp if is_instance_valid(lab.door) else -1)
	check(is_instance_valid(lab.door),"Real door fixture")
	lab.door.close()
	check(not lab.door.is_open,"Real door closes")
	lab.door.open()
	check(lab.door.is_open,"Real door opens")
	# Record rather than fix a known baseline risk: melee rule does not query LOS.
	await lab.rebuild({"squad":1,"enemies":1,"scenario":1,"ammo":0})
	actor = lab.squad.members[0]
	enemy = lab.foes[0]
	actor.set_physics_process(false)
	enemy.set_physics_process(false)
	actor.position = Vector3(-0.65,0.05,-3)
	enemy.position = Vector3(0.65,0.05,-3)
	await frames(2)
	hp = enemy.current_hp
	_attack(actor,enemy.position)
	check(enemy.current_hp==hp and actor.last_attack_result==PlayerController.AttackResult.MELEE,"Melee fallback still executes but wall blocks damage")
	# Reset directly after the melee event; the lab must drain old stock timers.
	var old_arena: Node3D = lab.arena
	await lab.rebuild({"squad":1,"enemies":1,"kind":1,"ammo":10,"meds":3})
	check(not is_instance_valid(old_arena),"Immediate reset retires prior arena after stock callbacks")
	actor = lab.squad.members[0]
	var slime: SlimeneekEnemy = lab.foes[0]
	actor.set_physics_process(false)
	slime.set_physics_process(false)
	actor.position = Vector3(-3,0.05,0)
	slime.position = Vector3(-0.5,0.05,0)
	await frames(2)
	_attack(actor,slime.position)
	check(is_instance_valid(slime) and not slime.is_queued_for_deletion(),"Slime remains after ordinary attack")
	actor._use_chemical_on_slime()
	check(slime.is_queued_for_deletion() and EconomyManager.get_amount("meds")==2,"Existing chemistry reaction and resource")
	await lab.rebuild({"squad":3,"enemies":0,"ammo":10,"meds":3})
	var mgr: SquadManager = lab.squad
	mgr.select_leader(1)
	await frames(2)
	check(mgr.get_active_leader()==mgr.members[1] and lab.hud.player==mgr.members[1],"Real leader switch and HUD binding")
	mgr.issue_command(SquadMateAI.Command.HOLD)
	check((mgr.members[0].get_node("SquadMateAI") as SquadMateAI).current_command==SquadMateAI.Command.HOLD,"Real squad command")
	var casualty: PlayerController = mgr.members[2]
	casualty.take_damage(999)
	var ai := casualty.get_node("SquadMateAI") as SquadMateAI
	check(ai.is_downed and casualty.current_hp==0,"Real DOWNED transition")
	check(ai.try_stabilize(mgr.get_active_leader()) and ai.is_stabilized,"Real stabilization")
	await lab.rebuild({"squad":1,"enemies":0,"scenario":3,"hp":70,"contamination":20})
	actor = lab.squad.members[0]
	check(actor.current_hp==70 and actor.contamination==20,"Reset HP and contamination preset")
	check(not is_instance_valid(mgr) and Armory.guns.size()==1 and GameManager.kill_count==0,"Reset releases previous run state")
	actor.position = Vector3(-2,0.05,0)
	await get_tree().create_timer(0.7).timeout
	check(actor.contamination>20,"Real anomaly zone increments contamination")
	if DisplayServer.get_name()!="headless":
		await _benchmark()
	ExpeditionManager.squad_manager = null
	ExpeditionManager.is_expedition_active = false
	lab.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	print("Fight baseline: %d failures" % failures)
	get_tree().quit(1 if failures else 0)

func percentile(values: Array[float], q: float) -> float:
	values.sort()
	return values[int((values.size()-1)*q)] if not values.is_empty() else 0.0

func _benchmark() -> void:
	var viewport_id := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport_id,true)
	for attempt: int in range(3):
		await lab.rebuild({"seed":12345,"squad":3,"enemies":5,"kind":0,"scenario":2,"ammo":24})
		await get_tree().create_timer(1.0).timeout
		if attempt==0 and "--fight-capture" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("res://.godot/fight-stage1-arena.png")
		var times: Array[float] = []
		var cpu: Array[float] = []
		var gpu: Array[float] = []
		var physics: Array[float] = []
		var started := Time.get_ticks_usec()
		while Time.get_ticks_usec()-started<3000000:
			await RenderingServer.frame_post_draw
			times.append(get_process_delta_time()*1000.0)
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport_id))
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport_id))
			physics.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0)
		print("BASELINE_GPU %s run %d samples %d frame_p50 %.3f frame_p95 %.3f render_cpu_p95 %.3f render_gpu_p95 %.3f physics_p95 %.3f ram_mib %.1f vram_mib %.1f fps %.1f ending %s" % [get_viewport().size,attempt+1,times.size(),percentile(times,0.5),percentile(times,0.95),percentile(cpu,0.95),percentile(gpu,0.95),percentile(physics,0.95),OS.get_static_memory_usage()/1048576.0,Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0,float(times.size())/(float(Time.get_ticks_usec()-started)/1000000.0),lab.snapshot()])
