extends Node
const PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
const EVENTS := preload("res://scripts/building/base_event_catalog.gd")
const ROOMS := preload("res://scripts/building/base_room_catalog.gd")
func _ready() -> void:
	call_deferred("_run")
func _run() -> void:
	var snapshot := {"catalogs": [PROFILE.ORDINARY,PROFILE.SPECIAL,PROFILE.TITLES,PROFILE.STYLES,PROFILE.STYLE_TITLES,PROFILE.LOOT,PROFILE.NEIGHBORS,EVENTS.ITEMS,EVENTS.EVENTS,ROOMS.ROOMS].map(func(v): return var_to_str(v).sha256_text()), "routes": []}
	var rng := RandomNumberGenerator.new()
	var samples := []
	for biome in PROFILE.ORDINARY + PROFILE.SPECIAL + ["DEFAULT"]:
		rng.seed = 54320
		for role in ["arrival","junction","branch","passage"]:
			for i in 12:
				samples.append(PROFILE.style_for(biome,rng,role))
		samples.append(rng.state)
	snapshot["style_rng"] = var_to_str(samples).sha256_text()
	GameManager.current_floor_id = "54321"
	add_child(preload("res://scenes/main_test.tscn").instantiate())
	for i in 20:
		await get_tree().physics_frame
	snapshot["economy"] = EconomyManager.get_all()
	snapshot["destinations"] = ExpeditionManager.get_floor_destinations()
	for biome in ["RESIDENTIAL","GREENHOUSE","INDUSTRIAL"]:
		EconomyManager.add_resource("fuel",30)
		if not ExpeditionManager.start_expedition("shallow",biome,[],true,"54320","",false,54320):
			get_tree().quit(1)
			return
		var sector := ExpeditionManager.active_sector
		var rows := []
		for room in sector.generator._placed_rooms:
			rows.append([str(room.position),room.room_id,room.get_meta("room_style", ""),room.get_meta("route_label", "")])
		snapshot.routes.append([biome, rows, sector.generation_stats.duplicate(), sector.floor_memory.get("recruit_path", "")])
		ExpeditionManager.evacuate()
		for i in 20:
			await get_tree().physics_frame
	print("CONTENT_BASELINE ", JSON.stringify(snapshot))
	if "--compare" in OS.get_cmdline_user_args():
		var baseline: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://doc/content-data-before.json"))
		var actual: Variant = JSON.parse_string(JSON.stringify(snapshot))
		if baseline == null or JSON.stringify(actual) != JSON.stringify(baseline):
			print("FAIL: baseline mismatch; loaded=", baseline != null)
			if baseline is Dictionary:
				for key in actual:
					print(key, " equal=", JSON.stringify(actual[key]) == JSON.stringify(baseline.get(key)))
			get_tree().quit(1)
			return
		print("PASS: exact archived pre-migration snapshot")
	get_tree().quit(0)
