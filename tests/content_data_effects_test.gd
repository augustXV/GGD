extends Node
const PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
const ROOMS := preload("res://scripts/building/base_room_catalog.gd")
const EVENTS := preload("res://scripts/building/base_event_catalog.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1
func _ready() -> void:
	call_deferred("_run")
func _run() -> void:
	# Change cached authored data in this isolated test process only; no files are written.
	var base := preload("res://data/default_floor_layout_config.tres")
	for person in base.resident_pool:
		person.start_hunger = 73
	GameManager.current_floor_id = "54321"
	add_child(preload("res://scenes/main_test.tscn").instantiate())
	for i in 20:
		await get_tree().physics_frame
	var people := BaseEventManager.residents()
	check(not people.is_empty() and people.all(func(p): return p.hunger == 73),"ResidentData changed real spawned residents")
	var room_data: Resource = load("res://data/base_room_catalog_data.tres")
	room_data.rooms.packing.cost.parts = 7
	var slot := get_tree().get_first_node_in_group("apartment_slots") as ApartmentSlot
	check(slot != null and slot.build_cost("packing").parts == 7,"room resource changed real build cost")
	var eco := preload("res://data/default_economy_config.tres").duplicate(true) as EconomyConfig
	eco.start_food = 9
	eco.quota_cycle_day = 2
	eco.quota_success_reward = {"food":4}
	EconomyManager.load_from_config(eco)
	EconomyManager.quota_progress = EconomyManager.quota_target
	EconomyManager.check_quota_day(3)
	check(EconomyManager.get_amount("food") == 13,"economy resource changes initial stock and actual quota reward")
	var event_data: Resource = load("res://data/base_event_catalog_data.tres")
	event_data.events["test_spare_stock"] = {"title":"Test","category":"Test","description":"Test","duration":0,"instant_reward":{"food":2}}
	check(BaseEventManager.open_event("test_spare_stock") > 0 and EconomyManager.get_amount("food") == 15,"new existing-mechanic event ID works without controller changes")
	var biome_data: Resource = load("res://data/biome_catalog_data.tres")
	biome_data.styles.RESIDENTIAL = ["storage"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 54320
	check(PROFILE.style_for("RESIDENTIAL",rng) == "storage","biome pool altered by resource")
	ExpeditionManager.config = ExpeditionManager.config.duplicate(true)
	ExpeditionManager.config.base_target_cells = 16
	ExpeditionManager.config.size_variance = 0.0
	ExpeditionManager.config.standard_room_paths = ["res://scenes/expedition/rooms/room_template_1x1.tscn"]
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false,54320),"actual modified expedition launched")
	var sector := ExpeditionManager.active_sector
	check(sector != null and sector.generator.base_target_cells == 16 and sector.generator.standard_room_scenes.size() == 1,"room pool and size used by real generator")
	get_tree().quit(1 if failures else 0)
