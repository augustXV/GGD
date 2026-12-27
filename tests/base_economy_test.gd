extends Node

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var args:= OS.get_cmdline_user_args()
	GameManager.current_floor_id = args[0] if not args.is_empty() else "54321"
	var active: bool = args.size() < 2 or args[1] != "neglect"
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in range(15):
		await get_tree().physics_frame
	var starting_count: int = get_tree().get_nodes_in_group("residents").size()
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var tube := main.find_child("PneumaticTube", true, false) as PneumaticTube
	var trips: int = 0
	var shortage_days: int = 0
	var quota_hits: int = 0
	if active:
		var has_farm: bool = false
		for node: ProductionStation in get_tree().get_nodes_in_group("production_stations"):
			if node.work_role() == "farm": has_farm = true
		if not has_farm:
			for node: ApartmentSlot in get_tree().get_nodes_in_group("apartment_slots"):
				if node.built_type != "rubble": continue
				for child in node.get_children():
					if child is RubblePile:
						child.interact(player)
						break
				if node.build("farm"): break
	for day in range(1, 11):
		if active:
			var count: int = get_tree().get_nodes_in_group("residents").size()
			if EconomyManager.get_amount("food") < count * 2 or EconomyManager.get_amount("fuel") < 4 or EconomyManager.get_amount("parts") < 5:
				if ExpeditionManager.start_expedition("shallow"):
					trips += 1
					# Economic replay models a successful run, not combat/navigation.
					var crates: Array[Node] = ExpeditionManager.active_sector.find_children("*", "LootContainer", true, false)
					for i in range(mini(8, crates.size())):
						(crates[i] as LootContainer).interact(player)
					for i in range(8):
						await get_tree().physics_frame
					while is_instance_valid(ExpeditionManager.active_sector) and ExpeditionManager.active_sector.nav_region.is_baking():
						await get_tree().process_frame
					ExpeditionManager.evacuate()
					await get_tree().process_frame
			for station: ProductionStation in get_tree().get_nodes_in_group("production_stations"):
				if station.work_role() == "farm" and EconomyManager.get_amount("fuel") > 2:
					station.interact(player)
			if day % 3 == 0:
				while EconomyManager.quota_progress < EconomyManager.quota_target and EconomyManager.get_amount("parts") >= 2:
					tube.interact(player)
				if EconomyManager.quota_progress >= EconomyManager.quota_target:
					quota_hits += 1
			for node: Node in get_tree().get_nodes_in_group("system_panels"):
				var panel := node as SystemPanel
				if panel.target_floor.get_system_value(panel.system_id) < 50 and EconomyManager.get_amount("parts") >= 2:
					panel.interact(player)
			if GameManager.incident_resident() != null:
				GameManager.resolve_incident("treat")
		var count: int = get_tree().get_nodes_in_group("residents").size()
		var projected: int = EconomyManager.get_amount("food")
		for station: ProductionStation in get_tree().get_nodes_in_group("production_stations"):
			if station.pending: projected += int(station.projected_output().get("food", 0))
		if projected < count:
			shortage_days += 1
		if not GameManager.finish_day():
			print("BASE ECONOMY: FAIL cannot finish day ", day)
			get_tree().quit(1)
			return
		GameManager._advance_phase()
		GameManager._advance_phase()
		await get_tree().process_frame
		print("DAY ", day, " supplies ", EconomyManager.get_all(), " shortage ", projected < count)
	var avg_hunger: float = 0
	var total: int = 0
	for person: ResidentController in get_tree().get_nodes_in_group("residents"):
		avg_hunger += person.hunger
		total += 1
	avg_hunger /= float(maxi(total, 1))
	var good: bool = GameManager.current_day == 11 and (trips >= 1 and quota_hits >= 2 and shortage_days <= 2 and avg_hunger > 50 if active else shortage_days >= 4 and avg_hunger < 50)
	print("BASE ECONOMY: ", "OK" if good else "FAIL", " mode=", "active" if active else "neglect", " days=", GameManager.current_day-1, " trips=", trips, " quota=", quota_hits, " shortage=", shortage_days, " hunger=", avg_hunger, " residents=", total, "/",starting_count)
	get_tree().quit(0 if good else 1)