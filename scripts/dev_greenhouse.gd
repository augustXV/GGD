extends "res://scripts/dev_sandbox.gd"

const RAID_LIGHTING := preload("res://scripts/expedition/raid_lighting.gd")
const INFECTION_ART := preload("res://scripts/expedition/greenhouse_infection_pilot.gd")
const AMBIENCE_ART := preload("res://scripts/expedition/greenhouse_ambience_pilot.gd")
var atmosphere: OptionButton
var atmosphere_pilot := RAID_LIGHTING.greenhouse_default_enabled()
var atmosphere_variant := 1 if atmosphere_pilot else 0
var infection_art: OptionButton
var infection_pilot := INFECTION_ART.default_enabled()
var ambience_art: OptionButton
var ambience_pilot := AMBIENCE_ART.default_enabled()

func _initialize() -> void:
	await super._initialize()
	for i in biome.item_count:
		if biome.get_item_text(i) == "GREENHOUSE":
			biome.select(i)
			break
	profile.select(1)
	atmosphere = _options("Atmosphere (F7)",["A - Original","B v2 - Restrained damp","B v1 - Previous wet","B dry - Control"])
	form.move_child(atmosphere.get_parent(),3)
	atmosphere.select(atmosphere_variant)
	atmosphere.item_selected.connect(set_atmosphere_variant)
	infection_art = _options("Infection art (F8)",["A - Original","B - Staged growth"])
	form.move_child(infection_art.get_parent(),4)
	infection_art.select(int(infection_pilot))
	infection_art.item_selected.connect(func(index: int): set_infection_pilot(index==1))
	ambience_art = _options("Air / sound (F9)",["A - Original","B - Local spores / steam / foley"])
	form.move_child(ambience_art.get_parent(),5)
	ambience_art.select(int(ambience_pilot))
	ambience_art.item_selected.connect(func(index: int): set_ambience_pilot(index==1))
	seed_number.value = 78533
	floor_number.value = 78533
	status.text = "GREENHOUSE • Deep • Seed 78533. Create / reset to play."

func set_atmosphere(enabled: bool) -> void:
	set_atmosphere_variant(1 if enabled else 0)

func set_atmosphere_variant(index: int) -> void:
	atmosphere_variant = clampi(index,0,3)
	atmosphere_pilot = atmosphere_variant != 0
	if is_instance_valid(atmosphere):
		atmosphere.select(atmosphere_variant)
	var sector := ExpeditionManager.active_sector
	if is_instance_valid(sector) and sector.biome_id == "GREENHOUSE" and is_instance_valid(sector.lighting):
		sector.lighting.set_greenhouse_atmosphere_pilot(atmosphere_pilot,[2,2,1,0][atmosphere_variant])
		print("GREENHOUSE atmosphere: ", ["A","B v2","B v1","B dry"][atmosphere_variant])

func set_infection_pilot(enabled: bool) -> void:
	infection_pilot = enabled
	if is_instance_valid(infection_art):
		infection_art.select(int(enabled))
	var sector := ExpeditionManager.active_sector
	if is_instance_valid(sector) and sector.biome_id == "GREENHOUSE":
		INFECTION_ART.apply(sector,enabled)
		print("GREENHOUSE infection art: ", "B" if enabled else "A")

func set_ambience_pilot(enabled: bool) -> void:
	ambience_pilot = enabled
	if is_instance_valid(ambience_art):
		ambience_art.select(int(enabled))
	var sector := ExpeditionManager.active_sector
	if is_instance_valid(sector) and sector.biome_id=="GREENHOUSE":
		AMBIENCE_ART.set_for_sector(sector,enabled)
		print("GREENHOUSE air / sound: ", "B" if enabled else "A")

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or busy:
		return
	if event.keycode == KEY_F7:
		set_atmosphere(not atmosphere_pilot)
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F8:
		set_infection_pilot(not infection_pilot)
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F9:
		set_ambience_pilot(not ambience_pilot)
		get_viewport().set_input_as_handled()

func rebuild() -> bool:
	var started := await super.rebuild()
	if started:
		set_atmosphere_variant(atmosphere_variant)
		set_infection_pilot(infection_pilot)
		set_ambience_pilot(ambience_pilot)
		var metrics := ExpeditionManager.active_sector.generator.build_metrics
		status.text = "%s | seed %d | %s planner" % [ExpeditionManager.current_biome, int(seed_number.value), metrics.get("planner", "unknown")]
		print("DEV ", status.text)
	return started
