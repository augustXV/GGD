extends Node

signal phase_changed(phase: int, day: int)
signal time_updated(seconds_left: float)
signal day_started(day: int)
signal game_over(reason: String)
signal noise_made(world_pos: Vector3, radius: float)

enum Phase { DAY, SIREN, SAMOSBOR }

const CYCLE_CONFIG_PATH := "res://data/default_cycle_config.tres"
const RESIDENT_INTERACTIONS := preload("res://scripts/npc/resident_interactions.gd")

var district = preload("res://scripts/expedition/district_network.gd").new()
var district_social = preload("res://scripts/expedition/district_social.gd").new()
var config: CycleConfig
var liquidator := false
var service_post: Node
var current_day: int = 1
var last_day_report: String = ""
var day_journal: Array[String] = []
var incident_resident_id: int = 0
var current_phase: Phase = Phase.DAY
var seconds_left: float = 0.0
var is_game_over: bool = false
var kill_count: int = 0
# Simulation randomness is independent of generation and cosmetic RNG.
var combat_rng := RandomNumberGenerator.new()
var combat_profile_enabled := false
var combat_ray_queries := 0
var combat_nav_requests := 0
var combat_last_resolve_usec := 0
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
	seconds_left = 0.0
	combat_rng.randomize()
	generate_new_floor_id()
	_setup_warden_data()

func set_combat_seed(value: int) -> void:
	combat_rng.seed = value

func begin_combat_profile() -> void:
	combat_ray_queries = 0
	combat_nav_requests = 0
	combat_last_resolve_usec = 0
	combat_profile_enabled = true

func combat_profile_snapshot() -> Dictionary:
	combat_profile_enabled = false
	return {"script_combat_rays":combat_ray_queries,"script_nav_target_requests":combat_nav_requests}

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
	if liquidator and is_instance_valid(service_post) and not get_tree().paused and not is_game_over and current_phase == Phase.DAY and not DialogueManager.is_dialogue_active:
		service_post.cycle_left -= delta
		if service_post.cycle_left <= 0: service_post.cycle()
	if get_tree().paused or is_game_over or current_phase == Phase.DAY:
		return
	seconds_left -= delta
	time_updated.emit(maxf(0.0, seconds_left))
	if seconds_left <= 0.0:
		_advance_phase()

func finish_day() -> bool:
	if is_game_over or current_phase != Phase.DAY or ExpeditionManager.is_expedition_active or DialogueManager.is_dialogue_active:
		return false
	# Resolve reachable orders without making the player wait for a walk animation.
	for resident: ResidentController in BaseEventManager.residents(true):
		resident.settle_planned_work()
	_advance_phase()
	return true

func _advance_phase() -> void:
	match current_phase:
		Phase.DAY:
			current_phase = Phase.SIREN
			seconds_left = maxf(90,config.siren_duration) if liquidator and ExpeditionManager.is_expedition_active else config.siren_duration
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
	var before: Dictionary = EconomyManager.get_all()
	if incident_resident_id != 0:
		resolve_incident("ignore")
	current_day += 1
	ExpeditionManager.community_ids()
	district.tick(current_day, ExpeditionManager.communities)
	ExpeditionManager.tick_communities(current_day)
	district_social.tick(current_day, ExpeditionManager.communities, district)
	seconds_left = 0.0
	if liquidator:
		day_started.emit(current_day)
		phase_changed.emit(current_phase,current_day)
		return
	EconomyManager.check_quota_day(current_day)
	for node: Node in get_tree().get_nodes_in_group("production_stations"):
		var station := node as ProductionStation
		if is_instance_valid(station):
			station.complete_shift()
	var residents: Array[ResidentController] = []
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident := node as ResidentController
		if is_instance_valid(resident) and not resident.is_queued_for_deletion() and not resident.on_expedition and resident.data != null and not resident.has_meta("guest_worker") and not FloorLayout.get_floor_of(resident) is ExpeditionSector:
			residents.append(resident)
	var shortage: bool = _consume_daily_upkeep(residents)
	var events: int = RESIDENT_INTERACTIONS.resolve_community(residents, shortage, current_day)
	day_started.emit(current_day)
	# Contextual incidents are now handled by BaseEventManager.
	var changes: PackedStringArray = []
	for resource: String in before:
		var difference: int = EconomyManager.get_amount(resource) - int(before[resource])
		if difference != 0:
			changes.append("%s %+d" % [EconomyManager.RESOURCE_NAMES[resource], difference])
	last_day_report = "День %d: %s. Событий между жильцами: %d." % [current_day, ", ".join(changes) if not changes.is_empty() else "без изменений запасов", events]
	day_journal.push_front(last_day_report)
	if day_journal.size() > 10:
		day_journal.pop_back()
	phase_changed.emit(current_phase, current_day)

func incident_resident() -> ResidentController:
	return instance_from_id(incident_resident_id) as ResidentController if is_instance_id_valid(incident_resident_id) else null

func _offer_incident(residents: Array[ResidentController]) -> void:
	if current_day < 3 or current_day % 3 != 0:
		return
	var person: ResidentController = null
	for resident: ResidentController in residents:
		if is_instance_valid(resident) and not resident.is_queued_for_deletion() and (person == null or resident.contamination - resident.sanity > person.contamination - person.sanity):
			person = resident
	if person != null:
		incident_resident_id = person.get_instance_id()
		EconomyManager.status_message.emit("Жилец слышит голоса за стеной. Решение на Доске нарядов.")

func resolve_incident(choice: String) -> bool:
	var person := incident_resident()
	if not is_instance_valid(person) or person.is_queued_for_deletion():
		incident_resident_id = 0
		return false
	match choice:
		"treat":
			if not EconomyManager.try_spend({"meds": 1}):
				return false
			person.apply_social_deltas(0, 8, -15)
			person.recent_social_events.push_front("Управдом помог после ночных голосов.")
		"isolate":
			person.apply_social_deltas(0, -10, -8)
			person.recent_social_events.push_front("Меня заперли после ночных голосов.")
		"ignore":
			person.apply_social_deltas(0, -5, 5)
			person.recent_social_events.push_front("Никто не поверил рассказу о голосах.")
		_:
			return false
	if person.recent_social_events.size() > 3:
		person.recent_social_events.pop_back()
	incident_resident_id = 0
	return true

func household_powered() -> bool:
	var floor := BaseEventManager.base_floor()
	return floor != null and floor.get_system_value("power") >= 50.0 and floor.get_system_value("pipes") >= 50.0 and district_social.household_powered(district)

func daily_fuel_cost() -> int:
	return 0 if household_powered() else config.daily_fuel_cost

func base_forecast() -> String:
	var food_needed: int = 0
	var food_produced: int = 0
	var queued: int = 0
	var planned: int = 0
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var person := node as ResidentController
		if person != null and not person.on_expedition and not person.is_queued_for_deletion() and not person.has_meta("guest_worker") and not FloorLayout.get_floor_of(person) is ExpeditionSector:
			food_needed += config.daily_food_per_resident
			if person.data != null and person.last_work_day != current_day and person.can_join_expedition() and person.data.work_specialty in ["farm", "workshop", "medbay", "technical", "accounting"]:
				planned += 1
	for node: Node in get_tree().get_nodes_in_group("production_stations"):
		var machine := node as ProductionStation
		if machine != null and machine.pending:
			queued += 1
			food_produced += int(machine.projected_output().get("food", 0))
	var missing: int = maxi(0, food_needed - EconomyManager.get_amount("food") - food_produced)
	var fuel_ok: bool = EconomyManager.get_amount("fuel") >= daily_fuel_cost()
	var until_quota: int = EconomyManager.quota_cycle_day - (current_day - 1) % EconomyManager.quota_cycle_day
	return "Следующий цикл: пайки %d (+%d от смен), топливо %d; в работе %d. Квота через %d дн.%s%s" % [food_needed, food_produced, daily_fuel_cost(), queued, until_quota, " | Дефицит пайков: %d" % missing if missing > 0 else "", "" if fuel_ok else " | Нет топлива на обогрев"] + (" | Ещё назначено: %d (при доступных местах и ресурсах)" % planned if planned > 0 else "")

func _consume_daily_upkeep(residents: Array[ResidentController]) -> bool:
	# При нехватке пайков сначала кормим самых голодных, а не оставляем всех голодать.
	BaseEventManager.order_rations(residents)
	var ration_cost: int = maxi(0, config.daily_food_per_resident)
	var fed_count: int = residents.size()
	if ration_cost > 0:
		fed_count = mini(residents.size(), floori(float(EconomyManager.get_amount("food")) / ration_cost))
		EconomyManager.try_spend({"food": fed_count * ration_cost})
	for i in range(residents.size()):
		var resident: ResidentController = residents[i]
		var decay: float = float(config.hunger_decay_per_day) * resident.data.hunger_decay_mult
		var resident_floor: BuildingFloor = FloorLayout.get_floor_of(resident)
		if resident_floor != null and resident_floor.has_housing():
			decay *= resident_floor.get_housing_hunger_mult()
		if i < fed_count:
			resident.apply_social_deltas(25 - roundi(decay), 0, 0)
		else:
			resident.apply_social_deltas(-roundi(decay), -config.starvation_sanity_penalty, 0)
	if not EconomyManager.try_spend({"fuel": daily_fuel_cost()}) or not district.home_system_available("heat"):
		for resident: ResidentController in residents:
			resident.apply_social_deltas(0, -config.cold_sanity_penalty, 0)
		EconomyManager.status_message.emit("На этаже нет топлива для обогрева.")
	EconomyManager.status_message.emit("День %d: пайки получили %d из %d жильцов." % [current_day, fed_count, residents.size()])
	if fed_count < residents.size() and BaseEventManager.ration_policy != "need":
		BaseEventManager.resident_trust = maxi(0, BaseEventManager.resident_trust - 1)
	return fed_count < residents.size()

func _process_samosbor_voices() -> void:
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident == null:
			continue
		if resident.sanity <= 25 or (has_flag("anya_bereaved") and resident.data != null and resident.data.default_dialogue_id == "anya_intro"):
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
	reset_run()
	get_tree().change_scene_to_file("res://scenes/role_menu.tscn")

func reset_run() -> void:
	ExpeditionManager.abort_expedition()
	ExpeditionManager.reset_floor_memory()
	Armory.reset()
	combat_rng.randomize()
	combat_profile_enabled = false
	district.reset()
	district_social.reset()
	BaseEventManager.reset_run()
	current_day = 1
	last_day_report = ""
	day_journal.clear()
	incident_resident_id = 0
	current_phase = Phase.DAY
	seconds_left = 0.0
	is_game_over = false
	kill_count = 0
	flags.clear()
	generate_new_floor_id()
	get_tree().paused = false
	liquidator = false
	service_post = null

func is_samosbor_active() -> bool:
	return current_phase == Phase.SAMOSBOR

func get_phase_name() -> String:
	match current_phase:
		Phase.SIREN:
			return "СИРЕНА"
		Phase.SAMOSBOR:
			return "САМОСБОР"
	return "ДЕЖУРСТВО" if liquidator else "ДЕНЬ"
