extends Node

signal expedition_started(sector_name: String)
signal expedition_ended
signal squad_dismissed
signal cargo_changed

const COMMUNITY_LABOR := preload("res://scripts/expedition/community_labor.gd")
const COMMUNITY_WORLD := preload("res://scripts/expedition/community_world.gd")
const FLOOR_PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
const BACKPACK := preload("res://scripts/expedition/backpack_catalog.gd")
const BACKPACK_DROP := preload("res://scripts/interactables/backpack_drop.gd")
const CONFIG_PATH := "res://data/default_expedition_config.tres"
const BUILDING_CONFIG_PATH := "res://data/default_building_config.tres"
const PLAYER_SCENE_PATH := "res://scenes/player.tscn"

var config: ExpeditionConfig
var active_sector: ExpeditionSector = null
var squad_manager: SquadManager = null
var is_expedition_active: bool = false
var current_profile: String = ""
var current_biome: String = "DEFAULT"
var current_destination: String = ""
var last_destination: String = ""
var threat_level: int = 0
var field_pressure: int = 0
var cargo_capacity: int = 18
var floor_memories: Dictionary = {}
var material_cache_cleanup_stats: Dictionary = {}
var community_world := COMMUNITY_WORLD.new()
var community_labor := COMMUNITY_LABOR.new()
var communities: Dictionary:
	get: return community_world.communities
var faction_relations: Dictionary = {}
var discovered_floors: Array[String] = []
var _memory_base: String = ""
var _rescue_load: int = 0
var raid_trade_count: int = 0

var _spawned_mates: Array[PlayerController] = []
var _raid_origins: Dictionary = {}
var last_raid_report := ""
var _carried_modules: Array[String] = []
var carried_supplies: Dictionary = {}
var pocket_load := 0
var furniture_stock: Array[Dictionary] = []
var _return_position: Vector3 = Vector3.ZERO
var _warden: PlayerController
var _return_parent: Node = null
var _building_manager: BuildingManager = null
var _camera_rig: IsoCameraRig = null
var _last_synced_phase: int = -1
var _transitioning_raid := false


func _ready() -> void:
	add_child(preload("res://scripts/building/home_furnishing.gd").new())
	config = load(CONFIG_PATH) as ExpeditionConfig
	assert(config != null, "Не найден ExpeditionConfig: " + CONFIG_PATH)
	GameManager.phase_changed.connect(_on_phase_changed)
	GameManager.noise_made.connect(_on_field_noise)

func _process(_delta: float) -> void:
	if not is_expedition_active:
		_last_synced_phase = -1
		return
	if int(GameManager.current_phase) == _last_synced_phase:
		return
	_last_synced_phase = int(GameManager.current_phase)
	sync_threat_phase()

func sync_threat_phase() -> void:
	match GameManager.current_phase:
		GameManager.Phase.SIREN:
			threat_level = 1
		GameManager.Phase.SAMOSBOR:
			threat_level = 2
		_:
			threat_level = 0

func reset_floor_memory() -> void:
	last_raid_report = ""
	furniture_stock.clear()
	floor_memories.clear()
	community_world.reset()
	faction_relations.clear()
	discovered_floors.clear()
	_memory_base = GameManager.current_floor_id

func _ensure_floor_memory() -> void:
	if _memory_base != GameManager.current_floor_id:
		reset_floor_memory()

func get_floor_state(number: String) -> Dictionary:
	_ensure_floor_memory()
	if number.is_empty():
		return {}
	if not floor_memories.has(number):
		floor_memories[number] = {"floor_number": number, "visits": 0, "used": {}, "rescued": {}, "trust": {}, "last_day": 0, "remaining": -1}
	return floor_memories[number]

func community_ids() -> Array:
	get_floor_destinations()
	return communities.keys()

func get_community(id: String) -> Dictionary:
	get_floor_destinations()
	return communities.get(id, {})

func get_floor_communities(number: String) -> Array[Dictionary]:
	get_floor_destinations()
	return community_world.for_floor(number)

func adjust_community_trust(id: String, delta: int) -> void:
	community_world.adjust_trust(id, delta)

func add_discovered_floor(number: String) -> bool:
	if not number.is_valid_int() or int(number) < 10000 or int(number) > 99999:
		return false
	for dest: Dictionary in get_floor_destinations():
		if str(dest.floor_number) == number:
			return false
	discovered_floors.append(number)
	return true

func tick_communities(day: int) -> void:
	community_ids()
	community_world.tick(day, _claim_community_loot)
	community_labor.tick(day)

func get_labor_offers(id: String) -> Array[Dictionary]:
	var c := get_community(id)
	return community_labor.offers(c) if not c.is_empty() else []

func hire_worker(id: String, person_id: String, direction: String, duration: int, payment: String = "resource") -> bool:
	return community_labor.sign(id, person_id, direction, duration, payment)

func _claim_community_loot(c: Dictionary) -> Dictionary:
	var home_number := str(c.floor_number)
	var result := _claim_on_number(c, home_number)
	if not result.is_empty():
		return result
	# After exhausting their own local cache, neighbors use the same known
	# ordinary numbered floors the player can visit, not a separate loot pool.
	for dest: Dictionary in get_floor_destinations():
		var number := str(dest.floor_number)
		if number == home_number or dest.get("marked", false) or dest.get("has_service", false) or get_floor_state(number).has("network_site"):
			continue
		result = _claim_on_number(c, number)
		if not result.is_empty():
			return result
	return {}

func _claim_on_number(c: Dictionary, number: String) -> Dictionary:
	if is_expedition_active and current_destination == number:
		return {}
	var memory := get_floor_state(number)
	var manifest: Dictionary = memory.get("crate_manifest", {})
	var prior := str(memory.get("neighbor_last_claimant", ""))
	if not prior.is_empty() and prior != str(c.id):
		c["contested_with"] = prior
		c["last_contested_day"] = GameManager.current_day
	for key: String in manifest:
		if not BaseEventManager._looted_floor_containers.has(key):
			BaseEventManager._looted_floor_containers[key] = true
			memory["neighbor_taken"] = int(memory.get("neighbor_taken", 0)) + 1
			if int(memory.get("remaining", -1)) > 0:
				memory.remaining -= 1
			memory["neighbor_last_claimant"] = c.id
			c["last_raid_floor"] = number
			return manifest[key].duplicate()
	# The first common module crate is guaranteed by the existing generator.
	if manifest.is_empty() and not bool(memory.get("neighbor_first_claim", false)):
		memory["neighbor_first_claim"] = true
		memory["neighbor_taken"] = 1
		memory["neighbor_last_claimant"] = c.id
		c["last_raid_floor"] = number
		return config.loot_common.duplicate()
	return {}

func _register_floor_crates(sector: ExpeditionSector, memory: Dictionary) -> void:
	if current_destination.is_empty() or current_destination == "secret":
		return
	var manifest := {}
	var claim_pending: bool = bool(memory.get("neighbor_first_claim", false)) and not bool(memory.get("neighbor_first_materialized", false))
	for node in sector.find_children("*", "LootContainer", true, false):
		var crate := node as LootContainer
		if crate == null:
			continue
		var key: String = BaseEventManager._container_key(crate)
		manifest[key] = crate.loot_items.duplicate()
		if claim_pending and not str(crate.base_module_id).is_empty():
			BaseEventManager._looted_floor_containers[key] = true
			crate.is_looted = true
			memory["neighbor_first_materialized"] = true
			claim_pending = false
	memory["crate_manifest"] = manifest

func has_loot_at(number: String) -> bool:
	for gun in Armory.guns.values():
		if gun.lost==number and number!="": return true
	var state := get_floor_state(number)
	return not state.get("plans",{}).is_empty() or int(state.get("remaining", -1)) != 0

func _discover_next_number() -> void:
	var used: Array[String] = []
	for d: Dictionary in get_floor_destinations():
		used.append(str(d.floor_number))
	var base := int(GameManager.current_floor_id)
	for offset in range(13, 500):
		var num := str(10000 + posmod(base - 10000 + offset, 90000))
		if not used.has(num):
			discovered_floors.append(num)
			return

func get_floor_destinations() -> Array[Dictionary]:
	_ensure_floor_memory()
	var base_number: int = int(GameManager.current_floor_id)
	var rng := RandomNumberGenerator.new()
	rng.seed = base_number
	var offsets: Array[int] = [-rng.randi_range(1, 4), rng.randi_range(1, 4), -rng.randi_range(5, 12), rng.randi_range(5, 12)]
	var marked_index: int = rng.randi_range(2, 3)
	var marked_number := str(10000 + posmod(base_number - 10000 + offsets[marked_index], 90000))
	var has_bath := FLOOR_PROFILE.biome_for(marked_number,true)=="BETONVOROT_BIOME"
	var destinations: Array[Dictionary] = []
	for i: int in range(offsets.size()):
		var floor_number: String = str(10000 + posmod(base_number - 10000 + offsets[i], 90000))
		var marked: bool = i == marked_index
		community_world.ensure_floor(floor_number, i, marked)
		var profile_id: String = "deep" if marked else "shallow"
		var destination_biome := FLOOR_PROFILE.biome_for(floor_number, true) if marked else str(FLOOR_PROFILE.ORDINARY[posmod(base_number + i, FLOOR_PROFILE.ORDINARY.size())])
		var title: String = "Этаж №" + floor_number
		if i>=2 and not marked and not has_bath:
			destination_biome = "BETONVOROT_BIOME"
			title += " — Бетонворот · Купальня"
		if i in [0, 1]:
			var known := community_world.for_floor(floor_number)
			if not known.is_empty():
				title += " · " + str(known[0].title)
		if i == 0:
			title += " · насосная Т-04"
		var archive := (i>=2 and not marked) if has_bath else marked
		if marked:
			title += " — " + str(FLOOR_PROFILE.TITLES[destination_biome])
			if has_bath:
				title += " · Купальня"
		if archive:
			title += " · Архив ЖЭК-0"
		destinations.append({
			"id": floor_number,
			"floor_number": floor_number,
			"has_service": i == 0,
			"has_archive": archive,
			"profile_id": profile_id,
			"biome_id": destination_biome,
			"title": title,
			"cost": _effective_cost(_get_profile(profile_id)),
			"marked": marked,
		})
	for i: int in range(discovered_floors.size()):
		var number: String = discovered_floors[i]
		var network_site: String = str(get_floor_state(number).get("network_site", ""))
		var special: bool = network_site.is_empty() and (i + 1) % 4 == 0
		var biome := FLOOR_PROFILE.biome_for(number, special) if network_site.is_empty() else "INDUSTRIAL"
		var profile := "deep" if special else "shallow"
		var title := "Этаж №" + number
		if special:
			title += " — " + str(FLOOR_PROFILE.TITLES[biome])
		if not network_site.is_empty() and GameManager.get("district") != null:
			title += " · " + str(GameManager.get("district").site_title(network_site))
		destinations.append({"id": number, "floor_number": number, "profile_id": profile, "biome_id": biome, "title": title, "cost": _effective_cost(_get_profile(profile)), "marked": special})
	destinations.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.floor_number) < int(b.floor_number))
	return destinations

func start_destination(floor_number: String, squad_roster: Array[ResidentData] = [], include_warden: bool = true, auto_fill_roster: bool = true) -> bool:
	for destination: Dictionary in get_floor_destinations():
		if destination.floor_number == floor_number:
			get_floor_state(floor_number)["has_service"] = destination.get("has_service", false)
			get_floor_state(floor_number)["has_archive"] = destination.get("has_archive",false)
			return start_expedition(destination.profile_id, destination.biome_id, squad_roster, include_warden, floor_number, destination.title, auto_fill_roster)
	EconomyManager.status_message.emit("Этаж не найден в списке доступных остановок.")
	return false

func _effective_cost(profile: Dictionary) -> Dictionary:
	var cost: Dictionary = profile.get("cost", {}).duplicate()
	if cost.has("fuel") and _has_lifter_on_base():
		cost["fuel"] = maxi(1, int(cost["fuel"]) - 1)
	return cost

func get_secret_profile() -> Dictionary:
	return {
		"id": "secret",
		"title": "Секретный сектор",
		"subtitle": "Вентиляция, нетронутые комнаты. Ценный лут, высокий фон",
		"cost": {},
		"danger": config.secret_danger,
		"background": config.secret_background,
		"rooms_min": config.secret_min_rooms,
		"rooms_max": config.secret_max_rooms,
	}

func start_expedition(profile_id: String, biome_id: String = "DEFAULT", squad_roster: Array[ResidentData] = [], include_warden: bool = true, destination_number: String = "", destination_title: String = "", auto_fill_roster: bool = true, seed_override: int = 0) -> bool:
	if profile_id == "secret": return false
	if GameManager.liquidator:
		include_warden = true
		auto_fill_roster = false
		if squad_roster.size()>2: return false
		for member in squad_roster:
			if squad_roster.count(member)!=1 or not GameManager.service_post.crew().any(func(r): return r.data==member and r.can_join_expedition()):
				EconomyManager.status_message.emit("Состав изменился. Выберите бойцов заново.")
				return false
	if GameManager.current_phase != GameManager.Phase.DAY:
		EconomyManager.status_message.emit("Дождитесь отбоя тревоги.")
		return false
	if is_expedition_active or _transitioning_raid:
		EconomyManager.status_message.emit("Вы уже в вылазке. Эвакуация — через точку входа.")
		return false
	var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	_building_manager = _find_building_manager()
	_camera_rig = get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if player == null or _building_manager == null or _camera_rig == null:
		push_warning("ExpeditionManager: не найдены игрок / BuildingManager / IsoCameraRig.")
		return false
	if profile_id == "patrol":
		var floor: BuildingFloor = _building_manager._floors[0] if not _building_manager._floors.is_empty() else null
		if floor != null and not floor.can_start_wing_patrol():
			EconomyManager.status_message.emit("Обход закрыт: авария или эвакуация крыла.")
			return false
	var profile: Dictionary = {"title": "Обход крыла"} if profile_id == "patrol" else _get_profile(profile_id)
	if profile.is_empty():
		return false
	var available: Array[ResidentData] = []
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident := node as ResidentController
		if is_instance_valid(resident) and resident.data != null and resident.can_join_expedition() and not bool(resident.get_meta("guest_worker", false)) and resident.data.roster_category == "base":
			if not available.has(resident.data):
				available.append(resident.data)
	var roster: Array[ResidentData] = squad_roster.duplicate()
	if auto_fill_roster and roster.is_empty():
		for data: ResidentData in available:
			if roster.size() >= (2 if include_warden else 3):
				break
			roster.append(data)
	else:
		for data: ResidentData in roster:
			if data == null or not available.has(data) or roster.count(data) > 1:
				EconomyManager.status_message.emit("Выбранный жилец недоступен: %s. Измени состав отряда." % (data.resident_name if data != null else "нет данных"))
				return false
	var squad_count: int = roster.size() + (1 if include_warden else 0)
	if squad_count < 1 or squad_count > 3:
		EconomyManager.status_message.emit("Нет доступного состава вылазки (1–3 участника).")
		return false

	# Fuel/resource signals can invoke other handlers synchronously.
	_transitioning_raid = true
	var cost: Dictionary = _effective_cost(profile)
	if not cost.is_empty() and not EconomyManager.try_spend(cost):
		_transitioning_raid = false
		EconomyManager.status_message.emit("Не хватает ресурсов: %s" % EconomyManager.format_bundle(cost))
		return false

	_warden = player
	_return_position = player.global_position
	_return_parent = player.get_parent()

	current_destination = destination_number if not destination_number.is_empty() else ("secret" if profile_id == "secret" else "")
	cargo_capacity = capacity_for(squad_count)
	_rescue_load = 0
	raid_trade_count = 0
	field_pressure = 0
	if profile_id == "patrol":
		is_expedition_active = true
		current_profile = profile_id
		_setup_expedition_squad(_return_parent, player, roster, include_warden, _return_position, _return_position)
		expedition_started.emit("Обход крыла")
		_transitioning_raid = false
		return true
	var memory := get_floor_state(current_destination)
	var floor_seed: int = int(destination_number) if not destination_number.is_empty() else (int(GameManager.current_floor_id) + 90001 if profile_id == "secret" else 0)
	if seed_override != 0:
		floor_seed = seed_override
	if not current_destination.is_empty():
		memory["visits"] = int(memory.get("visits", 0)) + 1
		memory["changed_today"] = int(memory.get("last_day", 0)) > 0 and int(memory.last_day) != GameManager.current_day and posmod(floor_seed + GameManager.current_day, 3) == 0
		if bool(memory.changed_today):
			memory["change_day"] = GameManager.current_day
		memory["last_day"] = GameManager.current_day
	var display_title: String = destination_title if not destination_title.is_empty() else str(profile.get("title", "Сектор"))

	var sector := ExpeditionSector.new()
	sector.building_config = load(BUILDING_CONFIG_PATH) as BuildingConfig
	sector.systems_enabled = false
	_building_manager.add_child(sector)
	sector.global_position = config.sector_offset
	sector.floor_memory = memory
	sector.build(profile_id, config, biome_id, floor_seed)
	_register_floor_crates(sector, memory)
	if not destination_number.is_empty():
		sector.floor_display_name = display_title
	sector.global_position = config.sector_offset
	_building_manager.register_expedition_sector(sector)

	active_sector = sector
	is_expedition_active = true
	current_profile = profile_id
	current_biome = biome_id
	threat_level = 0

	player.is_input_locked = true
	player.velocity = Vector3.ZERO
	_teleport_squad_after_physics_ready(sector, player, roster, include_warden)

	expedition_started.emit(display_title)
	EconomyManager.status_message.emit(display_title if GameManager.liquidator else "Вылазка: %s. Возвращайтесь к лифту, когда будете готовы." % display_title)
	AudioManager.play_sfx("lift_travel",-4.0)
	_transitioning_raid = false
	return true

func _facility_bonus(kind: String, base: int, improved: int) -> int:
	var bonus := 0
	for slot: ApartmentSlot in get_tree().get_nodes_in_group("convertible_rooms"):
		if slot.built_type == kind and slot.room_is_safe():
			bonus = maxi(bonus,improved if slot.upgrade_level > 0 else base)
	return bonus

func capacity_for(count: int) -> int:
	return 18 + 12 * (count - 1) + _facility_bonus("packing",4,7) if count > 0 else 0

func evacuate() -> void:
	if not is_expedition_active or _transitioning_raid:
		return
	if GameManager.is_samosbor_active():
		EconomyManager.status_message.emit("Лифт заблокирован до окончания Самосбора.")
		return
	_transitioning_raid = true
	var player := _warden
	if is_instance_valid(active_sector):
		_store_furniture(true)
		active_sector.service.leave_floor(true)
		for fallen in stranded_wounded(): Armory.lose(fallen)
		_recover_downed_at_elevator()
		var wash := _facility_bonus("washdown",10,18)
		if wash > 0 and is_instance_valid(squad_manager):
			for member in squad_manager.members:
				if is_instance_valid(member) and member.current_hp > 0:
					member.cleanse_contamination(wash)
	_restore_sector_recruits_to_base()
	if GameManager.liquidator and not GameManager.is_game_over:
		GameManager.service_post.orders.finish(GameManager.service_post)
	if player != null and _return_parent != null:
		if player.get_parent() != _return_parent:
			player.reparent(_return_parent)
		player.global_position = _return_position
		player.velocity = Vector3.ZERO
	if _camera_rig != null and _camera_rig.is_travelling():
		_camera_rig.return_from_travel()
	EconomyManager.add_bundle(carried_supplies)
	if raid_trade_count > 0:
		BaseEventManager.neighbor_trust = mini(100, BaseEventManager.neighbor_trust + raid_trade_count * 2)
		BaseEventManager.changed.emit()
	for module_id: String in _carried_modules:
		EconomyManager.add_module(module_id)
	last_destination = current_destination
	if not current_destination.is_empty() and current_destination != "secret" and is_instance_valid(active_sector):
		var memory := get_floor_state(current_destination)
		var remaining := active_sector.remaining_crates()
		if remaining == 0 and int(memory.get("remaining", -1)) != 0:
			_discover_next_number()
		memory["remaining"] = remaining
	var patrol := current_profile == "patrol"
	Armory.finish(true)
	_cleanup()
	if not patrol:
		expedition_ended.emit()
		AudioManager.play_sfx("lift_arrival",-4.0)
	_transitioning_raid = false
	if GameManager.liquidator:
		EconomyManager.status_message.emit("Вы на посту · [J] Передать рапорт" if GameManager.service_post.inspected else "Вы на посту · [J] Журнал службы")
		return
	EconomyManager.status_message.emit("Эвакуация завершена. Вы в жилом блоке." if furniture_stock.is_empty() else "Мебель на складе · [J] Расставить в свободной комнате")


func adjust_raid_sanity(amount: int) -> void:
	for origin in _raid_origins.values():
		if is_instance_valid(origin):
			origin.apply_social_deltas(0,amount,0)

func _store_furniture(delivered: bool) -> void:
	for item in get_tree().get_nodes_in_group("household_items"):
		if active_sector.is_ancestor_of(item):
			item.depart(active_sector, delivered)
	pocket_load = 0

func abort_expedition() -> void:
	if not is_expedition_active or _transitioning_raid: return
	_transitioning_raid = true
	Armory.finish(false)
	if _camera_rig != null and _camera_rig.is_travelling():
		_camera_rig.return_from_travel()
	if is_instance_valid(active_sector):
		_store_furniture(false)
		active_sector.service.leave_floor(false)
	_cleanup()
	BaseEventManager.discard_raid_cargo()
	_transitioning_raid = false


func cargo_weight(bundle: Dictionary) -> int:
	var weight := 0
	for key: String in bundle:
		if key not in ["ammo", "meds"]:
			weight += int(bundle[key]) * (2 if key == "fuel" else 1)
	return weight

func carried_weight() -> int:
	var requests := 0
	for count: int in BaseEventManager.carried_items.values():
		requests += count
	return Armory.recovery_weight() + cargo_weight(carried_supplies) + _carried_modules.size() * 5 + requests + _rescue_load + pocket_load

func backpack_entries() -> Array[Dictionary]:
	var entries := BACKPACK.entries(carried_supplies, _carried_modules, BaseEventManager.carried_items, _rescue_load, pocket_load)
	for entry in Armory.recovered.values(): entries.append(entry)
	return entries

func drop_backpack_item(kind: String, id: String, actor: PlayerController) -> bool:
	if not is_expedition_active or not is_instance_valid(active_sector) or not is_instance_valid(actor) or not active_sector.is_ancestor_of(actor) or not is_instance_valid(squad_manager) or actor != squad_manager.get_active_leader() or actor.current_hp <= 0:
		return false
	var item: Dictionary = {}
	for entry: Dictionary in backpack_entries():
		if entry.kind == kind and entry.id == id:
			item = entry
			break
	if item.is_empty() or kind == "reserved":
		return false
	match kind:
		"resource":
			carried_supplies[id] -= 1
			if carried_supplies[id] <= 0:
				carried_supplies.erase(id)
		"module":
			_carried_modules.erase(id)
		"weapon": Armory.recovered.erase(int(id))
		"request":
			BaseEventManager.carried_items[id] -= 1
			if BaseEventManager.carried_items[id] <= 0:
				BaseEventManager.carried_items.erase(id)
			BaseEventManager.changed.emit()
		_:
			return false
	var cache := BACKPACK_DROP.new()
	cache.item = item
	active_sector.add_child(cache)
	cache.global_position = actor.global_position
	if kind=="weapon": Armory.guns[int(id)].location = active_sector.to_local(cache.global_position)
	if kind=="request" and id.begins_with("bp_"):
		active_sector.floor_memory.get_or_add("plans",{})[id] = active_sector.to_local(cache.global_position)
	AudioManager.play_at("drop", actor.global_position, -9.0, 12.0)
	cargo_changed.emit()
	return true

func can_take_cargo(bundle: Dictionary, module_id: String = "", request_id: String = "", extra: int = 0) -> bool:
	if not is_expedition_active:
		return true
	return carried_weight() + cargo_weight(bundle) + (5 if not module_id.is_empty() else 0) + (1 if not request_id.is_empty() else 0) + extra <= cargo_capacity

func field_has_resources(cost: Dictionary) -> bool:
	for key: String in cost:
		if int(carried_supplies.get(key, 0)) < int(cost[key]):
			return false
	return true

func spend_field_resources(cost: Dictionary) -> bool:
	if not field_has_resources(cost):
		return false
	for key: String in cost:
		carried_supplies[key] = int(carried_supplies.get(key, 0)) - int(cost[key])
		if carried_supplies[key] <= 0:
			carried_supplies.erase(key)
	cargo_changed.emit()
	return true

func collect_supplies(bundle: Dictionary) -> bool:
	if not is_expedition_active:
		EconomyManager.add_bundle(bundle)
		return true
	if not can_take_cargo(bundle):
		return false
	for key: String in bundle:
		# Ammunition and chemistry are field consumables; bulk resources go to base only at evacuation.
		if key in ["ammo", "meds"]:
			EconomyManager.add_resource(key, int(bundle[key]))
		else:
			carried_supplies[key] = int(carried_supplies.get(key, 0)) + int(bundle[key])
	cargo_changed.emit()
	return true

func collect_base_module(module_id: String) -> bool:
	if is_expedition_active:
		if not can_take_cargo({}, module_id):
			return false
		_carried_modules.append(module_id)
		cargo_changed.emit()
	else:
		EconomyManager.add_module(module_id)
	return true

func _on_field_noise(world_pos: Vector3, _radius: float) -> void:
	if not is_expedition_active or not is_instance_valid(active_sector):
		return
	if world_pos.distance_to(active_sector.global_position) > 900.0:
		return
	var before := field_pressure
	field_pressure = mini(6, field_pressure + (2 if current_biome == "LIFT_SHAFT_BIOME" else 1))
	if (before < 3 and field_pressure >= 3) or (before < 6 and field_pressure >= 6):
		var spawned: int = active_sector.spawn_threat_wave(1, world_pos)
		if spawned > 0:
			EconomyManager.status_message.emit("Шум привлёк что-то из соседней секции.")
	cargo_changed.emit()

func accept_recruit(resident: ResidentController) -> bool:
	if not is_expedition_active or not is_instance_valid(resident) or not bool(resident.get_meta("recruitable", false)):
		return false
	if bool(resident.get_meta("recruit_accepted", false)):
		return true
	var party: Array[ResidentController] = [resident]
	var group_id: String = str(resident.get_meta("recruit_group", ""))
	for child in active_sector.get_children():
		var other := child as ResidentController
		if other != null and other != resident and not group_id.is_empty() and str(other.get_meta("recruit_group", "")) == group_id:
			party.append(other)
	var needed := 5 * party.size()
	if not can_take_cargo({}, "", "", needed):
		EconomyManager.status_message.emit("Нет места для сопровождения. Нужен свободный грузовой резерв.")
		return false
	_rescue_load += needed
	for person: ResidentController in party:
		person.set_meta("recruit_accepted", true)
		if person.interactable != null:
			person.interactable._notify_prompt_updated()
	cargo_changed.emit()
	EconomyManager.status_message.emit("Выжившие идут за отрядом. Доведите их до лифта.")
	return true

func _cleanup() -> void:
	if is_instance_valid(squad_manager):
		for cargo in get_tree().get_nodes_in_group("heavy_cargo"):
			for person in squad_manager.members:
				cargo.drop_if_carrier(person)
	_carried_modules.clear()
	carried_supplies.clear()
	pocket_load = 0
	_rescue_load = 0
	field_pressure = 0
	var lost: Array[String] = []
	var wounded: Array[String] = []
	var posts: Array[String] = []
	for mate_id: int in _raid_origins:
		var origin: ResidentController = _raid_origins[mate_id]
		if not is_instance_valid(origin):
			continue
		if origin.data != null and origin.data.work_specialty != "none" and origin.last_work_day != GameManager.current_day:
			var role := BaseEventManager.role_name(origin.data.work_specialty)
			if not posts.has(role): posts.append(role)
		var mate := instance_from_id(mate_id) as PlayerController if is_instance_id_valid(mate_id) else null
		if not is_instance_valid(mate) or mate.is_queued_for_deletion():
			lost.append(origin.data.resident_name)
			if GameManager.liquidator and current_destination!="":
				var record := get_floor_state(current_destination)
				record.lost_team = str(record.get("lost_team",""))+" "+origin.data.resident_name
			var slot := origin.get_parent() as ApartmentSlot
			if slot != null:
				var memory := Label3D.new()
				memory.text = "Пустое место: " + origin.data.resident_name
				memory.position = origin.position + Vector3.UP * 1.35
				memory.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				memory.font_size = 22
				memory.pixel_size = 0.008
				memory.visibility_range_end = 6
				slot.add_child(memory)
			origin.queue_free()
		else:
			origin.set_on_expedition(false)
			origin.contamination = mini(100, origin.contamination + mate.contamination)
			if mate.current_hp < mate.weapon_config.max_hp:
				wounded.append(origin.data.resident_name)
				origin.fatigue = mini(100, origin.fatigue + (45 if mate.current_hp == 0 else 15))
	last_raid_report = "Ранены: %s. Потери: %s." % [", ".join(wounded) if wounded else "нет", ", ".join(lost) if lost else "нет"]
	if not lost.is_empty() or not wounded.is_empty():
		GameManager.day_journal.push_front(last_raid_report)
		if GameManager.day_journal.size() > 10:
			GameManager.day_journal.pop_back()
		EconomyManager.status_message.emit.call_deferred(last_raid_report)
	BaseEventManager.record_party_return(lost, wounded, posts)
	_raid_origins.clear()
	for mate: PlayerController in _spawned_mates:
		if is_instance_valid(mate):
			mate.clear_raid_combat_state()
			mate.remove_from_group("player")
			mate.remove_from_group("squad_members")
			mate.queue_free()
	_spawned_mates.clear()
	if is_instance_valid(squad_manager):
		squad_manager.queue_free()
	squad_manager = null

	var player := _warden
	_warden = null
	if is_instance_valid(player):
		# An abort may retire the sector while the warden is still its child.
		if is_instance_valid(active_sector) and is_instance_valid(_return_parent) and active_sector.is_ancestor_of(player):
			player.reparent(_return_parent)
			player.global_position = _return_position
			player.velocity = Vector3.ZERO
		player.clear_raid_combat_state()
		if not player.is_in_group("player"):
			player.add_to_group("player")
		player.remove_from_group("squad_members")
		var ai: SquadMateAI = player.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai != null:
			ai.queue_free()
		player.is_input_locked = player._is_dead
		player.is_carrying_heavy = false
		player.slow_mult = 1.0
		player.set_meta("field_hazard_count", 0)
		if _camera_rig != null:
			_camera_rig.target = player

	if active_sector != null and is_instance_valid(active_sector):
		if _building_manager != null:
			_building_manager.unregister_expedition_sector(active_sector)
		var retired_sector_id := active_sector.get_instance_id()
		active_sector.queue_free()
		_prune_material_cache_after_sector_free(retired_sector_id)
	active_sector = null
	is_expedition_active = false
	current_profile = ""
	current_biome = "DEFAULT"
	current_destination = ""
	threat_level = 0
	_return_parent = null
	squad_dismissed.emit()

# queue_free releases the actual tree at end of frame. Wait for its ID to
# disappear before removing only cache entries proven unreachable.
func _prune_material_cache_after_sector_free(sector_id: int) -> void:
	if "--retain-raid-material-cache" in OS.get_cmdline_user_args():
		return
	for i in 4:
		await get_tree().process_frame
		if not is_instance_id_valid(sector_id):
			var started := Time.get_ticks_usec()
			material_cache_cleanup_stats = {
				"skin": ActorVisual.prune_stale_skin_materials(),
				"walls": preload("res://scripts/building/base_surface.gd").prune_unused_wall_materials(),
				"usec": Time.get_ticks_usec()-started
			}
			return

func _setup_expedition_squad(sector: Node, warden_body: PlayerController, roster: Array[ResidentData], include_warden: bool, entry_pos: Vector3, exit_pos: Vector3) -> void:
	if not include_warden:
		warden_body.is_input_locked = true
		warden_body.remove_from_group("player")
	var squad_bodies: Array[PlayerController] = []
	if include_warden and warden_body != null:
		squad_bodies.append(warden_body)
	var offsets: Array[Vector3] = [Vector3(-1.8, 0.0, 1.5), Vector3(1.8, 0.0, 1.5), Vector3(0.0, 0.0, -1.5)]

	var player_packed: PackedScene = load(PLAYER_SCENE_PATH) as PackedScene
	var mate_limit: int = 2 if include_warden else 3
	for i: int in range(mini(mate_limit, roster.size())):
		var mate: PlayerController = player_packed.instantiate() as PlayerController
		mate.camera_rig = _camera_rig
		mate.resident_data = roster[i]
		sector.add_child(mate)
		mate.global_position = entry_pos + offsets[i]
		squad_bodies.append(mate)
		_spawned_mates.append(mate)
		for node: Node in get_tree().get_nodes_in_group("residents"):
			var origin := node as ResidentController
			if is_instance_valid(origin) and origin.data == mate.resident_data:
				origin.set_on_expedition(true)
				_raid_origins[mate.get_instance_id()] = origin
				break

	for member in squad_bodies: Armory.deploy(member)
	for a: PlayerController in squad_bodies:
		for b: PlayerController in squad_bodies:
			if a != b:
				a.add_collision_exception_with(b)

	squad_manager = SquadManager.new()
	squad_manager.name = "SquadManager"
	sector.add_child(squad_manager)
	squad_manager.setup_squad(squad_bodies, _camera_rig, exit_pos)

func _on_phase_changed(phase: int, _day: int) -> void:
	if not is_expedition_active or active_sector == null:
		return
	if phase == GameManager.Phase.SIREN:
		threat_level = 1
		var siren_spawned: int = active_sector.spawn_threat_wave(config.siren_extra_enemies)
		EconomyManager.status_message.emit("СИРЕНА! Сектор просыпается: +%d Одержимых. Укройтесь в ГЗ-01 у лифта!" % siren_spawned)
	elif phase == GameManager.Phase.SAMOSBOR:
		threat_level = 2
		EconomyManager.status_message.emit("Самосбор. Оставайтесь за закрытой гермодверью.")
		active_sector.resolve_samosbor()

func _get_profile(profile_id: String) -> Dictionary:
	match profile_id:
		"secret":
			return get_secret_profile()
		"shallow":
			return {"title": "Сектор", "cost": {"fuel": config.shallow_fuel_cost}}
		"deep":
			return {"title": "Сектор", "cost": {"fuel": config.deep_fuel_cost}}
	return {}

func _find_building_manager() -> BuildingManager:
	var current: Node = get_tree().current_scene
	if current == null:
		return null
	return _find_building_manager_recursive(current)

func _find_building_manager_recursive(node: Node) -> BuildingManager:
	if node is BuildingManager:
		return node as BuildingManager
	for child: Node in node.get_children():
		var found: BuildingManager = _find_building_manager_recursive(child)
		if found != null:
			return found
	return null

func _teleport_squad_after_physics_ready(sector: ExpeditionSector, player: PlayerController, squad_roster: Array[ResidentData], include_warden: bool) -> void:
	if not is_instance_valid(sector) or not is_instance_valid(player):
		return
	if include_warden:
		player.reparent(sector)
		player.global_position = sector.get_entry_position() + Vector3(0.0, 0.25, 0.0)
		player.velocity = Vector3.ZERO
	player.is_input_locked = false
	if _camera_rig != null:
		_camera_rig.travel_to_floor(sector.floor_index)
	_setup_expedition_squad(sector, player, squad_roster, include_warden, sector.get_entry_position(), sector.get_exit_position())

func _restore_sector_recruits_to_base() -> void:
	if active_sector == null or _return_parent == null:
		return
	var index: int = 0
	for node: Node in active_sector.get_children():
		var resident: ResidentController = node as ResidentController
		if resident == null or resident.data == null:
			continue
		if resident.has_meta("service_follower"): continue
		if not bool(resident.get_meta("recruitable", false)) or not bool(resident.get_meta("recruit_accepted", false)):
			continue
		if resident.global_position.distance_to(active_sector.get_exit_position()) > 7.0:
			continue
		var memory := get_floor_state(current_destination)
		if not current_destination.is_empty():
			memory.rescued[str(resident.get_meta("recruit_id", resident.data.resident_name))] = true
		var community_id := str(resident.get_meta("community_id", ""))
		if not community_id.is_empty():
			var c := get_community(community_id)
			for person: Dictionary in c.get("people", []):
				if person.id == resident.get_meta("community_person_id", ""):
					person.away = true
					person.resettled = true
			c.rescued = not c.people.any(func(person: Dictionary) -> bool: return person.alive and not person.away)
			resident.remove_meta("community_id")
			resident.remove_meta("community_person_id")
		if GameManager.liquidator:
			var task=GameManager.service_post.orders.field
			if task!=null and task.order.kind=="seal" and task.order.block==community_id: task.evacuated+=1
			GameManager.service_post.guests.append(resident.data)
			resident.queue_free()
			continue
		resident.remove_meta("recruitable")
		resident.remove_meta("recruit_accepted")
		resident.nav_agent.path_desired_distance = 0.18
		resident.nav_agent.target_desired_distance = 0.5
		resident.reparent(_return_parent)
		resident.global_position = _return_position + Vector3(float(index) * 1.2, 0.0, 1.2)
		resident.set_home(resident.global_position)
		resident.data.roster_category = "base"
		if _building_manager != null:
			for child: Node in _building_manager.get_children():
				var base_floor := child as BuildingFloor
				if base_floor != null and not base_floor is ExpeditionSector and base_floor.assign_resident_home(resident):
					break
		index += 1

func _has_lifter_on_base() -> bool:
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident != null and resident.data != null:
			if resident.data.resident_name.contains("Михаил Саныч") or resident.data.resident_name.contains("Лифтёр"):
				return true
	return false

func waiting_survivors() -> int:
	if not is_instance_valid(active_sector):
		return 0
	var waiting := 0
	for node in active_sector.get_children():
		if node is ResidentController and bool(node.get_meta("recruit_accepted", false)) and node.global_position.distance_to(active_sector.get_exit_position()) > 7.0:
			waiting += 1
	return waiting

func stranded_wounded() -> Array[PlayerController]:
	var stranded: Array[PlayerController] = []
	if not is_instance_valid(active_sector):
		return stranded
	var point := active_sector.get_exit_position()
	for mate in _spawned_mates:
		if not is_instance_valid(mate) or mate.is_queued_for_deletion():
			continue
		var ai := mate.get_node("SquadMateAI") as SquadMateAI
		if not ai.is_downed:
			continue
		var person := ai.being_carried_by if is_instance_valid(ai.being_carried_by) else mate
		if person.global_position.distance_to(point) > 6.0:
			stranded.append(mate)
	return stranded

func _recover_downed_at_elevator() -> void:
	var stranded := stranded_wounded()
	for person: PlayerController in _spawned_mates:
		if not is_instance_valid(person) or person.is_queued_for_deletion(): continue
		if person in stranded:
			person.mark_dead()
			person.queue_free()
		elif person.get_life_state()==PlayerController.LifeState.DOWNED:
			person.mark_rescued()
