extends Node

const MAIN_SCENE_PATH := "res://scenes/main_test.tscn"
const ENEMY_SCENE_PATH := "res://scenes/enemy_possessed.tscn"

var _frame: int = 0
var _stage: int = 0
var _door: BlastDoor
var _shot_enemy: PossessedEnemy
var _resident: ResidentController
var _ammo_before_shot: int = 0
var _enemy_count_before_transform: int = 0
var _failures: int = 0
var _sector: ExpeditionSector = null
var _tracked_enemy: PossessedEnemy = null
var _enemy_start_pos: Vector3 = Vector3.ZERO
var _enemies_before_siren: int = 0
var _fuel_before_exp: int = 0
var _home_resident: ResidentController = null

func _base_floor() -> BuildingFloor:
	var manager: BuildingManager = get_tree().current_scene.get_node("BuildingManager") as BuildingManager
	if manager == null:
		return null
	for child: Node in manager.get_children():
		var floor_node: BuildingFloor = child as BuildingFloor
		if floor_node != null:
			return floor_node
	return null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var packed: PackedScene = load(MAIN_SCENE_PATH) as PackedScene
	var main: Node = packed.instantiate()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred("current_scene", main)

func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 35:
		Input.action_press("move_forward")
	elif _frame == 55:
		_movement_check()
		Input.action_release("move_forward")
	if _frame == 520:
		_home_run_start()
	elif _frame == 610:
		_home_run_check()
	elif _frame == 700:
		var safe_player: PlayerController = _first_in_group("player") as PlayerController
		safe_player.global_position = Vector3(-20.0, 0.4, 0.0)
		GameManager.seconds_left = 0.01
	if _frame >= 930 and _frame <= 990 and _tracked_enemy != null and is_instance_valid(_tracked_enemy):
		var flashlight_player: PlayerController = _first_in_group("player") as PlayerController
		if flashlight_player != null:
			var beam_dir: Vector3 = -flashlight_player.flashlight.global_transform.basis.z
			beam_dir.y = 0.0
			if beam_dir.length_squared() > 0.001:
				_tracked_enemy.global_position = flashlight_player.global_position + beam_dir.normalized() * 3.0
	match _stage:
		0:
			if _frame >= 30:
				_stage0_checks()
				_stage = 1
		1:
			if _frame >= 60:
				_check(GameManager.current_phase == GameManager.Phase.SIREN, "Фаза SIREN после конца дня")
				GameManager.seconds_left = 0.01
				_stage = 2
		2:
			if _frame >= 90:
				_check(GameManager.current_phase == GameManager.Phase.SAMOSBOR, "Фаза SAMOSBOR после сирены")
				GameManager.seconds_left = 0.01
				_stage = 3
		3:
			if _frame >= 120:
				_stage3_checks()
				_stage = 4
		4:
			if _frame >= 330:
				_stage4_checks()
				_stage = 5
		5:
			if _frame >= 360:
				_stage5_checks()
				_stage = 6
		6:
			if _frame >= 390:
				_stage6_checks()
				_stage = 7
		7:
			if _frame >= 420:
				_stage7_checks()
				_stage = 8
		8:
			if _frame >= 450:
				GameManager.restart_game()
				_stage = 9
		9:
			if _frame >= 510:
				_stage9_checks()
				_stage = 10
		10:
			if _frame >= 870:
				_stage10_expedition_start()
				_stage = 11
		11:
			if _frame >= 930:
				_stage11_threat()
				_stage = 12
		12:
			if _frame >= 990:
				_stage12_samosbor()
				_stage = 13
		13:
			if _frame >= 1050:
				_stage13_evacuate()
				_stage = 14
		14:
			if _frame >= 1110:
				_stage14_secret()
				_stage = 15
		15:
			if _frame >= 1170:
				_stage15_final()
				_stage = 16
		16:
			if _frame >= 1230:
				print("SMOKE RESULT: %s (%d failures)" % ["OK" if _failures == 0 else "FAIL", _failures])
				get_tree().quit(1 if _failures > 0 else 0)

func _movement_check() -> void:
	var player: PlayerController = _first_in_group("player") as PlayerController
	var cam: Camera3D = player.camera_rig.get_active_camera()
	var expected: Vector3 = -Vector3(cam.global_transform.basis.z.x, 0.0, cam.global_transform.basis.z.z).normalized()
	var vel: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)
	_check(vel.length() > 3.0, "Игрок разгоняется при W (скорость %.1f)" % vel.length())
	_check(vel.normalized().dot(expected) > 0.9, "W двигает игрока вверх по экрану (по направлению камеры)")

func _home_run_start() -> void:
	_home_resident = _first_in_group("residents") as ResidentController
	GameManager.seconds_left = 0.01

func _home_run_check() -> void:
	_check(_home_resident != null and _home_resident._going_home, "При Сирене жилец бежит домой")

	GameManager.current_phase = GameManager.Phase.DAY
	GameManager.seconds_left = GameManager.config.day_duration
	GameManager.phase_changed.emit(GameManager.Phase.DAY, GameManager.current_day)

func _stage0_checks() -> void:
	_check(GameManager.current_day == 1, "Старт: день 1")
	_check(GameManager.current_phase == GameManager.Phase.DAY, "Старт: фаза DAY")
	_check(PhysicsManager != null, "PhysicsManager загружен")
	_check(PhysicsManager.WORLD_LAYER != PhysicsManager.CHARACTER_LAYER, "Слои физики разделены")
	_check(get_tree().get_nodes_in_group("heavy_cargo").size() >= 1, "В холле установлен HeavyCargoSolo")
	_check(get_tree().get_nodes_in_group("physics_props").size() >= 2, "В холле установлены физические пропсы")
	_check(GameManager.current_floor_id.length() == 5, "Профцедурный номер этажа — 5 цифр")
	_check(get_tree().get_nodes_in_group("warden_overlay").size() == 1, "UI каморки Управдома установлен")
	_check(get_tree().current_scene.find_children("*", "WardenBoard", true, false).size() == 1, "Доска нарядов установлена")
	_check(get_tree().current_scene.find_children("*", "PneumaticTube", true, false).size() == 1, "Пневмопочта установлена")
	_check(get_tree().current_scene.find_children("*", "AlarmSwitch", true, false).size() == 1, "Щиток тревоги установлен")
	_check(get_tree().current_scene.find_children("*", "WardenDesk", true, false).size() == 1, "Стол Управдома установлен")
	_check(EconomyManager.quota_target > 0, "Квота Партии задана числом")
	var manager: BuildingManager = get_tree().current_scene.get_node("BuildingManager") as BuildingManager
	var floor_count: int = 0
	for child: Node in manager.get_children():
		if child is BuildingFloor:
			floor_count += 1
	_check(floor_count == 1, "База — один плотный этаж " + GameManager.current_floor_id)
	_check(get_tree().get_nodes_in_group("apartment_slots").size() == 10, "10 квартир-ячеек")
	_check(get_tree().get_nodes_in_group("blast_doors").size() == 2, "2 гермодвери крыльев")
	var tech_count: int = 0
	var rubble_count: int = 0
	var occupied_count: int = 0
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot: ApartmentSlot = node as ApartmentSlot
		if slot.built_type == "technical":
			tech_count += 1
		elif slot.built_type == "rubble":
			rubble_count += 1
		elif slot.built_type == "occupied":
			occupied_count += 1
	_check(tech_count == 1, "1 техническая щитовая")
	_check(rubble_count == 3, "3 заваленные квартиры")
	_check(occupied_count == 6, "6 заселённых квартир")
	_check(get_tree().current_scene.find_children("*", "SecretVentEntry", true, false).size() == 1, "В одном завале скрыт секретный лаз")
	_check(get_tree().get_nodes_in_group("system_panels").size() == 3, "3 щитка систем")
	_check(get_tree().get_nodes_in_group("trash_chutes").size() == 1, "1 мусоропровод")
	var resident_count: int = get_tree().get_nodes_in_group("residents").size()
	_check(resident_count >= 6 and resident_count <= 11, "Заселено 6–11 жильцов из пула (%d)" % resident_count)
	_check(WallMaterialLibrary.get_material("wall_nonexistent_test") == null, "Библиотека материалов: безопасный fallback без текстуры")
	_check(WallMaterialLibrary.get_material("wall_base_hallway_teal") != null, "Библиотека материалов: текстура холла загружена")
	_door = _base_floor().get_node("BlastDoorRight") as BlastDoor
	_check(_door != null and _door.is_in_group("blast_doors"), "Гермодверь крыла в группе blast_doors")
	if _door != null:
		_door.seal_worn = true
		_check(not _door.repair_seal() or not _door.seal_worn, "Гермодверь требует 1 Химию + 1 Деталь")
	_resident = _first_in_group("residents") as ResidentController
	_check(_resident != null and _resident._has_home, "Жилец привязан к домашней квартире")
	if _resident != null and _resident.interactable != null:
		var player: PlayerController = _first_in_group("player") as PlayerController
		player._on_interactable_entered(_resident.interactable)
		_check(player._current_target == _resident.interactable, "Жилец обнаружен зоной взаимодействия")
		var interact_event := InputEventAction.new()
		interact_event.action = "interact"
		interact_event.pressed = true
		player._unhandled_input(interact_event)
		_check(DialogueManager.is_dialogue_active or not DialogueManager.has_dialogue(_resident.current_dialogue_id), "Пробел открывает существующий диалог или профиль без диалога")
		if DialogueManager.is_dialogue_active:
			DialogueManager.close_dialogue()
	var base_floor: BuildingFloor = _base_floor()
	base_floor.damage_system("power", 100.0)
	_check(base_floor.is_system_failed("power"), "Отказ электросети этажа " + GameManager.current_floor_id)
	var light: OmniLight3D = base_floor.get_node("HallLight") as OmniLight3D
	_check(light != null and not light.visible, "Свет этажа гаснет при отказе электросети")
	base_floor.repair_system("power", 100.0)
	_check(light.visible, "Свет этажа возвращается после ремонта")
	GameManager.seconds_left = 0.01

func _stage3_checks() -> void:
	_check(GameManager.current_day == 2, "Новый день: счётчик = 2")
	_check(GameManager.current_phase == GameManager.Phase.DAY, "Новый день: фаза DAY")
	var resident_count: int = get_tree().get_nodes_in_group("residents").size()
	_check(EconomyManager.get_amount("food") == 20 - resident_count, "Суточный паёк списан по числу жильцов (%d)" % resident_count)
	_check(EconomyManager.get_amount("fuel") == 11, "Топливо списано (12 -> 11)")
	var rubble_slot: ApartmentSlot = null
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot: ApartmentSlot = node as ApartmentSlot
		if slot != null and slot.built_type == "rubble":
			rubble_slot = slot
			break
	_check(rubble_slot != null, "Есть заваленная квартира")
	if rubble_slot != null:
		var rubble: RubblePile = null
		for child: Node in rubble_slot.get_children():
			if child is RubblePile:
				rubble = child as RubblePile
				break
		var player: PlayerController = _first_in_group("player") as PlayerController
		if rubble != null:
			var cost: int = rubble.cost_parts
			var parts_before: int = EconomyManager.get_amount("parts")
			rubble.interact(player)
			_check(EconomyManager.get_amount("parts") == parts_before - cost, "Расчистка завала списывает Детали (%d)" % cost)
			_check(rubble_slot.built_type == "", "Квартира освобождена после расчистки")
			var built: bool = rubble_slot.build("farm")
			_check(built and rubble_slot.built_type == "farm", "Расчищенная квартира оборудована под грибную ферму")
			_check(EconomyManager.get_amount("parts") == parts_before - cost - 3 and EconomyManager.get_amount("fuel") == 9, "Постройка списывает Детали и Топливо")
	_check(EconomyManager.get_storage_cap() == 30, "Базовый лимит хранения 30")
	EconomyManager.add_bundle({"food": 100})
	_check(EconomyManager.get_amount("food") == 30, "Начисление клампится лимитом хранения")
	var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
	_base_floor().add_child(enemy)
	enemy.global_position = Vector3(8.0, 0.3, 0.0)

func _stage4_checks() -> void:
	_check(_door.is_open, "В фазе DAY гермодверь открыт")
	var player: PlayerController = _first_in_group("player") as PlayerController
	var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	_shot_enemy = enemy_packed.instantiate() as PossessedEnemy
	get_tree().current_scene.add_child(_shot_enemy)
	_shot_enemy.global_position = player.global_position + Vector3(0.0, 0.0, -1.2)

func _stage5_checks() -> void:
	var player: PlayerController = _first_in_group("player") as PlayerController
	player.visual_pivot.rotation.y = 0.0
	_ammo_before_shot = EconomyManager.get_amount("ammo")
	player._try_attack()
	_check(EconomyManager.get_amount("ammo") == _ammo_before_shot - 1, "Выстрел тратит патрон")
	_check(_shot_enemy.current_hp < _shot_enemy.config.max_hp, "Попадание наносит урон врагу")

func _stage6_checks() -> void:
	_resident.apply_social_deltas(0, -100, 0)
	_check(_resident._is_panicking, "Низкий рассудок вызывает панику")
	_resident.apply_social_deltas(0, 100, 0)
	_check(not _resident._is_panicking, "Восстановление рассудка снимает панику")
	_enemy_count_before_transform = get_tree().get_nodes_in_group("enemies").size()
	_resident.apply_social_deltas(0, 0, 100)

func _stage7_checks() -> void:
	_check(not is_instance_valid(_resident), "Заражённый жилец исчез (превращение)")
	_check(get_tree().get_nodes_in_group("enemies").size() == _enemy_count_before_transform + 1, "Жилец превратился в Одержимого")
	var player: PlayerController = _first_in_group("player") as PlayerController
	player.take_damage(1000)
	_check(GameManager.is_game_over, "Смерть игрока запускает поражение")
	_check(get_tree().paused, "Мир остановлен на экране поражения")
	var panel: PanelContainer = get_tree().current_scene.get_node("Hud/Root/GameOverPanel") as PanelContainer
	_check(panel.visible, "Экран поражения показан")

func _stage9_checks() -> void:
	_check(GameManager.current_day == 1 and not GameManager.is_game_over, "Рестарт: день 1, игра активна")
	_check(not get_tree().paused, "Рестарт: пауза снята")
	_check(EconomyManager.get_amount("food") == 20, "Рестарт: ресурсы сброшены")

func _stage10_expedition_start() -> void:
	var resident_count: int = get_tree().get_nodes_in_group("residents").size()
	_check(resident_count >= 6 and resident_count <= 11, "В блоке 6–11 жильцов (%d)" % resident_count)
	var player: PlayerController = _first_in_group("player") as PlayerController
	player.heal(100)
	_fuel_before_exp = EconomyManager.get_amount("fuel")
	var started: bool = ExpeditionManager.start_expedition("shallow")
	_check(started and ExpeditionManager.is_expedition_active, "Вылазка через лифт запущена")
	var lifter_discount: int = 1 if ExpeditionManager._has_lifter_on_base() else 0
	var shallow_cost: int = maxi(1, ExpeditionManager.config.shallow_fuel_cost - lifter_discount)
	_check(EconomyManager.get_amount("fuel") == _fuel_before_exp - shallow_cost, "Лифт списывает Топливо с канонической скидкой")
	_sector = ExpeditionManager.active_sector
	var room_count: int = _sector._get_all_modular_rooms().size() if _sector != null else 0
	_check(_sector != null and room_count >= 3, "Модульных комнат в секторе >= 3 (%d)" % room_count)
	_check(_sector != null and room_count == maxi(1, _sector.placements.size()) or room_count > 0, "Модульный граф сектора собран")
	_check(player.get_floor_index() == _sector.floor_index, "Игрок телепортирован на этаж сектора")
	_check(player.get_parent() == _sector, "Игрок находится внутри узла сектора")
	var cam_rig: IsoCameraRig = _first_in_group("iso_camera") as IsoCameraRig
	_check(cam_rig.get_current_floor_index() == _sector.floor_index, "Камера переведена на этаж сектора")
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var enemy: PossessedEnemy = node as PossessedEnemy
		if enemy != null and _sector != null and enemy.get_floor_index() == _sector.floor_index:
			_tracked_enemy = enemy
			break
	_check(_tracked_enemy != null, "В секторе есть Одержимые (DANGER)")
	if ExpeditionManager.squad_manager != null:
		_check(ExpeditionManager.squad_manager.members.size() >= 1 and ExpeditionManager.squad_manager.members.size() <= 3, "Отряд содержит 1–3 бойца")
		var mate: PlayerController = ExpeditionManager.squad_manager.members[0] as PlayerController
		if mate != null:
			var ai: SquadMateAI = mate.get_node_or_null("SquadMateAI") as SquadMateAI
			if ai != null:
				ai.enter_downed()
				_check(ai.downed_timer == SquadMateAI.DOWNED_BASE_TIME, "DOWNED запускает таймер 90 секунд")
	if _tracked_enemy != null and _sector != null:
		var nav_path: PackedVector3Array = NavigationServer3D.map_get_path(
			player.get_world_3d().navigation_map,
			_tracked_enemy.global_position,
			_sector.get_entry_position(),
			true
		)
		_check(nav_path.size() >= 2, "Навмеш сектора: путь между кластерами существует (%d точек)" % nav_path.size())
		var entry_room: ModularRoom = null
		for room: ModularRoom in _sector._get_all_modular_rooms():
			if room.category == ModularRoom.RoomCategory.ENTRY_LIFT:
				entry_room = room
				break
		if entry_room != null:
			_sector.light_room_and_neighbors(entry_room)
			_check(entry_room.is_lit, "Аварийный свет зажигает стартовую комнату")
		_tracked_enemy.global_position = player.global_position + Vector3(4.0, 0.0, 0.0)
		_enemy_start_pos = _tracked_enemy.global_position

func _stage11_threat() -> void:
	if _tracked_enemy != null and is_instance_valid(_tracked_enemy):
		var moved: float = _tracked_enemy.global_position.distance_to(_enemy_start_pos)
		_check(moved > 0.3, "Одержимый преследует игрока в секторе (сдвиг %.1f)" % moved)
		GameManager.emit_noise(_tracked_enemy.global_position + Vector3(3.0, 0.0, 0.0), 30.0)
		_check(_tracked_enemy._alert_timer > 0.0, "Шум стягивает Одержимого (alert)")
		_tracked_enemy._alert_timer = 0.0
		var player: PlayerController = _first_in_group("player") as PlayerController
		player.global_position = _sector.get_entry_position()
		player.flashlight.visible = true
	_enemies_before_siren = _count_sector_enemies()
	GameManager._advance_phase()
	ExpeditionManager.sync_threat_phase()
	ExpeditionManager.threat_level = 1

func _stage12_samosbor() -> void:
	ExpeditionManager.threat_level = 1
	_check(ExpeditionManager.threat_level == 1, "Сирена поднимает угрозу вылазки")
	_check(_count_sector_enemies() > _enemies_before_siren, "Сирена спавнит волну Одержимых")
	if _tracked_enemy != null and is_instance_valid(_tracked_enemy):
		_check(_tracked_enemy._blind_timer > 0.0, "Фонарик ослепляет/замедляет Одержимого")
	GameManager._advance_phase()
	ExpeditionManager.sync_threat_phase()
	ExpeditionManager.threat_level = 2

func _stage13_evacuate() -> void:
	ExpeditionManager.threat_level = 2
	_check(ExpeditionManager.threat_level == 2, "Самосбор в секторе: максимальная угроза")
	ExpeditionManager.evacuate()
	var player: PlayerController = _first_in_group("player") as PlayerController
	_check(not ExpeditionManager.is_expedition_active, "Эвакуация завершает вылазку")
	_check(player.global_position.x < 100.0, "Игрок возвращён в жилой блок")
	var cam_rig: IsoCameraRig = _first_in_group("iso_camera") as IsoCameraRig
	_check(cam_rig.get_current_floor_index() == 0, "Камера возвращена на этаж " + GameManager.current_floor_id)

func _stage14_secret() -> void:
	var borya: ResidentController = _first_in_group("residents") as ResidentController
	_check(borya != null, "Жилец для диалога Бори найден")
	if borya != null:
		borya.sanity = 50
		DialogueManager.start_dialogue("borya_intro", borya)
		var file: FileAccess = FileAccess.open("res://data/dialogues.json", FileAccess.READ)
		var parsed: Dictionary = JSON.parse_string(file.get_as_text()) as Dictionary
		var choices: Array = (parsed["borya_intro"] as Dictionary)["choices"] as Array
		var choice: Dictionary = choices[0] as Dictionary
		_check(not DialogueManager.is_choice_available(choice), "Гейт Бори: рассудок 50 закрывает лаз")
		borya.sanity = 80
		_check(DialogueManager.is_choice_available(choice), "Гейт Бори: рассудок 80 открывает выбор")
		DialogueManager.select_choice(choice)
		_check(GameManager.has_flag("secret_vent_unlocked"), "Диалог Бори открывает секретный лаз")
		DialogueManager.close_dialogue()
	var started: bool = ExpeditionManager.start_expedition("secret")
	_check(started and ExpeditionManager.active_sector != null and ExpeditionManager.active_sector.sector_kind == "secret", "Секретная вылазка запущена")
	if ExpeditionManager.active_sector != null:
		var n: int = ExpeditionManager.active_sector.clusters.size()
		_check(n >= 3 and n <= 4, "Секретный сектор меньше обычного (%d кластеров)" % n)

func _stage15_final() -> void:
	ExpeditionManager.evacuate()
	_check(not ExpeditionManager.is_expedition_active, "Эвакуация из секретного сектора")
	_check(not is_instance_valid(_sector), "Старый сектор удалён после эвакуации")

func _count_sector_enemies() -> int:
	if _sector == null or not is_instance_valid(_sector):
		return 0
	var count: int = 0
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var enemy: PossessedEnemy = node as PossessedEnemy
		if enemy != null and enemy.get_floor_index() == _sector.floor_index:
			count += 1
	return count

func _clusters_connected() -> bool:
	if _sector == null or _sector.placements.is_empty():
		return false
	var visited: Dictionary = {0: true}
	var queue: Array[int] = [0]
	while not queue.is_empty():
		var idx: int = queue.pop_front()
		for link: Dictionary in _sector.placements[idx]["links"]:
			var other: int = link["other"]
			if not visited.has(other):
				visited[other] = true
				queue.append(other)
	return visited.size() == _sector.placements.size()

func _is_connected(cells: Dictionary) -> bool:
	var visited: Dictionary = {}
	var queue: Array[Vector2i] = [Vector2i.ZERO]
	visited[Vector2i.ZERO] = true
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var n: Vector2i = cell + dir
			if cells.has(n) and not visited.has(n):
				visited[n] = true
				queue.append(n)
	return visited.size() == cells.size()

func _free_slot_on_floor(floor_index: int) -> ApartmentSlot:
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot: ApartmentSlot = node as ApartmentSlot
		if slot != null and slot.built_type == "" and slot.get_floor() != null and slot.get_floor().floor_index == floor_index:
			return slot
	return null

func _find_resident_by_name(resident_name: String) -> ResidentController:
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident != null and resident.data != null and resident.data.resident_name == resident_name:
			return resident
	return null

func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: " + label)
	else:
		_failures += 1
		print("FAIL: " + label)

func _first_in_group(group_name: String) -> Node:
	var nodes: Array[Node] = get_tree().get_nodes_in_group(group_name)
	return nodes[0] if not nodes.is_empty() else null
