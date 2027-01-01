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
	const Route=preload("res://scripts/expedition/service_route.gd")
	check(Route.plan("survey",{}).count==0,"survey")
	check(Route.plan("cargo",{}).event=="cargo","cargo noise")
	check(Route.plan("escort",{"blackout":true}).count==6,"blackout patrol")
	check(Route.plan("route",{"route_open":false}).event=="alarm","sensor")
	var ammo:=EconomyManager.get_amount("ammo")
	var fuel:=EconomyManager.get_amount("fuel")
	check(post.supply_open(),"initial supply")
	post.credit=1
	post.deadline=0
	post.requisition("ammo")
	check(post.credit==1 and EconomyManager.get_amount("ammo")==ammo,"blocked shipment")
	post.deadline=2
	post.requisition("ammo")
	check(post.credit==0 and EconomyManager.get_amount("ammo")==ammo+8,"shipment")
	post.requisition("fuel")
	check(EconomyManager.get_amount("fuel")==fuel,"no double spend")
	EconomyManager.try_spend({"ammo":8})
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
	var commander: PlayerController = post.player
	var previous := commander.global_position
	for side in [-1.0, 1.0]:
		for x in [-0.8, 0.0, 0.8]:
			commander.global_position = post.door.to_global(Vector3(x,-0.9,side))
			commander._refresh_interaction()
			check(commander._current_target == post.get_node("hatch"),"hatch access %s %s" % [side,x])
	if commander._current_target == post.get_node("hatch"):
		commander._current_target.interact(commander)
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(post.door.get_child(0).disabled,"door")
	commander.global_position = post.door.to_global(Vector3(0,-0.9,-1))
	commander._refresh_interaction()
	check(commander._current_target == post.get_node("hatch"),"close from inside")
	if commander._current_target == post.get_node("hatch"):
		commander._current_target.interact(commander)
	commander.global_position = previous
	await get_tree().physics_frame
	await get_tree().physics_frame
	check(not post.door.get_child(0).disabled,"door closes")
	post.alarm_in=12
	var r=post.crew()[0]
	post.send_cleaners([r])
	check(not r.can_join_expedition(),"busy")
	var busy: Array[ResidentData]=[r.data]
	check(not ExpeditionManager.start_destination(post.target,busy,true,false),"busy roster")
	for i in 3: post.cycle()
	check(EconomyManager.get_amount("ammo")==ammo and EconomyManager.get_amount("fuel")==fuel,"waiting does not stockpile supplies")
	check(post.sludge==0 and r.can_join_expedition(),"cleanup")
	post.board._draft()
	post.board._expand()
	check(post.beds==8 and post.crew().size()==3,"expand")
	var c=ExpeditionManager.get_floor_communities(post.target)[0]
	post.guests.append(ResidentData.new())
	post.settle(c,post.guests[0])
	check(post.guests.is_empty(),"settle")
	post.orders.refresh(post)
	for task in post.orders.offers:
		if task.kind=="survey":
			post.orders.choose(post,task)
			break
	post.dispatch.assign([r,post.crew()[1]])
	post.board.open("radio")
	for i in 4: await get_tree().process_frame
	var board=post.board
	check(board.primary!=null and board.primary.is_visible_in_tree(),"Order action")
	board.primary.pressed.emit()
	for i in 4: await get_tree().process_frame
	check(board.page=="lift" and board.primary.text.contains(post.target),"Direct departure")
	check(board.details_scroll.get_global_rect().encloses(board.primary.get_global_rect()),"Departure fits without scrolling")
	board._launch()
	var elevator=get_tree().get_first_node_in_group("expedition_overlay")
	check(elevator.panel.visible and not board.main.visible,"Alternative destination")
	elevator.close_btn.pressed.emit()
	for i in 4: await get_tree().process_frame
	check(board.main.visible and board.page=="lift" and post.dispatch.size()==2,"Back keeps the squad")
	board.primary.pressed.emit()
	check(ExpeditionManager.is_expedition_active,"raid")
	for i in 20: await get_tree().physics_frame
	check(not post.surveyed,"entry")
	var sector=ExpeditionManager.active_sector
	var leader=ExpeditionManager.squad_manager.get_active_leader()
	var lost=preload("res://scripts/expedition/service_field.gd").new()
	lost.install({"kind":"escort","block":""},sector)
	lost.escort.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	lost.update(leader)
	check("потерян" in lost.hint and not lost.controls[0].visible and lost.resolve(post).grade==0,"lost technician")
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
