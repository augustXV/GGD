extends Node

var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failures += 1

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func press(code: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.physical_keycode = code
	get_tree().get_first_node_in_group("home_furnishing")._unhandled_key_input(event)

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	var manager := ExpeditionManager
	EconomyManager.add_resource("fuel",30)
	check(manager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Launch")
	await frames(12)
	var leader := manager.squad_manager.get_active_leader()
	leader.set_physics_process(false)
	var flight := get_tree().get_first_node_in_group("half_flights") as StaticBody3D
	var landing := flight.get_parent() as Node3D
	leader.global_position = landing.to_global(Vector3(flight.position.x,0.1,-0.6))
	if DisplayServer.get_name() != "headless":
		await frames(50)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/landing.png"))
	for direction in [1,-1]:
		for step in 140:
			leader.velocity = landing.global_basis * Vector3(0,-1,direction*3)
			leader.move_and_slide()
			await frames(1)
		var at := landing.to_local(leader.global_position)
		check(at.y > 1.35 and at.z > 4.1 if direction == 1 else absf(at.y) < 0.1 and at.z < 0.1,"Stair traversal %s" % at)
	var lip := get_tree().get_first_node_in_group("low_ledges") as StaticBody3D
	landing = lip.get_parent() as Node3D
	for loaded in [true,false]:
		leader.global_position = landing.to_global(Vector3(lip.position.x,0.05,1.8))
		leader.is_carrying_heavy = loaded
		for step in 78:
			leader.velocity = landing.global_basis * Vector3(0,-0.2,3)
			leader.move_and_slide()
			await frames(1)
		var at := landing.to_local(leader.global_position)
		check(at.z < 3.5 if loaded else at.y > 0.4 and at.z > 4.1,"Ledge loaded=%s %s" % [loaded,at])
	leader.is_carrying_heavy = true
	leader.global_position = landing.to_global(Vector3(15.85,0.55,5.5))
	for step in 130:
		leader.velocity = landing.global_basis * Vector3(0,-0.2,-3)
		leader.move_and_slide()
		await frames(1)
	var returned := landing.to_local(leader.global_position)
	check(returned.z < 0 and absf(returned.y) < 0.1,"Loaded return via ramp %s" % returned)
	leader.is_carrying_heavy = false
	leader.set_physics_process(true)
	var found := {}
	for item in get_tree().get_nodes_in_group("household_items"):
		found[item.record.kind] = item
	var radio = found.radio
	var chair = found.stool
	var keys := [radio.item_key,chair.item_key]
	leader.global_position = radio.global_position + Vector3.UP*0.1
	radio.interact(leader)
	radio.interact(leader)
	check(manager.carried_weight() == 1,"Radio packed exactly once")
	check(not chair.pickup_solo(leader),"No remote pickup")
	leader.global_position = chair.global_position
	check(chair.pickup_solo(leader),"Solo load")
	leader.global_position = manager.active_sector.get_exit_position()
	manager.evacuate()
	await frames(10)
	check(manager.furniture_stock.size()==2 and manager.pocket_load==0,"Unload both at lift")
	var home := get_tree().get_first_node_in_group("home_furnishing")
	for room: ApartmentSlot in get_tree().get_nodes_in_group("convertible_rooms"):
		if room.room_can_build() and not room.is_technical_bay and not home._tenants(room).is_empty():
			leader.global_position = room.global_position
			if home._room() == room:
				break
	manager.furniture_stock[0].wear = 4
	press(KEY_J)
	press(KEY_R)
	press(KEY_ENTER)
	check(get_tree().get_nodes_in_group("home_items").size()==1,"Rotate and place")
	press(KEY_H)
	press(KEY_Y)
	var placed := get_tree().get_first_node_in_group("home_items")
	check(placed != null and placed.get_meta("furnishing").wear == 3 and placed.get_meta("furnishing").has("recipient"),"Repair and gift in occupied apartment")
	press(KEY_U)
	check(manager.furniture_stock.size()==2,"Return to stock")
	var roster: Array[ResidentData] = []
	for person in get_tree().get_nodes_in_group("residents"):
		if person.can_join_expedition() and person.data.can_carry_heavy:
			roster.append(person.data)
			break
	check(manager.start_expedition("shallow","RESIDENTIAL",roster,true,"54320","",false),"Revisit")
	await frames(12)
	var repeated := false
	for item in get_tree().get_nodes_in_group("household_items"):
		if item.item_key in keys:
			repeated = true
	check(not repeated,"Delivered items stay gone")
	var mate := manager.squad_manager.members[1]
	for item in get_tree().get_nodes_in_group("household_items"):
		if item.record.kind == "desk":
			leader.global_position = item.global_position + Vector3.LEFT*0.15
			mate.global_position = item.global_position + Vector3.RIGHT*0.15
			check(item.pickup_duo(leader,mate) and mate.is_carrying_heavy,"Two carriers lift a desk")
			item.drop_cargo()
			check(not leader.is_carrying_heavy and not mate.is_carrying_heavy,"Both carriers free after dropping")
			break
	var other_radio
	for item in get_tree().get_nodes_in_group("household_items"):
		if item.record.kind == "radio":
			other_radio = item
			break
	leader.global_position = other_radio.global_position
	other_radio.interact(leader)
	check(manager.pocket_load == 1,"Pack before abort")
	manager.abort_expedition()
	check(manager.pocket_load == 0 and manager.furniture_stock.size() == 2,"Abort loses pocket cargo")
	print("HOUSEHOLD TEST: %d failures" % failures)
	get_tree().quit(failures)

