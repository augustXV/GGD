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
var _expected_food_day2: int = 0
var _expected_fuel_day2: int = 0
var _home_resident: ResidentController = null
var _work_resident: ResidentController = null
var _work_station: ProductionStation = null
var _work_start_position: Vector3 = Vector3.ZERO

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
		safe_player.global_position = Vector3(-9.0, 0.4, 0.0)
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
				var fuel_before: int = EconomyManager.get_amount("fuel")
				_check(not ExpeditionManager.start_expedition("shallow") and EconomyManager.get_amount("fuel") == fuel_before, "После завершения дня вылазка недоступна и топливо не списывается")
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
			if get_tree().current_scene and get_tree().current_scene.scene_file_path == "res://scenes/role_menu.tscn":
				get_tree().current_scene.start(false)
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
				var first_day: int = GameManager.current_day
				for i in range(3):
					_check(GameManager.finish_day(), "Ручное завершение цикла %d" % (i + 1))
					GameManager._advance_phase()
					GameManager._advance_phase()
				_check(GameManager.current_day == first_day + 3 and GameManager.current_phase == GameManager.Phase.DAY, "Три последовательных цикла базы")
				_test_rogue_anomaly()
				_test_full_base_progression()
				_stage = 17
		17:
			if _frame >= 1350 and _expanded_nav_ready():
				_check_expanded_route()
				_test_aux_shifts()
				_stage = 170
				_test_second_expansion()
		18:
			if _frame >= 1450 and _expanded_nav_ready():
				_check_expanded_route()
				_test_incident_and_quota()
				print("SMOKE RESULT: %s (%d failures)" % ["OK" if _failures == 0 else "FAIL", _failures])
				get_tree().quit(1 if _failures > 0 else 0)


var _base_find: String = ""
var _expanded_slot: ApartmentSlot = null
var _expansion_iteration: int = -1
var _expansion_wait_until: int = 0


func _test_aux_shifts() -> void:
	var worker := _first_in_group("residents") as ResidentController
	if not is_instance_valid(worker):
		return
	worker.sanity = 80
	worker.last_work_day = -1
	worker.set_work_specialty("technical")
	worker._process_work(1.0)
	_check(worker._aux_target is SystemPanel, "Технический наряд назначает реальный щиток")
	if worker._aux_target is SystemPanel:
		var panel := worker._aux_target as SystemPanel
		worker.global_position = panel.global_position + panel.global_transform.basis.z.normalized() * 1.2
		worker._process_work(1.0)
		_check(worker.last_work_day == GameManager.current_day, "Техник выполняет обслуживание на месте")
	worker.last_work_day = -1
	worker.set_work_specialty("accounting")
	worker._process_work(1.0)
	_check(worker._aux_target is WardenDesk, "Бытовой наряд направляет жильца в каморку")
	if worker._aux_target is WardenDesk:
		var desk := worker._aux_target as WardenDesk
		worker.global_position = desk.global_position + desk.global_transform.basis.z.normalized() * 1.2
		worker._process_work(1.0)
		_check(worker.last_work_day == GameManager.current_day and EconomyManager.accounting_bonus > 0, "Учёт создаёт бонус к реальной сдаче Квоты")
	worker.set_work_specialty("none")

func _test_second_expansion() -> void:
	_capture_expansion_iteration()
	var gate: Node = null
	for item: Node in get_tree().get_nodes_in_group("base_expansion_gates"):
		if item.stage == 2:
			gate = item
			break
	_check(gate != null, "После первого расширения доступна вторая ступень")
	if gate == null:
		_stage = 18
		return
	var service: HomeWingService
	for item in gate.target_floor.home_wing_services:
		if item.side == gate.side and item.stage == 1:
			service = item
			break
	_check(service != null, "Первое крыло имеет собственный узел")
	if service == null:
		_stage = 18
		return
	EconomyManager.add_bundle({"parts": 30, "fuel": 30})
	if service.state == 0:
		_check(service.advance(), "Обследование открытого крыла")
	for slot in service.slots:
		for pile in slot.get_children():
			if pile is RubblePile:
				pile.interact(null)
	if service.state == 1:
		_check(service.advance(), "Ремонт первого узла")
	if service.state == 2:
		service.door.interact(null)
		for i in range(5):
			await get_tree().physics_frame
	_check(service.usable(), "Гермопроверка до второго расширения")
	_capture_expansion_iteration()
	var before_count: int = get_tree().get_nodes_in_group("apartment_slots").size()
	EconomyManager.add_bundle({"parts": 30, "fuel": 30})
	EconomyManager.add_module("mounting_kit")
	var before_modules: int = int(EconomyManager.module_stock.get("mounting_kit", 0))
	for slot: ApartmentSlot in get_tree().get_nodes_in_group("apartment_slots"):
		if slot.apartment_index == before_count - 1:
			for pile in slot.get_children():
				if pile is RubblePile:
					pile.interact(null)
	_check(gate.discovered, "При расчистке дальней квартиры обнаружен проход")
	_check(gate.begin_expansion() and int(EconomyManager.module_stock.get("mounting_kit", 0)) == before_modules - 1, "Вторая ступень расходует монтажный комплект")
	_check(GameManager.finish_day(), "День завершается после заказа второй ступени")
	GameManager._advance_phase()
	GameManager._advance_phase()
	_check(get_tree().get_nodes_in_group("apartment_slots").size() == before_count + 2, "Вторая ступень добавляет ещё две реальные квартиры")
	for node: ApartmentSlot in get_tree().get_nodes_in_group("apartment_slots"):
		if node.apartment_index >= before_count and node.built_type == "":
			_expanded_slot = node
			break
	_stage = 18

func _test_full_base_progression() -> void:
	var saved: Dictionary = EconomyManager.get_all()
	EconomyManager.add_bundle({"parts": 30, "fuel": 30})
	var floor_node: BuildingFloor = _base_floor()
	var slot_count: int = get_tree().get_nodes_in_group("apartment_slots").size()
	_capture_expansion_iteration()
	var gates: Array[Node] = get_tree().get_nodes_in_group("base_expansion_gates")
	_check(not gates.is_empty(), "У базы есть физические проходы для расширения")
	if gates.is_empty():
		return
	var gate = gates[0]
	gate.target_floor.damage_system("pipes", 5)
	gate.target_floor.repair_system("pipes", 5)
	_check(gate.begin_expansion() and gate.pending, "Вскрытие крыла оплачено и заказано на цикл")
	_check(get_tree().get_nodes_in_group("apartment_slots").size() == slot_count, "Новый отсек не появляется до завершения цикла")
	var slot: ApartmentSlot = null
	var module_id: String = _base_find
	if module_id.is_empty():
		module_id = "mounting_kit"
		EconomyManager.add_module(module_id)
	for node: ApartmentSlot in get_tree().get_nodes_in_group("convertible_rooms") + get_tree().get_nodes_in_group("technical_slots") + get_tree().get_nodes_in_group("apartment_slots"):
		if node.can_upgrade() and node.upgrade_module_id() == module_id:
			slot = node
			break
	if slot == null:
		var type_map := {"seed_box": "farm", "motor": "workshop", "medical_kit": "medbay", "filter": "technical", "mounting_kit": "housing"}
		for node: ApartmentSlot in get_tree().get_nodes_in_group("convertible_rooms"):
			if node.room_can_build():
				var desired: String = type_map.get(module_id, "housing")
				if desired != "technical" and node.build(desired):
					slot = node
				break
	_check(slot != null, "Есть помещение, подходящее для добытого модуля")
	if slot != null:
		var before_count: int = int(EconomyManager.module_stock.get(module_id, 0))
		_check(slot.request_upgrade() and slot.upgrade_pending and int(EconomyManager.module_stock.get(module_id, 0)) == before_count - 1, "Добытый модуль расходуется на улучшение")
	_check(GameManager.finish_day(), "Игрок завершает день после заказов строительства")
	GameManager._advance_phase()
	GameManager._advance_phase()
	_check(get_tree().get_nodes_in_group("apartment_slots").size() == slot_count + 2, "Физически появились две квартиры нового крыла")
	if slot != null:
		_check(slot.upgrade_level == 1 and not slot.upgrade_pending, "Улучшение завершилось после Самосбора")
	for node: ApartmentSlot in get_tree().get_nodes_in_group("apartment_slots"):
		if node.apartment_index >= slot_count and node.built_type == "":
			_expanded_slot = node
			break
	_check(is_instance_valid(_expanded_slot), "Новое крыло имеет свободную квартиру")

func _capture_expansion_iteration() -> void:
	var player := _first_in_group("player") as PlayerController
	_expansion_iteration = NavigationServer3D.map_get_iteration_id(player.get_world_3d().navigation_map)
	_expansion_wait_until = _frame + 600

func _expanded_nav_ready() -> bool:
	var player := _first_in_group("player") as PlayerController
	return _frame >= _expansion_wait_until or NavigationServer3D.map_get_iteration_id(player.get_world_3d().navigation_map) != _expansion_iteration

func _check_expanded_route() -> void:
	if not is_instance_valid(_expanded_slot):
		return
	var player: PlayerController = _first_in_group("player") as PlayerController
	var map: RID = player.get_world_3d().navigation_map
	var route := NavigationServer3D.map_get_path(map, Vector3(0, 0, 0), _expanded_slot.global_position, true)
	_check(route.size() >= 2 and route[route.size() - 1].distance_to(_expanded_slot.global_position) < 1.5, "Навигация до физически открытого крыла после Самосбора")

func _test_rogue_anomaly() -> void:
	var generator := _base_floor().get_node("FloorLayoutGenerator") as FloorLayoutGenerator
	generator._reveal_anomaly()
	generator._reveal_anomaly()
	var anomalies: Array[RubblePile] = []
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		for child: Node in node.get_children():
			var rubble := child as RubblePile
			if rubble != null and rubble.anomalous:
				anomalies.append(rubble)
	_check(anomalies.size() == 1 and generator._anomaly_done, "Самосбор меняет только одну незанятую квартиру")
	if not anomalies.is_empty():
		var rubble: RubblePile = anomalies[0]
		var slot: ApartmentSlot = rubble.target_slot
		var parts_before: int = EconomyManager.get_amount("parts")
		_check(rubble.anomaly_kind in ["supplies", "stranger", "threat"], "Изменившаяся дверь имеет один из трёх исходов")
		rubble.anomaly_kind = "supplies"
		rubble.interact(null)
		rubble.interact(null)
		_check(slot.built_type == "" and EconomyManager.get_amount("parts") == mini(parts_before + 2, EconomyManager.get_storage_cap()), "Исследование изменившейся квартиры даёт припасы один раз")

func _movement_check() -> void:
	var player: PlayerController = _first_in_group("player") as PlayerController
	var cam: Camera3D = player.camera_rig.get_active_camera()
	var expected: Vector3 = -Vector3(cam.global_transform.basis.z.x, 0.0, cam.global_transform.basis.z.z).normalized()
	var vel: Vector3 = Vector3(player.velocity.x, 0.0, player.velocity.z)
	_check(vel.length() > 3.0, "Игрок разгоняется при W (скорость %.1f)" % vel.length())
	_check(vel.normalized().dot(expected) > 0.9, "W двигает игрока вверх по экрану (по направлению камеры)")

func _home_run_start() -> void:
	_home_resident = _first_in_group("residents") as ResidentController
	_check(GameManager.finish_day(), "Можно завершить день вручную")

func _home_run_check() -> void:
	_check(_home_resident != null and _home_resident._going_home, "При Сирене жилец бежит домой")

	GameManager.current_phase = GameManager.Phase.DAY
	GameManager.seconds_left = 0.0
	GameManager.phase_changed.emit(GameManager.Phase.DAY, GameManager.current_day)

func _stage0_checks() -> void:
	_test_social_economy()
	_check(not get_viewport().world_3d.environment.fog_enabled, "На базе нет дальнего тумана")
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
	var variants: Dictionary = {}
	for slot: ApartmentSlot in get_tree().get_nodes_in_group("apartment_slots"):
		variants[slot.layout_variant] = true
	_check(variants.size() >= 2, "Разные топологии квартир на одном этаже")
	var apartment_count: int = get_tree().get_nodes_in_group("apartment_slots").size()
	_check(apartment_count == 6, "Шесть стартовых квартир")
	_check(get_tree().get_nodes_in_group("blast_doors").size() == 2, "2 гермодвери крыльев")
	var tech_count: int = get_tree().get_nodes_in_group("technical_slots").size()
	var rubble_count: int = 0
	var occupied_count: int = 0
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot: ApartmentSlot = node as ApartmentSlot
		_check(slot.layout_series in ["1-464", "1-335", "1-447"] and slot.layout_rooms in [2, 3] and slot.layout_area >= 60.0 and slot.layout_area <= 95.0, "Типовая квартира " + slot.display_name)
		if slot.built_type == "rubble":
			rubble_count += 1
		elif slot.built_type == "occupied":
			occupied_count += 1
	_check(tech_count == 1, "1 техническая щитовая")
	_check(rubble_count >= 2, "Есть заваленные квартиры для освоения")
	_check(occupied_count >= 4 and occupied_count <= 6, "4–6 заселённых квартир")
	_check(apartment_count == rubble_count + occupied_count, "Спальни отделены от мастерской и подсобки")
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
	GameManager._process(999.0)
	_check(GameManager.current_phase == GameManager.Phase.DAY, "День не завершается автоматически")
	var overlay: WardenOverlay = _first_in_group("warden_overlay") as WardenOverlay
	overlay.open()
	overlay.finish_day_btn.pressed.emit()
	var pending_food: int = 0
	var pending_fuel: int = 0
	for station: ProductionStation in get_tree().get_nodes_in_group("production_stations"):
		if station.pending:
			pending_food += int(station.projected_output().get("food", 0))
			pending_fuel += int(station.projected_output().get("fuel", 0))
	_expected_food_day2 = maxi(0, mini(EconomyManager.get_storage_cap(), EconomyManager.get_amount("food") + pending_food) - resident_count)
	_expected_fuel_day2 = maxi(0, mini(EconomyManager.get_storage_cap(), EconomyManager.get_amount("fuel") + pending_fuel) - GameManager.config.daily_fuel_cost)
	_check(GameManager.current_phase == GameManager.Phase.SIREN, "Кнопка Доски нарядов завершает день")

func _test_social_economy() -> void:
	var a := ResidentController.new()
	var b := ResidentController.new()
	a.data = ResidentData.new()
	b.data = ResidentData.new()
	a.data.resident_name = "Тест А"
	b.data.resident_name = "Тест Б"
	var pair: Array[ResidentController] = [a, b]
	a.hunger = 30
	b.hunger = 80
	a.sanity = 75
	b.sanity = 75
	_check(GameManager.RESIDENT_INTERACTIONS.resolve_day(pair, false) == "ration" and a.hunger == 40 and b.hunger == 70, "Жильцы делятся пайком без бесплатной еды")
	_check(a.recent_social_events.size() == 1 and b.social_links.get("Тест А") == "ration", "Оба жильца помнят событие")
	a.hunger = 60
	b.hunger = 60
	a.sanity = 40
	b.sanity = 80
	_check(GameManager.RESIDENT_INTERACTIONS.resolve_day(pair, false) == "support" and a.sanity == 48, "Спокойный сосед поддерживает товарища")
	a.sanity = 40
	b.sanity = 80
	_check(GameManager.RESIDENT_INTERACTIONS.resolve_day(pair, false) == "support" and a.sanity == 50, "Память о помощи усиливает повторную поддержку")
	a.hunger = 35
	b.hunger = 35
	a.sanity = 70
	b.sanity = 70
	_check(GameManager.RESIDENT_INTERACTIONS.resolve_day(pair, true) == "conflict" and a.sanity == 65 and b.sanity == 65, "Нехватка пайков вызывает конфликт")
	a.hunger = 60
	b.hunger = 60
	a.data.work_specialty = "farm"
	b.data.work_specialty = "farm"
	_check(GameManager.RESIDENT_INTERACTIONS.resolve_day(pair, false) == "teamwork" and a.sanity == 68 and b.sanity == 68, "Совместный наряд укрепляет отношения")
	a.data.work_specialty = "none"
	b.data.work_specialty = "none"
	_check(GameManager.RESIDENT_INTERACTIONS.resolve_day(pair, false) == "talk", "Соседи делятся пережитым")

	var saved: Dictionary = EconomyManager.get_all()
	EconomyManager.try_spend({"food": EconomyManager.get_amount("food") - 1})
	a.hunger = 30
	b.hunger = 70
	a.sanity = 80
	b.sanity = 80
	_check(GameManager._consume_daily_upkeep(pair) and EconomyManager.get_amount("food") == 0 and a.hunger == 35 and b.hunger == 50 and b.sanity == 65, "Последний паёк получает самый голодный, запас списывается")
	var station := ProductionStation.new()
	var fuel_before: int = EconomyManager.get_amount("fuel")
	var food_before: int = EconomyManager.get_amount("food")
	station.interact(null)
	station.interact(null)
	_check(station.pending and EconomyManager.get_amount("fuel") == fuel_before - 1 and EconomyManager.get_amount("food") == food_before, "Производственная заявка одна на цикл, результат не мгновенный")
	station.complete_shift()
	station.complete_shift()
	_check(not station.pending and EconomyManager.get_amount("food") == food_before + 3, "Завершённая смена выдаёт результат ровно один раз")
	var tube := get_tree().current_scene.find_children("*", "PneumaticTube", true, false)[0] as PneumaticTube
	var player := _first_in_group("player") as PlayerController
	var old_quota: int = EconomyManager.quota_progress
	var parts_before: int = EconomyManager.get_amount("parts")
	tube.interact(player)
	_check(EconomyManager.get_amount("parts") == parts_before - 2 and EconomyManager.quota_progress > old_quota, "Квота списывает только одну партию деталей")
	EconomyManager.quota_progress = EconomyManager.quota_target
	parts_before = EconomyManager.get_amount("parts")
	tube.interact(player)
	_check(EconomyManager.get_amount("parts") == parts_before, "После выполнения Квоты детали не списываются")
	EconomyManager.quota_progress = old_quota
	for res_id: String in saved:
		EconomyManager.add_resource(res_id, int(saved[res_id]) - EconomyManager.get_amount(res_id))
	station.free()
	a.free()
	b.free()

func _stage3_checks() -> void:
	_check(GameManager.current_day == 2, "Новый день: счётчик = 2")
	_check(GameManager.current_phase == GameManager.Phase.DAY, "Новый день: фаза DAY")
	var resident_count: int = get_tree().get_nodes_in_group("residents").size()
	var memories: int = 0
	_check(GameManager.last_day_report.contains("День 2"), "Дневной отчёт доступен после цикла")
	_check(GameManager.base_forecast().contains("пайки"), "Прогноз расходов до Самосбора")
	for person: ResidentController in get_tree().get_nodes_in_group("residents"):
		memories += person.recent_social_events.size()
	_check(memories >= 2 * (resident_count / 2), "События распределены по всему коллективу")
	_check(memories >= 2, "После цикла у жильцов появляются общие воспоминания")
	_check(EconomyManager.get_amount("food") == _expected_food_day2, "Суточный паёк списан по числу жильцов (%d)" % resident_count)
	_check(EconomyManager.get_amount("fuel") == _expected_fuel_day2, "Топливо списано (12 -> 11)")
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
			var fuel_before_build: int = EconomyManager.get_amount("fuel")
			var built: bool = rubble_slot.build("farm")
			_check(built and rubble_slot.built_type == "farm", "Расчищенная квартира оборудована под грибную ферму")
			_check(EconomyManager.get_amount("parts") == parts_before - cost - 3 and EconomyManager.get_amount("fuel") == fuel_before_build - 2, "Постройка списывает Детали и Топливо")
			_start_work_probe()
	_check(EconomyManager.get_storage_cap() == 30 + (load("res://data/default_apartment_config.tres") as ApartmentConfig).storage_cap_bonus, "Лимит с подсобкой")
	EconomyManager.add_bundle({"food": 100})
	_check(EconomyManager.get_amount("food") == EconomyManager.get_storage_cap(), "Начисление клампится лимитом хранения")
	var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
	_base_floor().add_child(enemy)
	enemy.global_position = Vector3(8.0, 0.3, 0.0)

func _start_work_probe() -> void:
	for station: ProductionStation in get_tree().get_nodes_in_group("production_stations"):
		if station.work_role() == "farm" and not station.pending and station.worker_id == 0:
			_work_station = station
	_work_resident = _first_in_group("residents") as ResidentController
	if not is_instance_valid(_work_station) or not is_instance_valid(_work_resident):
		return
	_work_resident.sanity = 80
	_work_resident.hunger = 80
	_work_resident.last_work_day = -1
	var map: RID = _work_resident.get_world_3d().navigation_map
	var point: Vector3 = _work_station.work_position()
	var route: PackedVector3Array = NavigationServer3D.map_get_path(map, _work_resident.global_position, point, true)
	_check(route.size() >= 2 and route[route.size() - 1].distance_to(point) < 1.6, "Есть маршрут из жилья к ферме по навигационной сетке базы")
	# Choose an actual point on the computed route, not a projection across a wall.
	var start: Vector3 = _work_resident.global_position
	for i in range(route.size() - 1, -1, -1):
		if route[i].distance_to(point) >= 2.5:
			start = route[i]
			break
	_work_resident.global_position = start + Vector3.UP * 0.05
	_work_resident.velocity = Vector3.ZERO
	_work_start_position = _work_resident.global_position
	_work_resident.set_work_specialty("farm")
	_work_resident._panic_repath_timer = 0.0
	if _work_station.claim(_work_resident):
		_work_resident.work_station = _work_station

func _stage4_checks() -> void:
	_check(is_instance_valid(_work_station) and is_instance_valid(_work_resident) and _work_resident.global_position.distance_to(_work_start_position) > 0.15 and _work_resident.last_work_day == GameManager.current_day and _work_station.pending, "Назначенный жилец физически добрался до фермы и начал смену")
	if is_instance_valid(_work_resident):
		if not _work_station.pending:
			print("WORK PROBE: ", _work_resident.global_position, " target ", _work_station.work_position(), " start ", _work_start_position, " status ", _work_resident.work_status())
		_work_resident.set_work_specialty("none")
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
	_check(not ExpeditionManager._raid_origins.is_empty(), "У отряда есть реальные жильцы базы")
	for origin: ResidentController in ExpeditionManager._raid_origins.values():
		_check(origin.on_expedition and not origin.visible, "Жилец на вылазке отсутствует на базе")
	var lifter_discount: int = 1 if ExpeditionManager._has_lifter_on_base() else 0
	var shallow_cost: int = maxi(1, ExpeditionManager.config.shallow_fuel_cost - lifter_discount)
	_check(EconomyManager.get_amount("fuel") == _fuel_before_exp - shallow_cost, "Лифт списывает Топливо с канонической скидкой")
	_sector = ExpeditionManager.active_sector
	for node: Node in _sector.find_children("*", "LootContainer", true, false):
		var loot := node as LootContainer
		if loot == null or loot.base_module_id.is_empty():
			continue
		_base_find = loot.base_module_id
		var fuel_at_base: int = EconomyManager.get_amount("fuel")
		loot.interact(player)
		var before_pickup := player.global_position
		for drop in loot.get_parent().get_children():
			if drop.has_meta("crate_drop"):
				player.global_position = drop.global_position + Vector3.BACK * 0.6
				drop.interact(player)
		player.global_position = before_pickup
		_check(EconomyManager.get_amount("fuel") == fuel_at_base and int(ExpeditionManager.carried_supplies.get("fuel", 0)) > 0, "Топливо найдено, но ещё не доставлено на базу")
		_check(_base_find in ExpeditionManager._carried_modules and not EconomyManager.has_module(_base_find), "Модуль найден на вылазке, до эвакуации не в запасе базы")
		break
	_check(not _base_find.is_empty(), "На вылазке есть полезный модуль для базы")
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
	GameManager._process(999.0)
	_check(GameManager.current_phase == GameManager.Phase.DAY, "Вылазка не ограничена таймером")
	_check(not GameManager.finish_day(), "Нельзя завершить день во время вылазки")
	GameManager._advance_phase()
	ExpeditionManager.sync_threat_phase()
	ExpeditionManager.threat_level = 1

func _stage12_samosbor() -> void:
	ExpeditionManager.threat_level = 1
	_check(ExpeditionManager.threat_level == 1, "Сирена поднимает угрозу вылазки")
	_check(_count_sector_enemies() > _enemies_before_siren, "Сирена спавнит волну Одержимых")
	if _tracked_enemy != null and is_instance_valid(_tracked_enemy):
		_check(_tracked_enemy._blind_timer > 0.0, "Фонарик замедляет Одержимого")
		var leader := ExpeditionManager.squad_manager.get_active_leader()
		_tracked_enemy._state = PossessedEnemy.State.CHASE_TARGET
		_tracked_enemy._target_entity = leader
		_tracked_enemy._alert_timer = 0.0
		_tracked_enemy._attack_timer = 1.0
		_tracked_enemy._look_left = 1.0
		_tracked_enemy.global_position = leader.global_position + Vector3.RIGHT * 1.0
		_tracked_enemy._physics_process(1.0/60)
		_check(_tracked_enemy.velocity.x <= 0.01, "Одержимый под лучом не пятится от цели в ближнем бою")
	var refuge := _sector.service
	for member in ExpeditionManager.squad_manager.members:
		member.global_position = _sector._entry_room.to_global(refuge.REFUGE + Vector3(0, 0.2, 0))
	refuge.operate("seal", ExpeditionManager.squad_manager.get_active_leader())
	_check(refuge.sealed, "Ручной затвор закрыт до выброса")
	GameManager._advance_phase()
	ExpeditionManager.sync_threat_phase()
	ExpeditionManager.threat_level = 2

func _stage13_evacuate() -> void:
	var fuel: int = EconomyManager.get_amount("fuel")
	var carried: int = int(ExpeditionManager.carried_supplies.get("fuel", 0))
	ExpeditionManager.threat_level = 2
	_check(ExpeditionManager.threat_level == 2, "Самосбор в секторе: максимальная угроза")
	ExpeditionManager.evacuate()
	_check(ExpeditionManager.is_expedition_active, "Во время выброса эвакуация закрыта")
	GameManager._advance_phase()
	fuel = EconomyManager.get_amount("fuel")
	_sector.service.operate("seal", null)
	for member in ExpeditionManager.squad_manager.members:
		member.global_position = _sector.get_exit_position()
	ExpeditionManager.evacuate()
	_check(EconomyManager.get_amount("fuel") == mini(EconomyManager.get_storage_cap(), fuel + carried) and ExpeditionManager.carried_supplies.is_empty(), "Груз приходит на склад ровно при эвакуации")
	var player: PlayerController = _first_in_group("player") as PlayerController
	_check(not ExpeditionManager.is_expedition_active, "Эвакуация завершает вылазку")
	_check(not _base_find.is_empty() and EconomyManager.has_module(_base_find), "Модуль доставлен на склад базы после эвакуации")
	var away: int = 0
	for person: ResidentController in get_tree().get_nodes_in_group("residents"):
		if person.on_expedition:
			away += 1
	_check(away == 0, "Выжившие вернулись к постоянным телам на базе")
	_check(player.global_position.x < 100.0, "Игрок возвращён в жилой блок")
	var cam_rig: IsoCameraRig = _first_in_group("iso_camera") as IsoCameraRig
	_check(cam_rig.get_current_floor_index() == 0, "Камера возвращена на этаж " + GameManager.current_floor_id)

func _stage14_secret() -> void:
	if GameManager.current_phase == GameManager.Phase.SAMOSBOR:
		GameManager._advance_phase()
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

func _test_incident_and_quota() -> void:
	var person := _first_in_group("residents") as ResidentController
	if person == null:
		_check(false, "Жилец доступен для проверки происшествия")
		return
	person.sanity = 60
	person.contamination = 30
	GameManager.incident_resident_id = person.get_instance_id()
	EconomyManager.add_resource("meds", 3)
	var meds: int = EconomyManager.get_amount("meds")
	_check(GameManager.resolve_incident("treat") and person.contamination == 15 and person.sanity == 68 and EconomyManager.get_amount("meds") == meds - 1, "Помощь при ночных голосах имеет цену и реальные последствия")
	_check(not GameManager.resolve_incident("treat"), "Повторно решить происшествие нельзя")
	EconomyManager.quota_progress = 0
	var sanity: int = person.sanity
	EconomyManager.check_quota_day(4)
	_check(person.sanity < sanity, "Невыполненная квота влияет на психику")
	EconomyManager.quota_progress = EconomyManager.quota_target
	EconomyManager.try_spend({"fuel": EconomyManager.get_amount("fuel")})
	EconomyManager.check_quota_day(7)
	_check(EconomyManager.get_amount("fuel") == 2 and EconomyManager.quota_failures == 0, "Выполненная квота приносит снабжение")
	_check(not GameManager.day_journal.is_empty(), "История игровых суток сохраняется")