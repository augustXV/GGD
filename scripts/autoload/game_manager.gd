extends Node

signal phase_changed(phase: int, day: int)
signal time_updated(seconds_left: float)
signal day_started(day: int)
signal game_over(reason: String)
signal noise_made(world_pos: Vector3, radius: float)

enum Phase { DAY, SIREN, SAMOSBOR }

const CYCLE_CONFIG_PATH := "res://data/default_cycle_config.tres"

var config: CycleConfig
var current_day: int = 1
var current_phase: Phase = Phase.DAY
var seconds_left: float = 0.0
var is_game_over: bool = false
var kill_count: int = 0
var flags: Dictionary = {}
var current_floor_id: String = ""
var moonshine_active: bool = false
var moonshine_cycles: int = 0
var field_surgery_days: int = 0
var school_loot_runs: int = 0
var school_base_days: int = 0
var food_ingredients: Dictionary = {
	"special_fund_cans": "Банки Спецфонд",
	"blue_ration": "Синий пищпаёк",
	"red_ration": "Красный пищпаёк",
	"small_game": "Другие обитатели",
	"zoya_moss": "Сборы Моховой",
}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	config = load(CYCLE_CONFIG_PATH) as CycleConfig
	assert(config != null, "Не найден CycleConfig: " + CYCLE_CONFIG_PATH)
	seconds_left = config.day_duration
	generate_new_floor_id()
	_setup_warden_data()

func generate_new_floor_id() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	current_floor_id = str(rng.randi_range(10000, 99999))

func _setup_warden_data() -> void:
	var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	if player == null:
		return
	if player.resident_data == null:
		var warden := ResidentData.new()
		warden.resident_name = "Управдом"
		warden.role_title = "Управдом"
		warden.is_warden = true
		warden.work_specialty = "accounting"
		player.resident_data = warden
	else:
		player.resident_data.is_warden = true

func _process(delta: float) -> void:
	if is_game_over:
		return
	seconds_left -= delta
	time_updated.emit(maxf(0.0, seconds_left))
	if seconds_left <= 0.0:
		_advance_phase()

func _advance_phase() -> void:
	match current_phase:
		Phase.DAY:
			current_phase = Phase.SIREN
			seconds_left = config.siren_duration
		Phase.SIREN:
			current_phase = Phase.SAMOSBOR
			seconds_left = config.samosbor_duration
			_process_samosbor_voices()
		Phase.SAMOSBOR:
			current_phase = Phase.DAY
			_start_new_day()
			return
	phase_changed.emit(current_phase, current_day)

func _start_new_day() -> void:
	current_day += 1
	seconds_left = config.day_duration
	EconomyManager.check_quota_day(current_day)
	_consume_daily_upkeep()
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident != null:
			var decay: float = float(config.hunger_decay_per_day)
			if resident.data != null:
				decay *= resident.data.hunger_decay_mult
			var resident_floor: BuildingFloor = FloorLayout.get_floor_of(resident)
			if resident_floor != null and resident_floor.has_housing():
				decay *= resident_floor.get_housing_hunger_mult()
			resident.apply_social_deltas(-roundi(decay), 0, 0)
	day_started.emit(current_day)
	phase_changed.emit(current_phase, current_day)

func _consume_daily_upkeep() -> void:
	var residents: Array[Node] = get_tree().get_nodes_in_group("residents")
	var food_cost: int = config.daily_food_per_resident * residents.size()
	if food_cost > 0:
		if EconomyManager.try_spend({"food": food_cost}):
			EconomyManager.status_message.emit("День %d: роздано пайки (%d ед.)" % [current_day, food_cost])
		else:
			EconomyManager.status_message.emit("День %d: ПАЙКОВ НЕ ХВАТИЛО! Жильцы голодают." % current_day)
			for node: Node in residents:
				var resident: ResidentController = node as ResidentController
				if resident != null:
					resident.apply_social_deltas(0, -config.starvation_sanity_penalty, 0)
	if EconomyManager.try_spend({"fuel": config.daily_fuel_cost}):
		EconomyManager.status_message.emit("День %d: топливо на генератор списано (%d ед.)" % [current_day, config.daily_fuel_cost])
	else:
		EconomyManager.status_message.emit("День %d: ТОПЛИВО КОНЧИЛОСЬ! Блок мёрзнет." % current_day)
		for node: Node in residents:
			var resident: ResidentController = node as ResidentController
			if resident != null:
				resident.apply_social_deltas(0, -config.cold_sanity_penalty, 0)

func _process_samosbor_voices() -> void:
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident == null:
			continue
		if resident.sanity <= 25 or has_flag("anya_bereaved"):
			resident.apply_social_deltas(0, -10, 0)
			EconomyManager.status_message.emit("ГОЛОСА РОДНЫХ: %s пытается открыть гермодверь." % (
				resident.data.resident_name if resident.data != null else "Жилец"
			))

func run_daily_crises() -> void:
	var crisis: int = randi_range(1, 4)
	match crisis:
		1:
			EconomyManager.status_message.emit("Кризис: прорыв стояка со слизью.")
		2:
			var rescued: bool = EconomyManager.try_spend({"food": 0})
			EconomyManager.status_message.emit("Кризис: крысиный мор на складе; Банки Спецфонд в порядке.")
		3:
			EconomyManager.status_message.emit("Кризис: голоса из завала. Разбор стоит 1 Деталь.")
		4:
			if moonshine_active:
				if EconomyManager.try_spend({"food": 3}):
					EconomyManager.add_resource("meds", 0)
					EconomyManager.add_resource("ammo", 0)
					moonshine_cycles += 1
					set_flag("moonshine_active")
					EconomyManager.status_message.emit("Бражка работает: 3 Синих пайка -> 2 Спирта.")
				else:
					EconomyManager.status_message.emit("Бражка простаивает: не хватает Синих пайков.")

func craft_salty_tea() -> bool:
	if not EconomyManager.try_spend({"food": 1}):
		return false
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident != null:
			resident.apply_social_deltas(0, 5, 0)
	return true

func craft_kovalev_conserves() -> bool:
	if not EconomyManager.try_spend({"meds": 1}):
		return false
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident != null:
			resident.apply_social_deltas(20, 0, randi_range(0, 15))
	return true

func progress_field_surgery(marina_days: int) -> void:
	field_surgery_days = marina_days
	if field_surgery_days >= 3:
		set_flag("field_surgery_done")

func start_sashka_rescue() -> void:
	set_flag("sashka_rescue_active")

func resolve_sashka_rescue(buyout: bool) -> void:
	flags.erase("sashka_rescue_active")
	if buyout:
		set_flag("sashka_rescued")
	else:
		set_flag("skvoznyaki_hostile_forever")

func report_sashka_lost() -> void:
	set_flag("anya_bereaved")
	set_flag("sashka_lost")

func report_anya_lost() -> void:
	set_flag("anya_lost")

func register_kill() -> void:
	kill_count += 1

func set_flag(flag_name: String) -> void:
	flags[flag_name] = true

func has_flag(flag_name: String) -> bool:
	return bool(flags.get(flag_name, false))

func emit_noise(world_pos: Vector3, radius: float) -> void:
	noise_made.emit(world_pos, radius)

func trigger_game_over(reason: String) -> void:
	if is_game_over:
		return
	is_game_over = true
	game_over.emit(reason)

func restart_game() -> void:
	ExpeditionManager.abort_expedition()
	current_day = 1
	current_phase = Phase.DAY
	seconds_left = config.day_duration
	is_game_over = false
	kill_count = 0
	flags.clear()
	generate_new_floor_id()
	get_tree().paused = false
	get_tree().reload_current_scene()

func is_samosbor_active() -> bool:
	return current_phase == Phase.SAMOSBOR

func get_phase_name() -> String:
	match current_phase:
		Phase.SIREN:
			return "СИРЕНА"
		Phase.SAMOSBOR:
			return "САМОСБОР"
	return "ДЕНЬ"
