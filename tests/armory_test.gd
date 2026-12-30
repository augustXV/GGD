extends Node

var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ")+label+" "+Armory.notice)
	if not ok: failures += 1

func supply() -> void:
	for key in ["parts","meds","fuel","ammo"]: EconomyManager.add_resource(key,60)

func complete() -> void:
	for i in 5: Armory.advance(i)
	supply()

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25: await get_tree().physics_frame
	supply()
	for slot in get_tree().get_nodes_in_group("convertible_rooms"):
		if slot.room_can_build() and slot.build("armory"): break
	check(Armory.powered(),"Build and power")
	check(not Armory.workers().is_empty(),"Specialist")
	if not Armory.station(): get_tree().quit(1); return
	Armory.station().interact(null)
	var ui = Armory.ui
	for i in 5: ui._tab(i)
	ui.close()
	check(Armory.order("upgrade"),"Upgrade")
	complete()
	var before := EconomyManager.get_amount("parts")
	check(not Armory.order("assemble","air",0,{"frame":"bad"}) and before==EconomyManager.get_amount("parts"),"Reject invalid order")
	check(Armory.order("part","air_chamber_1"),"Spare")
	complete()
	var plan := Armory.defaults("air")
	if not Armory.spares.is_empty(): plan.chamber = Armory.spares.keys()[0]
	check(Armory.order("assemble","air",0,plan,"Тест"),"Assembly")
	complete()
	var gun: Dictionary = Armory.guns.values().back()
	check(gun.title=="Тест" and gun.parts.size()==11 and gun.stats.ammo=="air_2","Modular instance")
	Armory.assign(gun.id,Armory.WARDEN)
	ui.open()
	ui._tab(1)
	ui._family("air")
	if DisplayServer.get_name()!="headless":
		for i in 5: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/armory_preview.png"))
	ui._tab(2)
	ui.close()
	var number: String = ExpeditionManager.get_floor_destinations()[0].floor_number
	check(ExpeditionManager.start_destination(number,[],true,false),"Raid")
	for i in 18: await get_tree().physics_frame
	var actor := ExpeditionManager.squad_manager.get_active_leader()
	var n := Armory.ready_rounds(actor)
	check(Armory.prepare(actor,false) and Armory.ready_rounds(actor)==n-1 and gun.stats.min_hp<100,"Fire and wear")
	gun.jam = true
	check(not Armory.prepare(actor,false),"Jam stops shot")
	Armory.service(actor,false)
	Armory.tick(actor,3)
	check(not gun.jam and gun.used==0,"Clear jam")
	var bp := Armory.reward("archive",actor.global_position,true)
	check(bp=="bp_file" and Armory.reward("archive",actor.global_position)=="","Unique plan")
	Armory.lose(actor)
	check(Armory.weapon(actor).is_empty(),"Lost weapon")
	ExpeditionManager.evacuate()
	for i in 8: await get_tree().physics_frame
	check(ExpeditionManager.start_destination(number,[],true,false),"Revisit")
	for i in 18: await get_tree().physics_frame
	actor = ExpeditionManager.squad_manager.get_active_leader()
	check(Armory.weapon(actor).is_empty(),"No free replacement")
	for drop in get_tree().get_nodes_in_group("field_supplies"):
		if drop.get("item") is Dictionary and drop.item.id in [bp,str(gun.id)]:
			actor.global_position = drop.global_position
			drop.interact(actor)
	check(Armory.recovered.has(gun.id) and BaseEventManager.carried_items.has(bp),"Retrieve physical drops")
	ExpeditionManager.evacuate()
	for i in 6: await get_tree().physics_frame
	check(gun.lost=="" and BaseEventManager.request_stock.has(bp),"Extract")
	check(Armory.order("research",bp),"Research")
	complete()
	check(Armory.known.has(bp),"Study")
	Armory.level = 5
	Armory.known.bp_coil = true
	Armory.known.bp_guard = true
	for family in Armory.C.FAMILIES:
		check(Armory.order("assemble",family,0,Armory.defaults(family)),"Build "+family)
		complete()
		var instance: Dictionary = Armory.guns.values().back()
		check(instance.family==family and instance.stats.damage>0,"Stats "+family)
	check(Armory.order("part","bp_guard"),"Unique module")
	complete()
	if not Armory.spares.is_empty():
		check(Armory.swap(gun.id,Armory.spares.keys().back()) and gun.stats.guard<1,"Swap")
		check(Armory.dismantle(gun.id) and Armory.spares.size()==12,"Dismantle")
	print("ARMORY RESULT: ",failures)
	get_tree().quit(failures)
