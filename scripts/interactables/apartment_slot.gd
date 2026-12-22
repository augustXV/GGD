class_name ApartmentSlot
extends InteractableBase

const CONFIG_PATH := "res://data/default_apartment_config.tres"
const INTERIOR_SCENES: Dictionary = {
	"housing": "res://scenes/apartments/interior_housing.tscn",
	"farm": "res://scenes/apartments/interior_farm.tscn",
	"workshop": "res://scenes/apartments/interior_workshop.tscn",
	"medbay": "res://scenes/apartments/interior_medbay.tscn",
	"storage": "res://scenes/apartments/interior_storage.tscn",
}

@export var apartment_index: int = 0

var built_type: String = ""
var config: ApartmentConfig

var _floor: BuildingFloor = null

func _ready() -> void:
	add_to_group("apartment_slots")
	config = load(CONFIG_PATH) as ApartmentConfig
	assert(config != null, "Не найден ApartmentConfig: " + CONFIG_PATH)
	_floor = FloorLayout.get_floor_of(self)

func get_floor() -> BuildingFloor:
	return _floor

func get_prompt_text() -> String:
	if built_type == "":
		return "[SPACE] Оборудовать квартиру: %s" % display_name
	if built_type == "technical":
		return "Техническая щитовая (занято)"
	if built_type == "vent_rubble":
		return "Завал с вентиляционной решёткой (занято)"
	return "%s (%s)" % [str(config.type_names.get(built_type, built_type)), display_name]

func interact(_actor: Node3D) -> void:
	if built_type != "":
		EconomyManager.status_message.emit("Эта квартира уже занята.")
		return
	var overlay: ApartmentOverlay = get_tree().get_first_node_in_group("apartment_overlay") as ApartmentOverlay
	if overlay != null:
		overlay.open_for(self)

func mark_occupied(type_name: String) -> void:
	built_type = type_name
	_notify_prompt_updated()

func build(type_name: String) -> bool:
	if built_type != "":
		return false
	if not INTERIOR_SCENES.has(type_name):
		return false
	var cost: Dictionary = config.build_costs.get(type_name, {})
	if not cost.is_empty() and not EconomyManager.try_spend(cost):
		EconomyManager.status_message.emit("Не хватает ресурсов: %s" % EconomyManager.format_bundle(cost))
		return false
	built_type = type_name
	var packed: PackedScene = load(str(INTERIOR_SCENES[type_name])) as PackedScene
	var interior: Node3D = packed.instantiate() as Node3D
	add_child(interior)
	_configure_machines(interior)
	var interior_wall: String = "wall_base_apartment_wallpaper"
	match type_name:
		"farm":
			interior_wall = "wall_base_mushroom_tile"
		"medbay":
			interior_wall = "wall_base_medbay_mint"
		"workshop", "storage":
			interior_wall = "wall_shared_concrete_panel"
	WallMaterialLibrary.paint(interior, interior_wall)
	_apply_build_effects(type_name)
	_notify_prompt_updated()
	EconomyManager.status_message.emit("Квартира оборудована: %s" % str(config.type_names.get(type_name, type_name)))
	return true

func _configure_machines(interior: Node3D) -> void:
	for child: Node in interior.get_children():
		var station: ProductionStation = child as ProductionStation
		if station == null:
			continue
		match station.display_name:
			"Грибная ферма":
				station.input_cost = config.farm_input.duplicate()
				station.output_items = config.farm_output.duplicate()
			"Верстак (детали)":
				station.input_cost = config.workshop_parts_input.duplicate()
				station.output_items = config.workshop_parts_output.duplicate()
			"Верстак (патроны)":
				station.input_cost = config.workshop_ammo_input.duplicate()
				station.output_items = config.workshop_ammo_output.duplicate()
			"Химблок":
				station.input_cost = config.medbay_input.duplicate()
				station.output_items = config.medbay_output.duplicate()

func _apply_build_effects(type_name: String) -> void:
	if type_name == "storage":
		EconomyManager.add_storage_bonus(config.storage_cap_bonus)
		_reinforce_wing_doors()

func _reinforce_wing_doors() -> void:
	if _floor == null:
		return
	var wing_sign: float = signf(global_position.x)
	for node: Node in get_tree().get_nodes_in_group("blast_doors"):
		var door: BlastDoor = node as BlastDoor
		if door == null or FloorLayout.get_floor_of(door) != _floor:
			continue
		if signf(door.global_position.x) != wing_sign:
			continue
		door.max_hp += config.post_door_hp_bonus
		door.current_hp += config.post_door_hp_bonus
		door._notify_prompt_updated()
