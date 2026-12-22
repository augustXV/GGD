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
	slots.shuffle()

	var idx: int = 0
	for i: int in range(config.tech_rooms):
		if idx >= slots.size():
			break
		_setup_technical(slots[idx], floor_node)
		idx += 1

	var pool: Array[Resource] = config.resident_pool.duplicate()
	pool.shuffle()
	var resident_scene: PackedScene = load(RESIDENT_SCENE_PATH) as PackedScene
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
