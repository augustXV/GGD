extends Node
const FAUNA := preload("res://scripts/expedition/floor_fauna.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok: failures += 1

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var biome := "LIFT_SHAFT_BIOME"
	var number := 72000
	while number < 73000 and FAUNA.rolls(biome,number,false).size()!=4:
		number += 1
	check(number<73000 and "lift" not in FAUNA.rolls(biome,number,true),"Archive excludes second boss")
	for id in FAUNA.CHANCES:
		var valid := true
		for seed_id in 150:
			var picked := FAUNA.rolls(id,seed_id,false)
			if picked != FAUNA.rolls(id,seed_id,false) or (id=="BETONVOROT_BIOME" and "lift" in picked):
				valid = false
		check(valid,"Stable population "+id)
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for frame in 20: await get_tree().physics_frame
	EconomyManager.add_resource("fuel",60)
	check(ExpeditionManager.start_expedition("deep",biome,[],true,str(number),"",false),"Launch "+str(number))
	for frame in 60: await get_tree().physics_frame
	var sector := ExpeditionManager.active_sector
	var player := ExpeditionManager.squad_manager.get_active_leader()
	var mobs := {}
	for mob in sector.get_children():
		if mob is FAUNA.CREATURE:
			mobs[mob.kind] = mob
			mob.set_physics_process(false)
	check(mobs.size()==3,"Species "+str(mobs.keys()))
	check(get_tree().get_nodes_in_group("archive_workers").size()==2,"Field workers")
	var start := player.global_position
	if mobs.has("lost"):
		var soldier = mobs.lost
		soldier.global_position = start + Vector3.BACK*3
		soldier.rotation.y = 0
		soldier.hit_by(player,10)
		check(soldier.hp==85,"Frontal armour")
		soldier.rotation.y = PI
		soldier.hit_by(player,10)
		check(soldier.hp==55,"Cylinder")
	if mobs.has("woodlouse"):
		var bug = mobs.woodlouse
		bug.global_position = start + Vector3.LEFT*4
		bug.hit_by(player,20)
		check(bug.hp==34 and bug.flee>0 and not bug.is_in_group("enemies"),"Resistant, passive and flees")
		bug.apply_chemical_damage(40)
		check(sector.floor_memory.has("woodlouse_loot"),"Lime remains on floor")
	if mobs.has("lift"):
		var boss = mobs.lift
		boss.global_position = start+Vector3.RIGHT*5
		boss.target = player
		boss._chase(0.016)
		check(boss.attack=="hook" and boss.cable.visible,"Hook telegraphed")
		boss._strike()
		check(player.global_position.distance_to(boss.global_position)<2.0,"Hook pulls")
		boss.cooldown = 0
		boss._chase(0.016)
		var hp := player.current_hp
		boss._strike()
		check(player.current_hp<hp,"Counterweight impact")
		boss.take_damage(1000)
		for drop in get_tree().get_nodes_in_group("field_supplies"):
			if drop is FAUNA.CREATURE.DROP and drop.item.id=="lift_cable":
				drop.interact(player)
		check(BaseEventManager.carried_items.get("lift_cable",0)==1,"Cable pickup")
		check(sector.floor_memory.get("armory_victories",{}).has("lift"),"Boss blueprint dropped")
	player.global_position = start
	while sector.nav_region.is_baking():
		OS.delay_msec(10)
		await get_tree().physics_frame
	ExpeditionManager.evacuate()
	for frame in 10: await get_tree().physics_frame
	check(BaseEventManager.request_stock.get("lift_cable",0)==1,"Cable delivered to block")
	check(ExpeditionManager.start_expedition("deep",biome,[],true,str(number),"",false),"Revisit")
	for frame in 30: await get_tree().physics_frame
	sector = ExpeditionManager.active_sector
	check(get_tree().get_nodes_in_group("lift_cadavers").is_empty() and get_tree().get_nodes_in_group("betonoeds").is_empty(),"Defeated creatures stay gone")
	var restored := []
	for drop in get_tree().get_nodes_in_group("field_supplies"):
		if drop is FAUNA.CREATURE.DROP:
			restored.append(drop.item.id)
	check(restored.count("lime_sac")==1 and not restored.has("lift_cable"),"Only unclaimed reward returns")
	while sector.nav_region.is_baking():
		OS.delay_msec(10)
		await get_tree().physics_frame
	ExpeditionManager.evacuate()
	for frame in 10: await get_tree().physics_frame
	print("FAUNA RESULT: ",failures)
	get_tree().quit(failures)
