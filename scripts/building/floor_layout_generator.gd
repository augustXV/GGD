class_name FloorLayoutGenerator
extends Node

const CONFIG_PATH := "res://data/default_floor_layout_config.tres"
const RESIDENT_SCENE_PATH := "res://scenes/resident.tscn"
const SYSTEM_PANEL_SCENE_PATH := "res://scenes/interactables/system_panel.tscn"
const TRASH_CHUTE_SCENE_PATH := "res://scenes/apartments/trash_chute.tscn"
const VENT_SCENE_PATH := "res://scenes/interactables/secret_vent_entry.tscn"
const RUBBLE_SCENE_PATH := "res://scenes/apartments/rubble_pile.tscn"

var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	call_deferred("_generate")

func _generate() -> void:
	_rng.seed = int(GameManager.current_floor_id)
	var config: FloorLayoutConfig = load(CONFIG_PATH) as FloorLayoutConfig
	assert(config != null, "Не найден FloorLayoutConfig: " + CONFIG_PATH)
	var floor_node: BuildingFloor = FloorLayout.get_floor_of(self)
	if floor_node == null:
		push_warning("FloorLayoutGenerator: не найден BuildingFloor.")
		return
	var slots: Array[ApartmentSlot] = []
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot: ApartmentSlot = node as ApartmentSlot
		if slot != null and slot.get_floor() == floor_node:
			slots.append(slot)
	if slots.is_empty():
		slots = _create_apartment_slots(floor_node)
	slots.sort_custom(func(a: ApartmentSlot, b: ApartmentSlot) -> bool:
		var a_small: bool = bool(a.get_meta("small_apartment", false))
		var b_small: bool = bool(b.get_meta("small_apartment", false))
		if a_small == b_small:
			return a.apartment_index < b.apartment_index
		return a_small
	)

	if floor_node.procedural_base:
		_generate_rogue_contents(slots, floor_node, config)
		return
	var idx: int = 0
	for i: int in range(config.tech_rooms):
		if idx >= slots.size():
			break
		_setup_technical(slots[idx], floor_node)
		idx += 1

	var pool: Array[Resource] = config.resident_pool.duplicate()
	pool.shuffle()
	var resident_scene: PackedScene = load(RESIDENT_SCENE_PATH) as PackedScene
	if resident_scene == null:
		push_warning("FloorLayoutGenerator: сцена Resident не найдена.")
		return
	var occupied_end: int = mini(idx + config.occupied_rooms, slots.size())
	while idx < occupied_end:
		var slot: ApartmentSlot = slots[idx]
		slot.mark_occupied("occupied")
		var count: int = _rng.randi_range(config.residents_min, config.residents_max)
		for j: int in range(count):
			if pool.is_empty():
				break
			var data: ResidentData = pool.pop_back() as ResidentData
			var resident: ResidentController = resident_scene.instantiate() as ResidentController
			resident.data = data
			slot.add_child(resident)
			resident.position = Vector3(0.7 + float(j) * 1.3, 0.1, 1.6)
			resident.set_home(resident.global_position)
			slot.decorate_resident(resident)
		idx += 1

	var vent_left: int = config.vent_in_rubble
	var rubble_end: int = mini(idx + config.rubble_rooms, slots.size())
	while idx < rubble_end:
		var slot: ApartmentSlot = slots[idx]
		slot.mark_occupied("rubble")
		var rubble: RubblePile = load(RUBBLE_SCENE_PATH).instantiate() as RubblePile
		rubble.cost_parts = _rng.randi_range(config.rubble_cost_min, config.rubble_cost_max)
		rubble.target_slot = slot
		slot.add_child(rubble)
		if vent_left > 0:
			vent_left -= 1
			var vent: SecretVentEntry = load(VENT_SCENE_PATH).instantiate() as SecretVentEntry
			vent.visible = false
			slot.add_child(vent)
			vent.position = Vector3(2.0, 0.0, 2.0)
			rubble.hidden_vent = vent
		idx += 1

var _anomaly_done: bool = false
var _last_anomaly_day: int = -100

func _generate_rogue_contents(slots: Array[ApartmentSlot], floor_node: BuildingFloor, config: FloorLayoutConfig) -> void:
	for i: int in range(slots.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var temp: ApartmentSlot = slots[i]
		slots[i] = slots[j]
		slots[j] = temp
	var service := get_tree().get_first_node_in_group("technical_slots") as ApartmentSlot
	if not is_instance_valid(service):
		_setup_technical(slots.pop_front(), floor_node)
	else:
		_setup_technical(service, floor_node)
	# Facilities share the first two flats, leaving their bedrooms available.
	for room: ApartmentSlot in get_tree().get_nodes_in_group("convertible_rooms"):
		if room.get_floor() == floor_node and room.room_index == 1 and room.apartment_index < 2:
			room.build("workshop" if room.apartment_index == 0 else "storage", true)
	var occupied_count := 4
	var pool: Array[Resource] = config.resident_pool.duplicate()
	for i: int in range(pool.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var temp: Resource = pool[i]
		pool[i] = pool[j]
		pool[j] = temp
	var resident_scene: PackedScene = load(RESIDENT_SCENE_PATH)
	var target_count: int = _rng.randi_range(6, mini(pool.size(), occupied_count * 2))
	var extra: int = target_count - occupied_count
	for i: int in range(occupied_count):
		var slot: ApartmentSlot = slots[i]
		slot.mark_occupied("occupied")
		var count: int = 1
		if extra > 0 and (_rng.randi_range(0, 1) == 1 or extra >= occupied_count - i):
			count += 1
			extra -= 1
		for j: int in range(count):
			if pool.is_empty():
				break
			var resident := resident_scene.instantiate() as ResidentController
			resident.data = pool.pop_back() as ResidentData
			slot.add_child(resident)
			resident.position = slot.home_spawn(j)
			resident.set_home(resident.global_position)
			slot.decorate_resident(resident)
	for i: int in range(occupied_count, slots.size()):
		var slot: ApartmentSlot = slots[i]
		slot.mark_occupied("rubble")
		var rubble := (load(RUBBLE_SCENE_PATH) as PackedScene).instantiate() as RubblePile
		rubble.cost_parts = _rng.randi_range(config.rubble_cost_min, config.rubble_cost_max)
		rubble.target_slot = slot
		slot.add_child(rubble)
		rubble.cleared.connect(floor_node.reveal_masonry.bind(signi(roundi(slot.global_position.x - floor_node.global_position.x))), CONNECT_ONE_SHOT)
		if i == occupied_count:
			var vent := (load(VENT_SCENE_PATH) as PackedScene).instantiate() as SecretVentEntry
			vent.visible = false
			slot.add_child(vent)
			vent.position = Vector3(0.9, 0, 1.4)
			rubble.hidden_vent = vent
	var systems: Array[String] = ["power", "ventilation", "pipes"]
	floor_node.damage_system(systems[_rng.randi_range(0, 2)], float(_rng.randi_range(12, 30)))
	GameManager.day_started.connect(_on_rogue_day)

func setup_new_wing(slots: Array[ApartmentSlot]) -> void:
	for i: int in range(slots.size()):
		var slot: ApartmentSlot = slots[i]
		if (i == 0 and not bool(slot.get_meta("hidden_exit", false))) or (i == 1 and bool(slots[0].get_meta("hidden_exit", false))):
			slot.mark_occupied("")
		else:
			slot.mark_occupied("rubble")
			var rubble := (load(RUBBLE_SCENE_PATH) as PackedScene).instantiate() as RubblePile
			rubble.cost_parts = 2
			rubble.target_slot = slot
			slot.add_child(rubble)

func _on_rogue_day(day: int) -> void:
	if day < 3 or day - _last_anomaly_day < 3:
		return
	if _anomaly_done:
		for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
			for child: Node in node.get_children():
				if child is RubblePile and child.anomalous:
					return
		_anomaly_done = false
	if _rng.randf() > 0.45:
		return
	_reveal_anomaly()
	if _anomaly_done:
		_last_anomaly_day = day

func _reveal_anomaly() -> void:
	if _anomaly_done:
		return
	var floor_node := FloorLayout.get_floor_of(self)
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot := node as ApartmentSlot
		if slot == null or slot.get_floor() != floor_node or not slot.room_is_safe() or slot.built_type != "rubble":
			continue
		for child: Node in slot.get_children():
			var rubble := child as RubblePile
			if rubble == null or is_instance_valid(rubble.hidden_vent):
				continue
			# A changed, still-unexplored apartment; occupied and upgraded rooms are never deleted.
			rubble.cost_parts = 0
			rubble.anomalous = true
			var outcomes: Array[String] = ["supplies", "supplies", "stranger", "threat"]
			rubble.anomaly_kind = outcomes[_rng.randi_range(0, outcomes.size() - 1)]
			rubble.display_name = "Новая странная дверь"
			slot.display_name += " [изменившаяся]"
			var glow := OmniLight3D.new()
			glow.light_color = Color(0.72, 0.18, 0.83)
			glow.light_energy = 0.5
			glow.omni_range = 3.0
			glow.position = Vector3(0, 1.2, 0)
			slot.add_child(glow)
			_anomaly_done = true
			EconomyManager.status_message.emit("После Самосбора одна заваренная квартира изменилась. Проверьте странную дверь.")
			return

func _create_apartment_slots(floor_node: BuildingFloor) -> Array[ApartmentSlot]:
	var result: Array[ApartmentSlot] = []
	for i: int in range(FloorLayout.APARTMENTS.size()):
		var apt: Dictionary = FloorLayout.APARTMENTS[i]
		var slot := StaticBody3D.new()
		slot.name = "ApartmentSlot_%02d" % i
		slot.set_script(load("res://scripts/interactables/apartment_slot.gd"))
		var apartment: ApartmentSlot = slot as ApartmentSlot
		apartment.apartment_index = i
		var center: Vector2 = apt["center"] as Vector2
		apartment.position = Vector3(center.x, 0.0, center.y)
		var size: Vector2 = apt["size"] as Vector2
		apartment.set_meta("small_apartment", size.x <= 6.5)
		apartment.set_meta("apartment_size", size)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(size.x - 0.4, 1.0), 2.0, maxf(size.y - 0.4, 1.0))
		shape.shape = box
		apartment.add_child(shape)
		floor_node.add_child(apartment)
		result.append(apartment)
	return result

func _setup_technical(slot: ApartmentSlot, floor_node: BuildingFloor) -> void:
	slot.mark_occupied("technical")
	var panel_scene: PackedScene = load(SYSTEM_PANEL_SCENE_PATH) as PackedScene
	var system_ids: Array[String] = ["power", "ventilation", "pipes"]
	for i: int in range(system_ids.size()):
		var panel: SystemPanel = panel_scene.instantiate() as SystemPanel
		panel.system_id = system_ids[i]
		panel.target_floor = floor_node
		panel.display_name = "Щитовая: %s" % str(BuildingFloor.SYSTEM_NAMES[system_ids[i]])
		slot.add_child(panel)
		panel.position = Vector3(-1.0 + float(i), 0.0, -1.8) if slot.facility_size != Vector2.ZERO else Vector3(-2.5 + float(i) * 2.5, 0.0, -2.3)
	var chute: TrashChute = load(TRASH_CHUTE_SCENE_PATH).instantiate() as TrashChute
	slot.add_child(chute)
	chute.position = Vector3(0.9, 0.0, 1.8) if slot.facility_size != Vector2.ZERO else Vector3(2.5, 0.0, 2.0)
	var diesel := CSGCylinder3D.new()
	diesel.name = "EmergencyDiesel"
	diesel.radius = 0.55
	diesel.height = 1.1
	diesel.position = Vector3(-0.9, 0.55, 1.8) if slot.facility_size != Vector2.ZERO else Vector3(-2.5, 0.55, 2.0)
	diesel.visible = false
	slot.add_child(diesel)
	floor_node.system_failed.connect(func(system_id: String) -> void:
		if system_id == "power":
			diesel.visible = true
	)
