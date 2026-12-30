extends Node
var failures := 0
func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1
func _ready() -> void:
	call_deferred("_run")
func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
func props(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	for child in node.find_children("Prop_*", "Node3D", true, false):
		if child.has_meta("prop_key"):
			result.append(child)
	return result
func capture(center: Vector3, name: String, zoom: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = zoom
	add_child(camera)
	camera.global_position = center + Vector3(4, 16, 4)
	camera.look_at(center)
	camera.make_current()
	await frames(3)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/" + name + ".png"))
	camera.queue_free()
func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(25)
	var base_props := props(main)
	var base_lift := main.find_child("ElevatorEntry", true, false)
	var cabin := base_lift.get_node("CabinMesh") as CSGBox3D
	check(cabin.layers == 0 and cabin.find_child("Prop_custom_elevator", true, false) != null,"Base elevator appears as a model")
	var traveller := get_tree().get_first_node_in_group("player") as PlayerController
	traveller.global_position = base_lift.global_position + Vector3(0,0.2,2.2)
	await capture(base_lift.global_position + Vector3.UP, "model_lift_base", 5)
	check(base_props.size() > 10, "Base has actual imported furniture: %d" % base_props.size())
	for node in base_props:
		if node.get_meta("prop_key") == "custom_counter":
			var player := get_tree().get_first_node_in_group("player") as PlayerController
			player.global_position = (node as Node3D).global_position + Vector3(1,0,1)
			await capture((node as Node3D).global_position,"model_base_detail",8)
			break
	EconomyManager.add_resource("fuel",30)
	EconomyManager.add_resource("ammo",8)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false),"Launch real residential raid")
	await frames(20)
	var sector := ExpeditionManager.active_sector
	var raid_props := props(sector)
	var lift := sector._entry_room.get_node("ElevatorExit/LiftMesh") as CSGBox3D
	var lift_model := lift.find_child("Prop_custom_elevator", true, false) as Node3D
	check(lift_model != null and lift.layers == 0 and lift.use_collision and is_equal_approx(lift_model.rotation.y,PI*0.5),"Raid elevator model faces room and preserves collision")
	check(raid_props.size() > 30, "Raid has actual imported objects: %d" % raid_props.size())
	var found := get_tree().get_first_node_in_group("household_items")
	check(found != null and props(found).size() > 0, "Carryable items have imported models")
	if found != null:
		var player := ExpeditionManager.squad_manager.get_active_leader() as PlayerController
		player.global_position = (found as Node3D).global_position + Vector3(1,0,1)
		await capture((found as Node3D).global_position,"model_raid_apartment",8)
	var leader := ExpeditionManager.squad_manager.get_active_leader() as PlayerController
	var weapon := leader.find_child("HeldWeaponVisual",true,false) as Node3D
	check(weapon != null and weapon.visible, "Existing generic firearm has an animated hand visual")
	if weapon != null:
		check(weapon.global_position.distance_to(leader.global_position) < 2.1,"Gun follows character")
		var display := weapon.get_node_or_null("ArmoryDisplay")
		check(display != null and display.get("slot_nodes").size() == 11,"Modular fictional display uses all eleven existing slots")
		leader.global_position = sector.get_entry_position() + Vector3.UP * 0.1
		await frames(5)
		await capture(leader.global_position + Vector3.UP * 0.8,"model_weapon_detail",3)
		leader.is_carrying_heavy = true
		await get_tree().process_frame
		await get_tree().process_frame
		check(not weapon.visible,"Weapon hidden while carrying heavy load")
		leader.is_carrying_heavy = false
	print("MODEL INTEGRATION RESULT: %d failures" % failures)
	get_tree().quit(failures)