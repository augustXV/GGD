extends Node

var failures := 0

func check(ok: bool, message: String) -> void:
	print(("PASS: " if ok else "FAIL: ")+message)
	if not ok:
		failures += 1

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	var manager := ExpeditionManager
	EconomyManager.add_resource("fuel",30)
	EconomyManager.add_resource("ammo",5)
	var rig := get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	for i in 15:
		rig.adjust_zoom(-2.2)
	await frames(60)
	check(absf(rig.camera.size-4.0)<0.1,"Close zoom")
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var weapon := player.find_child("HeldWeaponVisual",true,false) as Node3D
	check(weapon != null and weapon.is_visible_in_tree(),"Armed at home")
	var planned := ["washdown","packing"]
	for slot: ApartmentSlot in get_tree().get_nodes_in_group("convertible_rooms"):
		if slot.room_can_build() and not planned.is_empty():
			check(slot.build(planned.pop_back(),true),"Build support facility")
	check(planned.is_empty() and manager.capacity_for(3)==46,"Packing increases team capacity")
	check(manager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Launch")
	await frames(20)
	var sector := manager.active_sector
	var patrols := {}
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy is PossessedEnemy and not enemy.patrol.is_empty():
			patrols[enemy] = enemy.global_position
	var grouped:=0
	for enemy in patrols:
		if enemy.neighbors.size()>=2 and enemy.patrol.size()>=2 and enemy.patrol[0].distance_to(enemy.patrol[-1])>1.0:
			grouped+=1
	check(grouped>=2,"Patrols sharing a block with distinct waypoints %d"%grouped)
	check(patrols.size() >= 4,"Patrols %d" % patrols.size())
	var stalls := get_tree().get_nodes_in_group("hall_stalls")
	var items := get_tree().get_nodes_in_group("field_supplies")
	check(stalls.size()>=4 and items.size()>20,"Sites %d, pickups %d" % [stalls.size(),items.size()])
	player.set_physics_process(false)
	var keys := []
	for item in items:
		if not (item.key.ends_with("/counter") or item.key.ends_with("/kitchen")):
			continue
		var kitchen: bool = item.key.ends_with("/kitchen")
		if kitchen in keys:
			continue
		var from := Vector3.LEFT if kitchen else Vector3.BACK
		player.global_position = item.get_parent().to_global(item.position + from*1.25 - Vector3.UP*0.92)
		player.visual_pivot.look_at(player.visual_pivot.global_position - item.get_parent().global_basis*from)
		await frames(5)
		player._refresh_interaction()
		check(player._current_target == item,"Focus " + item.key)
		if DisplayServer.get_name() != "headless":
			rig.adjust_zoom(3 if kitchen else 10)
			await frames(45)
			await RenderingServer.frame_post_draw
			var filename := "raid_kitchen" if kitchen else "raid_stall"
			get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/" + filename + ".png"))
		var event := InputEventAction.new()
		event.action = "interact"
		event.pressed = true
		player._unhandled_input(event)
		check(item.is_looted and sector.floor_memory.small_finds.has(item.key),"Space collects " + item.key)
		keys.append(kitchen)
		await frames(3)
		player._refresh_interaction()
		if keys.size() == 2:
			break
	check(keys.size()==2,"Kitchen and hall covered")
	var desk_key := ""
	for item in get_tree().get_nodes_in_group("household_items"):
		if item.record.kind != "desk" or item.record.wear == 4:
			continue
		desk_key = item.item_key
		player.global_position = item.global_position + item.global_basis * Vector3(0,-0.43,-1.25)
		player.visual_pivot.look_at(player.visual_pivot.global_position + item.global_basis.z)
		await frames(5)
		player._refresh_interaction()
		check(player._current_target == item,"Desk focus")
		var before := manager.carried_weight()
		var action := InputEventAction.new()
		action.action = "interact"
		action.pressed = true
		player._unhandled_input(action)
		player._unhandled_input(action)
		check(manager.carried_weight()==before+1 and item.searched.has(desk_key),"Search only once")
		break
	check(not desk_key.is_empty(),"Searchable furniture present")
	var sample := Node3D.new()
	sector.add_child(sample)
	sample.global_position = sector.get_exit_position() + Vector3.UP * 6
	player.global_position = sample.global_position
	player.visual_pivot.global_basis = Basis.IDENTITY
	var find := preload("res://scripts/expedition/field_supplies.gd")
	var local_memory := {}
	find.place(sample,Vector3(0,0,-0.8),"ammo","close",local_memory)
	find.place(sample,Vector3(0.45,0,-1.35),"parts","far",local_memory)
	await frames(5)
	player._refresh_interaction()
	check(player._current_target == sample.get_child(0),"Nearest overlapping item selected")
	sample.get_child(0).queue_free()
	await frames(3)
	player._refresh_interaction()
	check(player._current_target == sample.get_child(0),"Remaining item selected without moving")
	preload("res://scripts/expedition/interior_parts.gd").solid(sample,Vector3(0,1,-0.6),Vector3(3,2,0.15))
	await frames(3)
	player._refresh_interaction()
	check(player._current_target == null,"Wall stops interaction")
	sample.queue_free()
	player.global_position = sector.get_exit_position()
	await frames(90)
	var moving := 0
	for enemy in patrols:
		if is_instance_valid(enemy) and enemy.global_position.distance_to(patrols[enemy]) > 0.7:
			moving += 1
	check(moving >= 2,"Moving patrols %d" % moving)
	player.set_physics_process(true)
	player.contamination = 15
	manager.evacuate()
	await frames(5)
	check(player.contamination == 5,"Washdown cleans returning player")
	check(manager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Return to the floor")
	await frames(10)
	var remembered := false
	for item in get_tree().get_nodes_in_group("household_items"):
		if item.item_key == desk_key:
			remembered = item.searched.has(desk_key)
	check(remembered,"Searched desk stays empty")
	manager.abort_expedition()
	print("RAID CONTENT: %d failures" % failures)
	get_tree().quit(failures)

