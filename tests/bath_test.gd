extends Node
const BATH := preload("res://scripts/expedition/beton_bath.gd")
var failures := 0
var hall: BATH
var leader: PlayerController
var number := ""

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func check(ok: bool, title: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + title)
	if not ok:
		failures += 1

func use(code: String) -> void:
	var obj: Node3D = hall.posts[code]
	var direction := Vector3.BACK
	if code in ["exit"]:
		direction = Vector3.FORWARD
	if code == "enter":
		direction = Vector3.RIGHT
	leader.global_position = obj.global_position + direction * (2.05 if code == "boss" else 1.27) + Vector3.UP * 0.04
	leader.visual_pivot.look_at(leader.visual_pivot.global_position-direction)
	await frames(4)
	leader._refresh_interaction()
	check(leader._current_target == obj,"Focus " + code)
	if leader._current_target == obj:
		var event := InputEventAction.new()
		event.action = "interact"
		event.pressed = true
		leader._unhandled_input(event)


func launch() -> void:
	check(ExpeditionManager.start_destination(number,[],true,false),"Enter Betonvorot")
	await frames(15)
	hall = ExpeditionManager.active_sector.nav_region.get_node("BetonBath")
	if is_instance_valid(hall.vasek) and is_instance_valid(hall.tolik):
		check(hall.vasek.caption.text.begins_with(hall.vasek.display) and hall.tolik.caption.text.begins_with(hall.tolik.display),"Named boss labels")
	leader = ExpeditionManager.squad_manager.get_active_leader()
	leader.set_physics_process(false)
	var nav := hall.sector.nav_region
	for i in 450:
		if not nav.is_baking() and NavigationServer3D.map_get_closest_point(nav.get_navigation_map(),hall.global_position).distance_to(hall.global_position)<8:
			break
		await frames(1)

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	EconomyManager.add_resource("fuel",40)
	for dest in ExpeditionManager.get_floor_destinations():
		if dest.biome_id=="BETONVOROT_BIOME":
			number = dest.floor_number
	await launch()
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://.godot/bath_arrival.png")
	var demid: ResidentController
	for node in hall.sector.get_children():
		if node is ResidentController and node.data.default_dialogue_id=="demid_intro":
			demid = node
	check(is_instance_valid(demid) and demid.get_meta("recruitable",false),"Demid is free in the biome")
	var nav := hall.get_world_3d().navigation_map
	for code in ["enter","fight","pay","loot","cache","cage","exit"]:
		var start: Vector3 = leader.global_position if code=="enter" else hall.to_global(Vector3(0,0,35))
		var goal: Vector3 = hall.posts[code].global_position
		var path := NavigationServer3D.map_get_path(nav,start,goal,true)
		check(path.size()>1 and path[-1].distance_to(goal)<3,"Walk to "+code)
		if code=="enter":
			var origin := Vector3(start.x,goal.y+0.7,start.z)
			var ray := PhysicsRayQueryParameters3D.create(origin,goal+Vector3.UP*0.7,1,[leader.get_rid()])
			var hit := leader.get_world_3d().direct_space_state.intersect_ray(ray)
			check(hit.is_empty() or hit.collider==hall.posts.enter,"Direct clear route from arrival to bath console")
	await use("enter")
	check(hall.inside and not hall.hostile,"Neutral greeting")
	if DisplayServer.get_name()!="headless":
		leader._refresh_interaction()
		var camera := Camera3D.new()
		hall.add_child(camera)
		camera.position = Vector3(10,15,29)
		camera.look_at(hall.to_global(Vector3(0,0,4)))
		camera.fov = 48
		camera.make_current()
		await frames(5)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/beton_bath.png"))
		camera.position = Vector3(-0.2,2.3,11.8)
		camera.look_at(hall.to_global(Vector3(-4,1,7.3)))
		await frames(3)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/markovye.png"))
		camera.queue_free()
	await use("pay")
	check(hall.memory.get("bath_paid",false) and not hall.hostile,"Paid passage")
	await use("cache")
	await use("cage")
	check(hall.hostile and hall.distrust==Vector2i.ZERO,"Cage starts combat without distrust")
	hall.provoke()
	check(hall.distrust==Vector2i.ZERO,"Absent Demid cannot provoke")
	hall.set_physics_process(false)
	for f in hall.fighters:
		if f.role=="grunt":
			f.take_damage(200)
	check(hall.distrust==Vector2i.ZERO,"No distrust from losing guards")
	hall.tolik.position = Vector3(0,0,12)
	hall.vasek.position = Vector3(0,0,16)
	leader.global_position = hall.to_global(Vector3(0,0,20))
	await frames(2)
	hall.tolik.aimed = leader.global_position
	hall.tolik.shoot()
	check(hall.distrust==Vector2i(25,5),"Real shot hits partner")
	for i in 3:
		hall.tolik.aimed = leader.global_position
		hall.tolik.shoot()
	check(hall.feud and hall.choose(hall.tolik)==hall.vasek,"Friendly fire alone starts feud")
	hall.vasek.take_damage(2000)
	check(hall.mercy,"Survivor asks for mercy")
	await use("pay")
	check(hall.memory.get("bath_end")=="surrender","Accept surrender")
	check(hall.memory.get("plans",{}).has_all(["bp_impact","bp_rest"]),"Boss blueprint dropped")
	await use("loot")
	await use("loot")
	check(BaseEventManager.carried_items.get("betonvorot_plumb")==1,"One stolen plumb")
	check(ExpeditionManager.backpack_entries().any(func(e): return "betonvorot" in e.get("item_tags",[])),"Plumb tagged betonvorot")
	await use("exit")
	leader.global_position = demid.global_position+Vector3.RIGHT
	demid.interactable.interact(leader)
	check(demid.get_meta("recruit_accepted",false),"Recruit Demid outside bath")
	await use("enter")
	check(hall.demid_present(),"Escorted Demid also enters the bath")
	await use("exit")
	check(not hall.inside,"Escorted recruit returns to lift side")
	demid.global_position = hall.sector.get_exit_position()
	leader.global_position = demid.global_position+Vector3.RIGHT
	leader.set_physics_process(true)
	ExpeditionManager.evacuate()
	await frames(10)
	check(is_instance_valid(demid) and demid.data.roster_category=="base","Demid moves to base")
	await launch()
	check(hall.fighters.is_empty() and hall.memory.get("bath_loot",false),"Clear state persists")
	leader.set_physics_process(true)
	ExpeditionManager.evacuate()
	await frames(10)
	var mem := ExpeditionManager.get_floor_state(number)
	mem.erase("bath_end")
	mem.erase("bath_loot")
	mem.erase("bath_paid")
	var roster: Array[ResidentData] = [demid.data]
	check(ExpeditionManager.start_destination(number,roster,false,false),"Send Demid on a return trip")
	await frames(16)
	hall = ExpeditionManager.active_sector.nav_region.get_node("BetonBath")
	leader = ExpeditionManager.squad_manager.get_active_leader()
	leader.set_physics_process(false)
	await use("enter")
	check(hall.demid_present(),"Demid recognized in squad")
	hall.start_fight()
	var ai := leader.get_node("SquadMateAI") as SquadMateAI
	ai.is_downed = true
	ai.downed_timer = 65
	leader.global_position = hall.to_global(Vector3(-5,0,9))
	hall.vasek.executing = leader
	hall.vasek.swing()
	check(ai.downed_timer==35,"Hammer removes 30 seconds from fallen fighter")
	ai.is_downed = false
	leader.global_position = hall.to_global(Vector3(0,0,35))
	for f in hall.fighters:
		if f.role=="grunt":
			f.take_damage(200)
	for i in 4:
		hall.next_taunt = 0
		hall.provoke()
	check(hall.feud and hall.provocations==4,"Demid alone can provoke feud")
	for i in 1800:
		await frames(1)
		if hall.mercy:
			break
	check(hall.mercy,"Bosses fight each other to a real defeat")
	if hall.mercy:
		hall.panic.take_damage(2000)
	check(hall.memory.get("bath_end")=="feud","Feud resolved")
	# Use a fresh encounter to exercise the ordinary fight with no feud.
	hall.memory.erase("bath_end")
	hall.feud = false
	hall.mercy = false
	hall.panic = null
	hall.hostile = false
	hall.distrust = Vector2i.ZERO
	hall.vasek = hall.spawn("vasek",Vector3(-5,0,8))
	hall.tolik = hall.spawn("tolik",Vector3(-3,0,6.7))
	hall.vasek.take_damage(2000)
	check(hall.panic==hall.tolik and not hall.mercy and hall.distrust==Vector2i.ZERO,"Ordinary kill causes panic, not feud")
	hall.tolik.take_damage(500)
	check(hall.memory.get("bath_end")=="combat","Direct victory")
	print("BATH RESULT: %d failures" % failures)
	get_tree().quit(failures)
