extends Node

var failures := 0

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ")+label)
	if not ok:
		failures += 1

func frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func extra(key: String) -> Node:
	for item in get_tree().get_nodes_in_group("household_items"):
		if item.item_key == key:
			return item
	return null

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	var manager := ExpeditionManager
	EconomyManager.add_resource("fuel",100)
	var roster: Array[ResidentData] = []
	for person in get_tree().get_nodes_in_group("residents"):
		if person.can_join_expedition() and person.data.can_carry_heavy:
			roster.append(person.data)
			break
	if not manager.start_expedition("shallow","RESIDENTIAL",roster,true,"54320","",false,54320):
		check(false,"Launch")
		get_tree().quit(1)
		return
	await frames(12)
	var leader := manager.squad_manager.get_active_leader()
	var solo
	var duo
	for item in get_tree().get_nodes_in_group("household_items"):
		if not str(item.item_key).contains("/extra-"):
			continue
		if item.record.kind == "desk" and duo == null:
			duo = item
		elif item.record.kind in ["stool","armchair","table"] and solo == null:
			solo = item
	check(solo != null and duo != null and manager.squad_manager.members.size()>1,"Extra solo and duo found")
	if solo == null or duo == null or manager.squad_manager.members.size()<2:
		manager.abort_expedition()
		get_tree().quit(1)
		return
	var solo_key: String = solo.item_key
	var duo_key: String = duo.item_key
	var exit: Vector3 = manager.active_sector.get_exit_position()
	leader.global_position = solo.global_position
	check(solo.pickup_solo(leader),"Pick up generated extra")
	leader.global_position = exit+Vector3(2,0,0)
	await frames(2)
	solo.drop_cargo()
	await frames(2)
	var pose: Transform3D = manager.active_sector.global_transform.affine_inverse()*solo.global_transform
	var mate := manager.squad_manager.members[1]
	leader.global_position = duo.global_position+Vector3.LEFT*0.15
	mate.global_position = duo.global_position+Vector3.RIGHT*0.15
	check(duo.pickup_duo(leader,mate),"Two carriers lift generated desk")
	leader.global_position = exit
	mate.global_position = exit
	var stock := manager.furniture_stock.size()
	manager.evacuate()
	await frames(12)
	check(manager.furniture_stock.size()==stock+1,"Duo delivered exactly once")
	if not manager.start_expedition("shallow","RESIDENTIAL",roster,true,"54320","",false,54320):
		check(false,"Revisit")
		get_tree().quit(1)
		return
	await frames(12)
	var restored = extra(solo_key)
	check(restored != null and extra(duo_key)==null,"Moved extra restored, delivered extra absent")
	if restored == null:
		manager.abort_expedition()
		get_tree().quit(1)
		return
	var actual: Transform3D = manager.active_sector.global_transform.affine_inverse()*restored.global_transform
	if not actual.is_equal_approx(pose):
		print("FURNITURE POSE before=",pose," after=",actual)
	check(actual.is_equal_approx(pose),"Moved pose preserved")
	leader = manager.squad_manager.get_active_leader()
	leader.global_position = restored.global_position
	check(restored.pickup_solo(leader),"Pick up restored extra")
	leader.global_position = manager.active_sector.get_exit_position()
	manager.evacuate()
	await frames(12)
	check(manager.furniture_stock.size()==stock+2,"Solo delivered exactly once")
	if not manager.start_expedition("shallow","RESIDENTIAL",roster,true,"54320","",false,54320):
		check(false,"Second revisit")
		get_tree().quit(1)
		return
	await frames(12)
	check(extra(solo_key)==null and extra(duo_key)==null,"Delivered extras never duplicate")
	manager.abort_expedition()
	print("FURNITURE CARGO failures=",failures)
	get_tree().quit(1 if failures else 0)
