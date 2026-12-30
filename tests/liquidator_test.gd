extends Node
var failed := 0
func check(value: bool,msg: String) -> void:
	if not value:
		print("FAIL: ",msg)
		failed+=1

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	call_deferred("_run")

func _run() -> void:
	var menu = load("res://scenes/role_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene=menu
	await get_tree().process_frame
	menu.start(true)
	for i in 10: await get_tree().process_frame
	var post = GameManager.service_post
	check(post.crew().size()==2 and post.beds==6,"crew")
	for tab in ["radio","lift","clean","store","block"]: post.board.open(tab)
	post.board.close()
	for i in 15: await get_tree().physics_frame
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://.godot/post_preview.png")
	post.use("bench")
	check(is_instance_valid(Armory.ui) and Armory.powered(),"bench")
	if is_instance_valid(Armory.ui): Armory.ui.close()
	post.use("hatch")
	await get_tree().process_frame
	check(post.door.get_child(0).disabled,"door")
	post.use("hatch")
	post.alarm_in=12
	var r=post.crew()[0]
	post.send_cleaners([r])
	check(not r.can_join_expedition(),"busy")
	var busy: Array[ResidentData]=[r.data]
	check(not ExpeditionManager.start_destination(post.target,busy,true,false),"busy roster")
	for i in 3: post.cycle()
	check(post.sludge==0 and r.can_join_expedition(),"cleanup")
	post.board._draft()
	post.board._expand()
	check(post.beds==8 and post.crew().size()==3,"expand")
	var c=ExpeditionManager.get_floor_communities(post.target)[0]
	post.guests.append(ResidentData.new())
	post.settle(c,post.guests[0])
	check(post.guests.is_empty(),"settle")
	post.dispatch.assign([r,post.crew()[1]])
	post.board.open("lift")
	post.board._launch()
	get_tree().get_first_node_in_group("expedition_overlay")._launch(post.target)
	check(ExpeditionManager.is_expedition_active,"raid")
	for i in 20: await get_tree().physics_frame
	check(not post.surveyed,"entry")
	var sector=ExpeditionManager.active_sector
	var leader=ExpeditionManager.squad_manager.get_active_leader()
	var origin=leader.global_position
	check(ExpeditionManager.squad_manager.members.size()==3,"squad")
	for room in sector.room_bounds:
		if room!=sector._entry_room:
			var center=sector.room_bounds[room].get_center()
			leader.global_position=Vector3(center.x,origin.y,center.y)
			post.check_patrol()
			leader.global_position=origin
			break
	ExpeditionManager.evacuate()
	for i in 12: await get_tree().process_frame
	check(post.inspected,"inspect")
	post.report()
	post.alarm_in=1
	post.cycle()
	GameManager._advance_phase()
	GameManager._advance_phase()
	check(not GameManager.is_game_over,"alarm")
	GameManager.restart_game()
	for i in 6: await get_tree().process_frame
	get_tree().current_scene.start(false)
	for i in 6: await get_tree().process_frame
	check(not GameManager.liquidator and get_tree().current_scene.has_node("WardenOverlay"),"warden")
	print("RESULT ",failed)
	get_tree().quit(failed)
