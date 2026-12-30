extends Node
const ARCHIVE := preload("res://scripts/expedition/poveryev.gd")
var failures := 0
var hall: ARCHIVE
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
	if code in ["back","safe"]:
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
	check(ExpeditionManager.start_destination(number,[],true,false),"Enter marked floor")
	await frames(15)
	hall = ExpeditionManager.active_sector.nav_region.get_node("Archive")
	if not hall.memory.has("archive_end"):
		var title := hall.get_node_or_null("EnemyName") as Label3D
		check(title!=null and title.text=="Поверьев" and not title.no_depth_test,"Archive boss nameplate")
		for worker in hall.workers:
			var worker_name := worker.get_node_or_null("EnemyName") as Label3D
			check(worker_name!=null and worker_name.text=="Завхозник","Archive worker nameplate")
	leader = ExpeditionManager.squad_manager.get_active_leader()
	leader.set_physics_process(false)
	await use("enter")
	check(hall.inside,"Enter the hall")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	await frames(20)
	EconomyManager.add_resource("fuel",40)
	for dest in ExpeditionManager.get_floor_destinations():
		if dest.get("has_archive",false):
			check(dest.biome_id!="BETONVOROT_BIOME","Archive and bath on distinct floors")
			number = dest.floor_number
	await launch()
	var nav := hall.sector.nav_region
	for i in 450:
		if not nav.is_baking() and NavigationServer3D.map_get_closest_point(nav.get_navigation_map(),hall.global_position).distance_to(hall.global_position)<8:
			break
		await frames(1)
	for code in ["file","forms","nest","safe","escape","boss"]:
		var goal: Vector3 = hall.posts[code].global_position
		var path := NavigationServer3D.map_get_path(nav.get_navigation_map(),leader.global_position,goal,true)
		check(path.size()>1 and path[-1].distance_to(goal)<3.2,"Route to "+code)
	await use("safe")
	check(not hall.memory.has("archive_safe"),"Safe locked")
	if DisplayServer.get_name() != "headless":
		leader.global_position = hall.to_global(Vector3(0,0.1,4.7))
		var camera := leader.camera_rig
		camera.adjust_zoom(-6)
		await frames(50)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/poveryev.png"))
	hall.posts.boss.take_damage(150)
	check(hall.posts.boss.hp==105,"Arm protected")
	leader.global_position = hall.to_global(Vector3(0,0.05,5))
	leader.visual_pivot.global_basis = Basis.IDENTITY
	# Test all five pellets against the cabinet/arm without a moving worker intercepting one.
	for i in hall.workers.size():
		hall.workers[i].position = Vector3(5+i,0,9)
	await frames(2)
	EconomyManager.add_resource("ammo",10)
	for i in 2:
		leader._fire_shot()
		await frames(2)
	check(hall.opened,"Live shots break the front cabinet")
	for i in 3:
		leader._fire_shot()
		await frames(2)
	check(hall.posts.boss.hp==0,"Bullets hit the exposed arm")
	check(hall.opened and not hall.memory.has("archive_end"),"HP alone cannot finish")
	hall.clock = 0
	await frames(3)
	check(hall.warning.visible,"Telegraphed collapse")
	var hp := leader.current_hp
	leader.global_position += Vector3.RIGHT*5
	hall.clock = 0
	await frames(3)
	check(hp == leader.current_hp,"Step out of drop zone")
	await use("boss")
	check(hall.memory.get("archive_end") == "stamp","Break stamp")
	check(hall.memory.get("plans",{}).has("bp_stamp"),"Boss blueprint dropped")
	await use("safe")
	await use("safe")
	check(ExpeditionManager.carried_weight()==7,"Safe looted once")
	await use("back")
	check(not hall.inside,"Leave without countdown")
	leader.set_physics_process(true)
	ExpeditionManager.evacuate()
	await frames(8)
	check(BaseEventManager.request_stock.has("archive_sun"),"Loot delivered")
	await launch()
	check(hall.phase==ARCHIVE.Phase.DEFEATED and hall.memory.archive_safe,"Victory persists")
	await use("back")
	leader.set_physics_process(true)
	ExpeditionManager.evacuate()
	await frames(8)
	# Reset only fixture data to play the same seed with the other solution.
	ExpeditionManager.get_floor_state(number).erase("archive_end")
	ExpeditionManager.get_floor_state(number).erase("archive_safe")
	await launch()
	var bug := hall.workers[0]
	hall.job_delay = 100
	await frames(2)
	check(bug is CharacterBody3D and bug.is_on_floor(),"Worker grounded")
	if DisplayServer.get_name() != "headless" and "--worker" in OS.get_cmdline_user_args():
		var cam := Camera3D.new()
		hall.add_child(cam)
		var model := hall.workers[1]
		cam.global_position = model.to_global(Vector3(-2.4,2.15,3.1))
		cam.look_at(model.to_global(Vector3(0,0.49,0.16)))
		cam.fov = 35
		cam.make_current()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/zavhoznik.png"))
		cam.queue_free()
	bug.parcel.hide()
	leader.global_position = bug.global_position + Vector3.RIGHT
	await frames(3)
	check(not leader.has_meta("archive_unarmed") and bug.reach>0,"Grab telegraphed")
	await frames(32)
	check(leader.has_meta("archive_unarmed"),"Empty-handed worker takes firearm")
	await frames(40)
	await use("nest")
	check(not leader.has_meta("archive_unarmed"),"Weapon recovered at inventory heap")
	hall._calm()
	check(hall.workers.size()==2 and bug.rig.scale.x==0.5,"Two slim workers")
	var ammo := EconomyManager.get_amount("ammo")
	EconomyManager.try_spend({"ammo":ammo})
	hall.pacified = 0
	leader.set_flashlight_enabled(true)
	bug.position = Vector3(5,0,8)
	bug.velocity = Vector3.ZERO
	leader.global_position = bug.global_position + Vector3.RIGHT
	await frames(36)

	check(leader.has_meta("archive_lamp") and not leader.flashlight.visible,"Lit flashlight taken")
	await frames(50)
	await use("nest")
	check(leader.flashlight.visible and not leader.has_meta("archive_lamp"),"Lamp recovered")
	EconomyManager.add_resource("ammo",ammo)
	await use("forms")
	leader.global_position = hall.to_global(Vector3(0,0,10))
	leader.visual_pivot.global_basis = Basis.IDENTITY
	var toss := InputEventKey.new()
	toss.physical_keycode = KEY_J
	toss.pressed = true
	hall._unhandled_input(toss)
	check(hall.forms==0 and is_instance_valid(hall.bait),"Throw certificate")
	await frames(170)
	if is_instance_valid(hall.bait):
		for worker in hall.workers:
			print("Bait route: ",worker.position," via ",hall.to_local(worker.next_point)," carrying ",worker.carrying()," goal ",hall.bait.position)
	check(not is_instance_valid(hall.bait) and hall.pacified>6,"Paper eaten, squad ignored")
	await check_hoarding()
	await check_workers()
	await use("file")
	await use("forms")
	await use("nest")
	await frames(260)
	check(hall.memory.get("archive_end") == "file" and hall.posts.boss.hp==105,"Worker eats record without damage")
	await use("escape")
	await use("escape")
	check(not hall.inside,"Emergency exit")
	leader.set_physics_process(true)
	ExpeditionManager.evacuate()
	print("ARCHIVE RESULT: %d failures" % failures)
	get_tree().quit(failures)

func check_hoarding() -> void:
	hall.clock = 60
	hall.pacified = 30
	leader.global_position = hall.to_global(Vector3(0,0,11))
	for i in hall.workers.size():
		var worker := hall.workers[i]
		worker.position = Vector3(i,0,11.5)
		worker.refresh = 0
		worker.scan_delay = 0
		worker.velocity = Vector3.ZERO
		worker.parcel.hide()
	check(ExpeditionManager.collect_supplies({"parts":1}),"Pack tools")
	check(ExpeditionManager.drop_backpack_item("resource","parts",leader),"Drop tools")
	var item: Node3D
	for node in get_tree().get_nodes_in_group("field_supplies"):
		if node.get_script()==preload("res://scripts/interactables/backpack_drop.gd") and node.item.id=="parts":
			item = node
	for j in 100:
		await frames(1)
		if item.has_meta("archive_carried"):
			break
	var carriers := 0
	for worker in hall.workers:
		if worker.cargo==item:
			carriers += 1
	check(carriers==1 and item.has_meta("archive_carried"),"One worker picks up dropped tools")
	if carriers!=1:
		return
	item.interact(leader)
	check(not ExpeditionManager.carried_supplies.has("parts"),"No duplication in transit")
	for j in 360:
		await frames(1)
		if item.has_meta("archive_stored"):
			break
	check(item.has_meta("archive_stored") and item.global_position.distance_to(hall.posts.nest.global_position)<4,"Tools reach heap")
	leader.global_position = item.global_position + Vector3.RIGHT
	item.interact(leader)
	check(ExpeditionManager.carried_supplies.get("parts")==1,"Recover original item")
	check(hall.reporter!=null and not hall.rallied,"Taking stored loot starts complaint")
	hall._calm()
	var cargo := HeavyCargo.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	cargo.add_child(collider)
	hall.add_child(cargo)
	cargo.position = Vector3(0,0.6,10)
	cargo.freeze = true
	leader.global_position = hall.to_global(Vector3(0,0,10))
	var worker := hall.workers[0] if not hall.workers[0].carrying() else hall.workers[1]
	check(not worker.carrying(),"Empty worker ready for theft")
	worker.position = Vector3(1,0,10)
	worker.velocity = Vector3.ZERO
	hall.pacified = 0
	check(cargo.pickup_solo(leader),"Carry solo load")
	await frames(36)
	check(not leader.is_carrying_heavy and worker.cargo==cargo and not cargo.pickup_solo(leader),"Steal solo load and lock during transport")
	hall.pacified = 30
	for j in 360:
		await frames(1)
		if cargo.has_meta("archive_stored"):
			break
	leader.global_position = cargo.global_position + Vector3.RIGHT
	check(cargo.has_meta("archive_stored") and cargo.pickup_solo(leader),"Recover cargo at heap")
	cargo.drop_cargo()
	cargo.queue_free()


func check_workers() -> void:
	hall._calm()
	hall.clock = 60
	hall.pacified = 30
	var a := hall.workers[0]
	var b := hall.workers[1]
	for w in hall.workers:
		w.put_down(w.global_position,false)
		w.parcel.hide()
		w.velocity = Vector3.ZERO
		w.refresh = 0
	a.position = Vector3(-1,0,16)
	b.position = Vector3(1,0,16)
	leader.global_position = hall.to_global(Vector3(0,0,26))
	hall.job_delay = 0
	for i in 90:
		await frames(1)
		if is_instance_valid(hall.furniture) and a.cargo==hall.furniture:
			break
	var desk := hall.furniture
	check(is_instance_valid(desk) and a.cargo==desk and desk.has_meta("archive_carried"),"Two workers lift desk")
	if is_instance_valid(desk):
		for j in 650:
			await frames(1)
			if desk.has_meta("archive_stored"):
				break
		check(desk.has_meta("archive_stored") and desk.global_position.distance_to(hall.posts.nest.global_position)<4,"Desk delivered to heap")
	a.position = Vector3(-1,0,10)
	b.position = Vector3(6,0,10)
	var creature := CharacterBody3D.new()
	hall.add_child(creature)
	creature.position = Vector3(-1,0,8)
	creature.add_to_group("enemies")
	a.avoid_time = 0
	check(absf(a._avoid_creatures(Vector3.FORWARD,0.02).x)>0.2,"Worker steers around creatures")
	creature.remove_from_group("enemies")
	creature.queue_free()
	a.avoid_time = 0
	leader.global_position = hall.to_global(Vector3(-1,0,11))
	leader.visual_pivot.global_basis = Basis.IDENTITY
	var hp := leader.current_hp
	leader._melee_strike()
	check(hall.reporter==a and a.hp<80,"Melee starts complaint")
	await frames(35)
	check(not hall.rallied and leader.current_hp==hp and a.position.x>0,"Worker runs for help first")
	await frames(270)
	check(hall.rallied and leader.current_hp<hp,"Pair retaliates after meeting")
	check(a.is_in_group("attacking_workers") and b.is_in_group("attacking_workers"),"Squad can defend against rallied workers")
	hall._calm()
	b.hit_by(leader,100)
	hall._calm()
	a.position = Vector3(-1,0,10)
	a.hit_by(leader,1)
	hp = leader.current_hp
	await frames(45)
	check(leader.current_hp==hp and a.position.z<9,"Lone worker escapes in open space")
	hall._calm()
	a.position = Vector3(-41.3,0,-41.3)
	leader.global_position = hall.to_global(Vector3(-40.6,0,-40.6))
	a.bite_delay = 0
	a.hit_by(leader,1)
	await frames(35)
	check(leader.current_hp<hp,"Cornered lone worker defends itself")
	hall._calm()
	a.position = Vector3(5,0,7)
	b.recover(30)
	b.position = Vector3(4,0,8)
	hall.pacified = 10
	leader.global_position = hall.to_global(Vector3(5,0,10))
	leader.visual_pivot.global_basis = Basis.IDENTITY
	await frames(2)
	var before := a.hp
	leader._fire_shot()
	check(a.hp<before and hall.offender==leader,"Gunfire identifies offending player")
	hall._calm()
	hall.pacified = 10
