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
	_rng.randomize()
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
			resident.position = Vector3(float(j) * 1.4 - 1.4, 0.1, 1.6)
			resident.set_home(resident.global_position)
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
		panel.position = Vector3(-2.5 + float(i) * 2.5, 0.0, -2.3)
	var chute: TrashChute = load(TRASH_CHUTE_SCENE_PATH).instantiate() as TrashChute
	slot.add_child(chute)
	chute.position = Vector3(2.5, 0.0, 2.0)
	var diesel := CSGCylinder3D.new()
	diesel.name = "EmergencyDiesel"
	diesel.radius = 0.55
	diesel.height = 1.1
	diesel.position = Vector3(-2.5, 0.55, 2.0)
	diesel.visible = false
	slot.add_child(diesel)
	floor_node.system_failed.connect(func(system_id: String) -> void:
		if system_id == "power":
			diesel.visible = true
	)
