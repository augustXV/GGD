extends Node
const LAB := preload("res://scenes/dev_fight.tscn")
var lab: Node
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures+=1

func frames(n: int) -> void:
	for i in range(n): await get_tree().physics_frame
	await get_tree().process_frame

func sequence(value: int, disturbance: bool) -> Array:
	await lab.rebuild({"seed":12345,"squad":1,"enemies":1,"ammo":10})
	lab.panel.hide()
	var actor: PlayerController=lab.squad.members[0]
	var enemy: PossessedEnemy=lab.foes[0]
	actor.set_physics_process(false)
	enemy.set_physics_process(false)
	actor.get_node("SquadMateAI").set_physics_process(false)
	actor.position=Vector3(-3,0.05,0)
	enemy.position=Vector3(0,0.05,0)
	actor.visual_pivot.rotation.y=-PI/2
	await frames(2)
	seed(value)
	GameManager.set_combat_seed(value)
	var trace: Array=[]
	var gun := Armory.weapon(actor)
	for i in range(100):
		# Fixed isolated condition for each intent; actual Armory and resolve execute.
		if disturbance:
			for j in range(7): randf()
		actor._attack_cooldown=0
		gun.wait=0.0
		gun.hot=false
		gun.jam=false
		gun.heat=0.0
		gun.used=0
		gun.stats.min_hp=20 if i<99 else 100
		EconomyManager.add_resource("ammo",10-EconomyManager.get_amount("ammo"))
		enemy.current_hp=70 if i<99 else 1
		var outcome := actor.request_attack(PlayerController.AttackSource.PLAYER)
		trace.append([outcome,actor.last_armory_result,enemy.current_hp,EconomyManager.get_amount("ammo"),actor.attack_action_id,GameManager.kill_count])
		# The actual effects have already been created; release only test fixture effects to bound test overhead.
		for child in lab.arena.get_children():
			if str(child.name).begins_with("ShotEffects"): child.queue_free()
		await get_tree().process_frame
	return trace

func percentile(values: Array,q: float) -> float:
	var sorted:=values.duplicate()
	sorted.sort()
	return float(sorted[int((sorted.size()-1)*q)]) if not sorted.is_empty() else 0.0

func latency() -> void:
	await lab.rebuild({"seed":12345,"squad":1,"enemies":1,"ammo":10})
	lab.panel.hide()
	var actor: PlayerController=lab.squad.members[0]
	var enemy: PossessedEnemy=lab.foes[0]
	actor.set_physics_process(false)
	enemy.set_physics_process(false)
	actor.get_node("SquadMateAI").set_physics_process(false)
	actor.position=Vector3(-3,0.05,0)
	enemy.position=Vector3(0,0.05,0)
	actor.visual_pivot.rotation.y=-PI/2
	await frames(3)
	var gun:=Armory.weapon(actor)
	var received: Array=[]
	actor.attack_feedback.connect(func(result: int, reason: int, contact: bool): received.append([Time.get_ticks_usec(),result,reason,contact]))
	var accepted_ms: Array=[]
	var refusal_ms: Array=[]
	var resolve_ms: Array=[]
	var visible_ms: Array=[]
	var refused_visible: Array=[]
	GameManager.begin_combat_profile()
	for i in range(40):
		var blocked:=i%4==3
		actor._attack_cooldown=0
		enemy.current_hp=70
		gun.wait=0.5 if blocked else 0.0
		gun.hot=false
		gun.jam=false
		gun.heat=0.0
		gun.used=0
		gun.stats.min_hp=100
		EconomyManager.add_resource("ammo",10-EconomyManager.get_amount("ammo"))
		for child in lab.arena.get_children():
			if str(child.name).begins_with("ShotEffects"): child.queue_free()
		await get_tree().process_frame
		received.clear()
		var event:=InputEventAction.new()
		event.action="attack"
		event.pressed=true
		var sent:=Time.get_ticks_usec()
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		if received.is_empty(): await get_tree().process_frame
		if received.size()!=1:
			check(false,"Exactly one action feedback at input sample "+str(i))
			continue
		var elapsed: float=(received[0][0]-sent)/1000.0
		if blocked:
			refusal_ms.append(elapsed)
			if received[0][1]!=PlayerController.AttackResult.UNAVAILABLE or EconomyManager.get_amount("ammo")!=10:
				check(false,"Blocked input did not spend resource or execute")
		else:
			accepted_ms.append(elapsed)
			resolve_ms.append(GameManager.combat_last_resolve_usec/1000.0)
			if received[0][1]!=PlayerController.AttackResult.RANGED or not received[0][3] or EconomyManager.get_amount("ammo")!=9:
				check(false,"Accepted input actual hit and one cost")
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			var first_frame: float=(Time.get_ticks_usec()-sent)/1000.0
			if blocked: refused_visible.append(first_frame)
			else: visible_ms.append(first_frame)
		event=InputEventAction.new()
		event.action="attack"
		event.pressed=false
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	GameManager.combat_profile_snapshot()
	print("INPUT_LATENCY ",JSON.stringify({"accepted_n":accepted_ms.size(),"blocked_n":refusal_ms.size(),"accepted_p95_ms":percentile(accepted_ms,.95),"blocked_p95_ms":percentile(refusal_ms,.95),"resolve_p95_ms":percentile(resolve_ms,.95),"visible_n":visible_ms.size(),"visible_p95_ms":percentile(visible_ms,.95),"refusal_visible_p95_ms":percentile(refused_visible,.95)}))
	check(accepted_ms.size()==30 and refusal_ms.size()==10 and percentile(accepted_ms,.95)<=2000.0/Engine.physics_ticks_per_second and percentile(refusal_ms,.95)<=2000.0/Engine.physics_ticks_per_second,"Accepted/refused input p95 within two physics ticks")
	if DisplayServer.get_name()!="headless":
		check(visible_ms.size()==30 and refused_visible.size()==10 and percentile(visible_ms,.95)<=50 and percentile(refused_visible,.95)<=50,"First post-draw with real result within 50 ms")

func _run() -> void:
	lab=LAB.instantiate()
	add_child(lab)
	while not lab.ready_for_test: await get_tree().process_frame
	var a := await sequence(777,false)
	var b := await sequence(777,true)
	var c := await sequence(778,true)
	check(a==b,"100 real intents: same seed is immune to unrelated global RNG draws")
	check(a!=c and a[-1][-1]==1 and b[-1][-1]==1 and c[-1][-1]==1,"Different combat seed changes allowed outcomes; final actual kill preserved")
	print("RNG accepted: ",a.filter(func(row): return row[0]==PlayerController.AttackResult.RANGED).size()," signature=",var_to_str(a).sha256_text()," disturbed=",var_to_str(b).sha256_text()," alternate=",var_to_str(c).sha256_text())
	await latency()
	ExpeditionManager.squad_manager=null
	ExpeditionManager.is_expedition_active=false
	lab.queue_free()
	await get_tree().process_frame
	GameManager.reset_run()
	GameManager.current_floor_id="54321"
	var main: Node=load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene=main
	await frames(25)
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var parent := player.get_parent()
	var gun_id: int=Armory.weapon(player).id
	var destination: Dictionary=ExpeditionManager.get_floor_destinations()[0]
	var number: String=destination.floor_number
	var reference := ""
	var start_mem := OS.get_static_memory_usage()
	var viewport_id:=get_viewport().get_viewport_rid()
	if DisplayServer.get_name()!="headless": RenderingServer.viewport_set_measure_render_time(viewport_id,true)
	for i in range(10):
		EconomyManager.add_resource("fuel",20)
		var entered:=Time.get_ticks_usec()
		if not ExpeditionManager.start_destination(number,[],true,false):
			check(false,"Real F5 entry "+str(i+1))
			break
		var first_draw_ms: float=-1.0
		if DisplayServer.get_name()!="headless":
			await RenderingServer.frame_post_draw
			first_draw_ms=(Time.get_ticks_usec()-entered)/1000.0
		var sector:=ExpeditionManager.active_sector
		var team:=ExpeditionManager.squad_manager
		while sector.nav_region.is_baking(): await get_tree().process_frame
		await frames(5)
		var ready_ms: float=(Time.get_ticks_usec()-entered)/1000.0
		if DisplayServer.get_name()!="headless" and i in [0,9]:
			await get_tree().create_timer(1.0).timeout
			var frames_ms: Array=[]
			var cpu: Array=[]
			var gpu: Array=[]
			var phys: Array=[]
			var start:=Time.get_ticks_usec()
			var prev:=start
			while Time.get_ticks_usec()-start<3000000:
				await RenderingServer.frame_post_draw
				var now:=Time.get_ticks_usec()
				frames_ms.append((now-prev)/1000.0)
				prev=now
				cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport_id))
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport_id))
				phys.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0)
			print("F5_PROFILE ",JSON.stringify({"visit":i+1,"active_enemies":sector._count_own_enemies(),"frame_p95_ms":percentile(frames_ms,.95),"frame_p99_ms":percentile(frames_ms,.99),"cpu_p95_ms":percentile(cpu,.95),"gpu_p95_ms":percentile(gpu,.95),"physics_p95_ms":percentile(phys,.95),"ram_mib":OS.get_static_memory_usage()/1048576.0,"vram_mib":Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0,"samples":frames_ms.size()}))
		var signature: Array=[]
		for room in sector.generator._placed_rooms:
			signature.append([room.room_id,room.position,room.rotation_steps])
		var digest:=var_to_str(signature).sha256_text()
		if i==0: reference=digest
		GameManager.combat_rng.randi()
		check(digest==reference and ExpeditionManager.get_floor_state(number).visits==i+1,"Stable layout and numbered memory visit "+str(i+1))
		check(Armory.weapon(player).id==gun_id and team.members.size()==1,"Same owner and solo squad "+str(i+1))
		player._attack_cooldown=0.6
		player.set_meta("monster_stunned",true)
		player.global_position=sector.get_exit_position()
		var before:=BaseEventManager.return_count
		ExpeditionManager.evacuate()
		await frames(4)
		check(is_instance_valid(player) and player.get_parent()==parent and not is_instance_valid(sector) and not is_instance_valid(team) and player._attack_cooldown==0.0 and not player.has_meta("monster_stunned") and player.get_node_or_null("SquadMateAI")==null and BaseEventManager.return_count==before+1 and ExpeditionManager.backpack_entries().is_empty(),"Return clears transient state exactly once "+str(i+1))
		print("F5_RETURN ",JSON.stringify({"visit":i+1,"first_draw_ms":first_draw_ms,"ready_ms":ready_ms,"ram_mib":OS.get_static_memory_usage()/1048576.0,"cleanup":ExpeditionManager.material_cache_cleanup_stats}))
	print("TEN_RAIDS memory_start_mib=",start_mem/1048576.0," end_mib=",OS.get_static_memory_usage()/1048576.0," signature=",reference)
	print("FIGHT ACCEPTANCE RESULT: ",failures)
	get_tree().quit(1 if failures else 0)
