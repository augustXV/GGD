class_name BaseInitializer
extends Node

const SYSTEM_PANEL_SCENE_PATH := "res://scenes/interactables/system_panel.tscn"
const TRASH_CHUTE_SCENE_PATH := "res://scenes/apartments/trash_chute.tscn"

var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	call_deferred("_generate")

func _generate() -> void:
	_rng.randomize()
	var manager: BuildingManager = get_parent() as BuildingManager
	if manager == null:
		push_warning("BaseInitializer: родитель не BuildingManager.")
		return
	var floors: Array[BuildingFloor] = []
	for child: Node in manager.get_children():
		var floor_node: BuildingFloor = child as BuildingFloor
		if floor_node != null:
			floors.append(floor_node)
	if floors.is_empty():
		return

	for floor_node: BuildingFloor in floors:
		var slots: Array[ApartmentSlot] = _slots_on_floor(floor_node)
		if slots.is_empty():
			continue
		var tech_slot: ApartmentSlot = slots[_rng.randi_range(0, slots.size() - 1)]
		_setup_technical_room(tech_slot, floor_node)


func _slots_on_floor(floor_node: BuildingFloor) -> Array[ApartmentSlot]:
	var slots: Array[ApartmentSlot] = []
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot: ApartmentSlot = node as ApartmentSlot
		if slot != null and slot.get_floor() == floor_node:
			slots.append(slot)
	return slots

func _setup_technical_room(slot: ApartmentSlot, floor_node: BuildingFloor) -> void:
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
