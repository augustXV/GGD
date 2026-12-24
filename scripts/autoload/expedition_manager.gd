extends Node

signal expedition_started(sector_name: String)
signal expedition_ended

const CONFIG_PATH := "res://data/default_expedition_config.tres"
const BUILDING_CONFIG_PATH := "res://data/default_building_config.tres"
const PLAYER_SCENE_PATH := "res://scenes/player.tscn"

var config: ExpeditionConfig
var active_sector: ExpeditionSector = null
var squad_manager: SquadManager = null
var is_expedition_active: bool = false
var current_profile: String = ""
var current_biome: String = "DEFAULT"
var current_siren_duration: int = 315
var threat_level: int = 0

var _spawned_mates: Array[PlayerController] = []
var _return_position: Vector3 = Vector3.ZERO
var _return_parent: Node = null
var _building_manager: BuildingManager = null
var _camera_rig: IsoCameraRig = null
var _last_synced_phase: int = -1


func _ready() -> void:
	config = load(CONFIG_PATH) as ExpeditionConfig
	assert(config != null, "Не найден ExpeditionConfig: " + CONFIG_PATH)
	GameManager.phase_changed.connect(_on_phase_changed)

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

func get_elevator_profiles() -> Array[Dictionary]:
	return [
		{
			"id": "shallow",
			"title": "Мелкий сектор",
			"subtitle": "Лифт, верхние заброшенные этажи",
			"cost": {"fuel": config.shallow_fuel_cost},
			"danger": config.shallow_danger,
			"background": config.shallow_background,
			"rooms_min": config.shallow_min_rooms,
			"rooms_max": config.shallow_max_rooms,
		},
		{
			"id": "deep",
			"title": "Глубокий сектор",
			"subtitle": "Лифт, нижние ярусы Серой зоны",
			"cost": {"fuel": config.deep_fuel_cost},
			"danger": config.deep_danger,
			"background": config.deep_background,
			"rooms_min": config.deep_min_rooms,
			"rooms_max": config.deep_max_rooms,
		},
	]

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

func start_expedition(profile_id: String, biome_id: String = "DEFAULT", squad_roster: Array[ResidentData] = [], include_warden: bool = true) -> bool:
	if is_expedition_active:
		EconomyManager.status_message.emit("Вы уже в вылазке. Эвакуация — через точку входа.")
		return false
	var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	_building_manager = _find_building_manager()
	_camera_rig = get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if player == null or _building_manager == null or _camera_rig == null:
		push_warning("ExpeditionManager: не найдены игрок / BuildingManager / IsoCameraRig.")
		return false
	var profile: Dictionary = _get_profile(profile_id)
	if profile.is_empty():
		return false
	var cost: Dictionary = profile.get("cost", {}).duplicate()
	if cost.has("fuel") and _has_lifter_on_base():
		cost["fuel"] = maxi(1, int(cost["fuel"]) - 1)
	if not cost.is_empty() and not EconomyManager.try_spend(cost):
		EconomyManager.status_message.emit("Не хватает ресурсов: %s" % EconomyManager.format_bundle(cost))
		return false

	_return_position = player.global_position
	_return_parent = player.get_parent()

	var sector := ExpeditionSector.new()
	sector.building_config = load(BUILDING_CONFIG_PATH) as BuildingConfig
	sector.systems_enabled = false
	_building_manager.add_child(sector)
	sector.global_position = config.sector_offset
	sector.build(profile_id, config, biome_id)
	sector.global_position = config.sector_offset
	_building_manager.register_expedition_sector(sector)

	active_sector = sector
	is_expedition_active = true
	current_profile = profile_id
	current_biome = biome_id
	current_siren_duration = int(sector.generation_stats.get("siren_duration_sec", 315))
	threat_level = 0

	player.is_input_locked = true
	player.velocity = Vector3.ZERO
	_teleport_squad_after_physics_ready(sector, player, squad_roster, include_warden)

	expedition_started.emit(str(profile.get("title", "Сектор")))
	EconomyManager.status_message.emit("Вылазка: %s (~%d с до Сирены). Успейте к лифту!" % [
		str(profile.get("title", "")),
		current_siren_duration
	])
	AudioManager.play_sfx("door_hit", -8.0)
	return true

func evacuate() -> void:
	if not is_expedition_active:
		return
	var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	_recover_downed_at_elevator(player)
	_restore_sector_recruits_to_base()
	if player != null and _return_parent != null:
		player.reparent(_return_parent)
		player.global_position = _return_position
		player.velocity = Vector3.ZERO
	if _camera_rig != null:
		_camera_rig.return_from_travel()
	_cleanup()
	expedition_ended.emit()
	EconomyManager.status_message.emit("Эвакуация завершена. Вы в жилом блоке.")

func abort_expedition() -> void:
	if _camera_rig != null and _camera_rig.is_travelling():
		_camera_rig.return_from_travel()
	_cleanup()

func _cleanup() -> void:
	for mate: PlayerController in _spawned_mates:
		if is_instance_valid(mate):
			mate.queue_free()
	_spawned_mates.clear()
	squad_manager = null

	var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	if player != null:
		var ai: SquadMateAI = player.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai != null:
			ai.queue_free()
		player.is_input_locked = false
		if _camera_rig != null:
			_camera_rig.target = player

	if active_sector != null and is_instance_valid(active_sector):
		if _building_manager != null:
			_building_manager.unregister_expedition_sector(active_sector)
		active_sector.queue_free()
	active_sector = null
	is_expedition_active = false
	current_profile = ""
	current_biome = "DEFAULT"
	current_siren_duration = 315
	threat_level = 0
	_return_parent = null

func _setup_expedition_squad(sector: ExpeditionSector, warden_body: PlayerController, roster: Array[ResidentData], include_warden: bool) -> void:
	var entry_pos: Vector3 = sector.get_entry_position()
	var squad_bodies: Array[PlayerController] = []
	if include_warden and warden_body != null:
		squad_bodies.append(warden_body)
	var offsets: Array[Vector3] = [Vector3(-1.8, 0.0, 1.5), Vector3(1.8, 0.0, 1.5)]

	var active_roster: Array[ResidentData] = roster.duplicate()
	if active_roster.is_empty():
		for node: Node in get_tree().get_nodes_in_group("residents"):
			var res: ResidentController = node as ResidentController
			if res != null and res.data != null and active_roster.size() < 2:
				active_roster.append(res.data)

	var player_packed: PackedScene = load(PLAYER_SCENE_PATH) as PackedScene
	var mate_limit: int = 2 if include_warden else 3
	for i: int in range(mini(mate_limit, active_roster.size())):
		var mate: PlayerController = player_packed.instantiate() as PlayerController
		mate.camera_rig = _camera_rig
		mate.resident_data = active_roster[i]
		sector.add_child(mate)
		mate.global_position = entry_pos + offsets[i]
		squad_bodies.append(mate)
		_spawned_mates.append(mate)

	for a: PlayerController in squad_bodies:
		for b: PlayerController in squad_bodies:
			if a != b:
				a.add_collision_exception_with(b)

	squad_manager = SquadManager.new()
	squad_manager.name = "SquadManager"
	sector.add_child(squad_manager)
	squad_manager.setup_squad(squad_bodies, _camera_rig, entry_pos)

func _on_phase_changed(phase: int, _day: int) -> void:
	if not is_expedition_active or active_sector == null:
		return
	if phase == GameManager.Phase.SIREN:
		threat_level = 1
		var siren_spawned: int = active_sector.spawn_threat_wave(config.siren_extra_enemies)
		EconomyManager.status_message.emit("СИРЕНА! Сектор просыпается: +%d Одержимых. Эвакуируйтесь!" % siren_spawned)
	elif phase == GameManager.Phase.SAMOSBOR:
		threat_level = 2
		var samosbor_spawned: int = active_sector.spawn_threat_wave(config.samosbor_extra_enemies)
		EconomyManager.status_message.emit("САМОСБОР В СЕКТОРЕ! Фон смертелен: +%d Одержимых. БЕГИТЕ К ВЫХОДУ!" % samosbor_spawned)

func _get_profile(profile_id: String) -> Dictionary:
	if profile_id == "secret":
		return get_secret_profile()
	for profile: Dictionary in get_elevator_profiles():
		if str(profile.get("id", "")) == profile_id:
			return profile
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
	_setup_expedition_squad(sector, player, squad_roster, include_warden)

func _restore_sector_recruits_to_base() -> void:
	if active_sector == null or _return_parent == null:
		return
	var index: int = 0
	for node: Node in active_sector.get_children():
		var resident: ResidentController = node as ResidentController
		if resident == null or resident.data == null:
			continue
		if not bool(resident.get_meta("recruitable", false)):
			continue
		resident.reparent(_return_parent)
		resident.global_position = _return_position + Vector3(float(index) * 1.2, 0.0, 1.2)
		resident.set_home(resident.global_position)
		index += 1

func _has_lifter_on_base() -> bool:
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident != null and resident.data != null:
			if resident.data.resident_name.contains("Михаил Саныч") or resident.data.resident_name.contains("Лифтёр"):
				return true
	return false

func _recover_downed_at_elevator(player: PlayerController) -> void:
	if active_sector == null or player == null:
		return
	var entry_pos: Vector3 = active_sector.get_entry_position()
	for mate: PlayerController in _spawned_mates:
		if not is_instance_valid(mate):
			continue
		var ai: SquadMateAI = mate.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai == null or not ai.is_downed:
			continue
		if ai.being_carried_by != null or mate.global_position.distance_to(entry_pos) <= 4.0:
			ai.is_downed = false
			ai.downed_timer = 0.0
			ai.downed_state_changed.emit(mate, false)
			EconomyManager.status_message.emit("%s спасён в лифте." % ai._get_display_name())
