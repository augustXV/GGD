extends Node
const VALIDATE := preload("res://scripts/resources/content_validation.gd")
const BIOMES := preload("res://data/biome_catalog_data.tres")
const ROOMS := preload("res://data/base_room_catalog_data.tres")
const EVENTS := preload("res://data/base_event_catalog_data.tres")
const EXP := preload("res://data/default_expedition_config.tres")
const ECO := preload("res://data/default_economy_config.tres")
var failures := 0

func check(ok: bool, label: String, errors: Array[String] = []) -> void:
	print("PASS: " if ok else "FAIL: ", label, " ", errors)
	if not ok:
		failures += 1

func _ready() -> void:
	var errors: Array[String] = []
	var dialogues: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/dialogues.json"))
	VALIDATE.dialogues(dialogues,errors)
	check(errors.is_empty(),"dialogues",errors)
	errors.clear()
	var resident_paths: Array = ["res://data/semyonich_data.tres"]
	for name in DirAccess.get_files_at("res://data/residents"):
		if name.ends_with(".tres"):
			resident_paths.append("res://data/residents/" + name)
	var resident_ids := []
	var resident_names := []
	for path in resident_paths:
		var person := load(path) as ResidentData
		VALIDATE.resident(person,dialogues.keys(),path,errors)
		if person != null:
			resident_ids.append(person.default_dialogue_id)
			resident_names.append(person.resident_name)
	VALIDATE.unique_ids(resident_ids,"resident IDs",errors)
	VALIDATE.unique_ids(resident_names,"resident names",errors)
	for path in resident_paths:
		var person := load(path) as ResidentData
		if person != null and not person.paired_with.is_empty() and person.paired_with not in resident_names:
			errors.append("resident unknown pair " + path)
	var base := preload("res://data/default_floor_layout_config.tres") as FloorLayoutConfig
	var base_ids := []
	for person in base.resident_pool:
		if not person is ResidentData or person.resource_path not in resident_paths:
			errors.append("unknown base resident")
		else:
			base_ids.append(person.default_dialogue_id)
	VALIDATE.unique_ids(base_ids,"base roster",errors)
	check(errors.is_empty(),"resident data %d, base pool %d" % [resident_ids.size(),base_ids.size()],errors)
	errors.clear()
	VALIDATE.biomes(BIOMES,errors)
	VALIDATE.base_rooms(ROOMS,errors)
	VALIDATE.event_catalog(EVENTS,resident_ids,errors)
	VALIDATE.expedition(EXP,BIOMES.ordinary+BIOMES.special+["DEFAULT"],errors)
	VALIDATE.economy(ECO,errors)
	var apartment := preload("res://data/default_apartment_config.tres")
	for id in apartment.build_costs:
		VALIDATE.bundle(apartment.build_costs[id],"apartment " + id,errors)
	for key in ["farm_input","farm_output","workshop_parts_input","workshop_parts_output","workshop_ammo_input","workshop_ammo_output","medbay_input","medbay_output"]:
		VALIDATE.bundle(apartment.get(key),"apartment " + key,errors)
	var enemy := preload("res://data/default_enemy_config.tres")
	if enemy.max_hp <= 0 or enemy.move_speed <= 0 or enemy.attack_interval <= 0 or enemy.max_alive < 0:
		errors.append("enemy: invalid HP/speed/interval/cap")
	var cases: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/poveryev_cases.json"))
	if not cases is Array or cases.is_empty() or not cases.all(func(v): return v is String and not v.strip_edges().is_empty()):
		errors.append("archive cases: expected nonempty text list")
	check(errors.is_empty(),"all active catalogs and existing apartment/enemy/archive data",errors)
	errors.clear()
	var biome := BIOMES.duplicate(true)
	biome.ordinary.append(biome.ordinary[0])
	biome.styles.RESIDENTIAL.append("missing_style")
	VALIDATE.biomes(biome,errors)
	check(errors.size() >= 2,"reject duplicate biome and unknown style",errors)
	errors.clear()
	var event := EVENTS.duplicate(true)
	event.events.leaking_pipes.choices[0].item = "missing_item"
	event.events.leaking_pipes.choices[1].id = event.events.leaking_pipes.choices[0].id
	event.events.leaking_pipes.choices[1].cost = {"invalid":2}
	event.events.leaking_pipes.erase("description")
	VALIDATE.event_catalog(event,resident_ids,errors)
	check(errors.size() >= 4,"reject event ID/link/resource/required field",errors)
	errors.clear()
	var exp := EXP.duplicate(true) as ExpeditionConfig
	exp.standard_room_paths.append(exp.standard_room_paths[0])
	exp.standard_room_paths.append("res://missing.tscn")
	exp.recruit_data_pool.append("res://missing.tres")
	VALIDATE.expedition(exp,BIOMES.ordinary+BIOMES.special,errors)
	check(errors.size() >= 3,"reject room/recruit reference and duplicate",errors)
	errors.clear()
	var eco := ECO.duplicate(true) as EconomyConfig
	eco.quota_cycle_day = 0
	eco.quota_success_reward = {"food":-1}
	VALIDATE.economy(eco,errors)
	check(errors.size() == 2,"reject invalid economy",errors)
	errors.clear()
	var broken: Dictionary = dialogues.duplicate(true)
	broken.values()[0].choices[0].next_dialogue = "missing_dialogue"
	VALIDATE.dialogues(broken,errors)
	check(not errors.is_empty(),"reject broken dialogue link",errors)
	errors.clear()
	var person := load(resident_paths[0]).duplicate(true) as ResidentData
	person.default_dialogue_id = "missing_dialogue"
	VALIDATE.resident(person,dialogues.keys(),"fixture",errors)
	VALIDATE.unique_ids(["same","same"],"resident IDs",errors)
	var room := ROOMS.duplicate(true)
	room.rooms.packing.module = "missing_module"
	VALIDATE.base_rooms(room,errors)
	check(errors.size() == 3,"reject resident reference/ID and room module",errors)
	get_tree().quit(1 if failures else 0)
