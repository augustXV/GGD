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

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	config = load(CYCLE_CONFIG_PATH) as CycleConfig
	assert(config != null, "Не найден CycleConfig: " + CYCLE_CONFIG_PATH)
	seconds_left = config.day_duration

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
		Phase.SAMOSBOR:
			current_phase = Phase.DAY
			_start_new_day()
			return
	phase_changed.emit(current_phase, current_day)

func _start_new_day() -> void:
	current_day += 1
	seconds_left = config.day_duration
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
