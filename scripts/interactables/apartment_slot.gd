class_name ApartmentSlot
extends InteractableBase

const ROOM_CATALOG := preload("res://scripts/building/base_room_catalog.gd")
const CONFIG_PATH := "res://data/default_apartment_config.tres"
const INTERIOR_SCENES: Dictionary = {
	"housing": "res://scenes/apartments/interior_housing.tscn",
	"farm": "res://scenes/apartments/interior_farm.tscn",
	"workshop": "res://scenes/apartments/interior_workshop.tscn",
	"medbay": "res://scenes/apartments/interior_medbay.tscn",
	"storage": "res://scenes/apartments/interior_storage.tscn",
}

@export var apartment_index: int = 0
var layout_series: String = ""
var layout_variant: String = ""
var upgrade_level: int = 0
var upgrade_pending: bool = false
var layout_rooms: int = 0
var layout_area: float = 0.0
var facility_size: Vector2 = Vector2.ZERO
var room_index: int = 0
var is_technical_bay: bool = false
var has_fixed_home: bool = false
var home_local: Vector3 = Vector3.ZERO

var wing_service: Node = null
var built_type: String = ""
var config: ApartmentConfig

var _floor: BuildingFloor = null

func _ready() -> void:
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	if is_technical_bay:
		add_to_group("technical_slots")
	elif room_index == 0:
		add_to_group("apartment_slots")
	if not is_technical_bay:
		add_to_group("convertible_rooms")
	config = load(CONFIG_PATH) as ApartmentConfig
	assert(config != null, "Не найден ApartmentConfig: " + CONFIG_PATH)
	_floor = FloorLayout.get_floor_of(self)
	GameManager.day_started.connect(_complete_upgrade)

func get_floor() -> BuildingFloor:
	return _floor

func type_choices() -> Array[String]:
	var result: Array[String] = []
	for key: String in INTERIOR_SCENES:
		result.append(key)
	for key: String in ROOM_CATALOG.ROOMS:
		result.append(key)
	return result

func type_title(kind: String) -> String:
	if ROOM_CATALOG.ROOMS.has(kind):
		return str(ROOM_CATALOG.ROOMS[kind].title)
	return str(config.type_names.get(kind, kind))

func build_cost(kind: String) -> Dictionary:
	if ROOM_CATALOG.ROOMS.has(kind):
		return ROOM_CATALOG.ROOMS[kind].cost
	return config.build_costs.get(kind, {})

func home_spawn(index: int) -> Vector3:
	if has_fixed_home:
		return home_local + Vector3(-0.46 + float(index) * 0.92, 0.0, 0.0)
	return Vector3(-0.65 + float(index) * 1.3, 0.1, 0.8)

func room_is_safe() -> bool:
	return not is_instance_valid(wing_service) or (wing_service.usable() and _floor.can_dispatch_to(global_position))

func room_can_build() -> bool:
	return room_is_safe() and (built_type == "" or (has_fixed_home and built_type == "occupied"))

func get_prompt_text() -> String:
	if not room_is_safe():
		return "Контур не обследован, не герметичен или изолирован. Проверьте насосную."
	if built_type=="armory": return "[SPACE] Оружейный верстак"
	if room_can_build():
		return "[SPACE] Оборудовать квартиру: %s" % display_name
	if built_type == "technical" and can_upgrade():
		return "[SPACE] Улучшить технический узел"
	if built_type == "technical":
		return "Техническая щитовая (занято)"
	if built_type == "vent_rubble":
		return "Завал с вентиляционной решёткой (занято)"
	if can_upgrade():
		return "[SPACE] Улучшить %s (%s)" % [type_title(built_type), display_name]
	return "%s (%s)%s" % [type_title(built_type), display_name, " | улучшено" if upgrade_level > 0 else (" | в работе" if upgrade_pending else "")]

func interact(_actor: Node3D) -> void:
	if built_type=="armory":
		Armory.open_bench()
		return
	if not room_can_build() and not can_upgrade():
		EconomyManager.status_message.emit("Эта квартира уже занята.")
		return
	var overlay: ApartmentOverlay = get_tree().get_first_node_in_group("apartment_overlay") as ApartmentOverlay
	if overlay != null:
		overlay.open_for(self)

func mark_occupied(type_name: String) -> void:
	built_type = type_name
	refresh_dressing()
	_notify_prompt_updated()

func refresh_dressing() -> void:
	var unpacked := get_node_or_null("Unpacked") as Node3D
	if unpacked:
		unpacked.visible = built_type in ["","occupied"] and not get_children().any(func(child: Node): return child.has_meta("furnishing"))

func build(type_name: String, inherited: bool = false) -> bool:
	if type_name=="armory" and Armory.station(): return false
	if not room_can_build():
		return false
	for item in get_children():
		if item.has_meta("furnishing"):
			EconomyManager.status_message.emit("Сначала уберите мебель [U]")
			return false
	if not type_name in type_choices():
		return false
	var cost: Dictionary = build_cost(type_name)
	if not inherited and not cost.is_empty() and not EconomyManager.try_spend(cost):
		EconomyManager.status_message.emit("Не хватает ресурсов: %s" % EconomyManager.format_bundle(cost))
		return false
	built_type = type_name
	refresh_dressing()
	var interior: Node3D
	if ROOM_CATALOG.ROOMS.has(type_name):
		interior = ROOM_CATALOG.make_interior(type_name)
	else:
		var packed := load(str(INTERIOR_SCENES[type_name])) as PackedScene
		interior = packed.instantiate() as Node3D
		var models := {"housing":["bunker_cot","bunker_cot","bunker_cot"],"farm":["custom_planter"],"workshop":["custom_workbench","custom_workbench"],"medbay":["bunker_cabinet","bunker_cot"],"storage":["bunker_shelf","bunker_shelf","bunker_crate","bunker_crate"]}
		var shapes := interior.find_children("*", "CSGBox3D", true, false)
		var visual_keys: Array = models.get(type_name, [])
		for i in mini(shapes.size(), visual_keys.size()):
			preload("res://scripts/visual/prop_visual.gd").replace_csg(shapes[i], visual_keys[i])
			ROOM_CATALOG.dress_station(shapes[i],visual_keys[i],i)
	if facility_size != Vector2.ZERO:
		# Doors of the new apartments are on -Z. Workstations face the entrance from the far wall.
		interior.rotation.y = PI
		interior.scale = Vector3(minf(1.0, (facility_size.x - 0.6) / 6.0), 1.0, minf(1.0, (facility_size.y - 0.6) / 5.0))
	add_child(interior)
	_configure_machines(interior)
	_apply_build_effects(type_name)
	AudioManager.play_sfx("ui_confirm",-8.0)
	if type_name == "housing" and is_instance_valid(wing_service):
		_floor.settle_wing_housing(self)
	_notify_prompt_updated()
	EconomyManager.status_message.emit("Квартира оборудована: %s" % type_title(type_name))
	return true

func upgrade_module_id() -> String:
	if ROOM_CATALOG.ROOMS.has(built_type):
		return str(ROOM_CATALOG.ROOMS[built_type].module)
	match built_type:
		"farm": return "seed_box"
		"workshop": return "motor"
		"medbay": return "medical_kit"
		"technical": return "filter"
		"housing", "occupied", "storage": return "mounting_kit"
	return ""

func can_upgrade() -> bool:
	if built_type=="armory": return false
	return room_is_safe() and upgrade_level == 0 and not upgrade_pending and not upgrade_module_id().is_empty()

func upgrade_cost() -> Dictionary:
	return {"parts": 2, "fuel": 1}

func request_upgrade() -> bool:
	if not can_upgrade() or GameManager.current_phase != GameManager.Phase.DAY or ExpeditionManager.is_expedition_active:
		return false
	var module_id: String = upgrade_module_id()
	if not EconomyManager.has_module(module_id) or not EconomyManager.try_spend(upgrade_cost()):
		return false
	EconomyManager.spend_module(module_id)
	upgrade_pending = true
	_notify_prompt_updated()
	EconomyManager.status_message.emit("Улучшение помещения заказано на следующий цикл.")
	return true

func _complete_upgrade(_day: int) -> void:
	if not upgrade_pending:
		return
	upgrade_pending = false
	upgrade_level = 1
	for node: Node in find_children("*", "ProductionStation", true, false):
		var station := node as ProductionStation
		if station == null:
			continue
		for key: String in station.output_items.keys():
			station.output_items[key] = int(station.output_items[key]) + (2 if key == "food" else 1)
		station._notify_prompt_updated()
	match built_type:
		"storage":
			EconomyManager.add_storage_bonus(10)
		"technical":
			if is_instance_valid(_floor):
				_floor.technical_upgrade = true
		"housing", "occupied":
			for node: Node in get_children():
				var resident := node as ResidentController
				if resident != null:
					resident.apply_social_deltas(0, 10, 0)
	var prop := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.55, 0.8, 0.35)
	prop.mesh = mesh
	prop.position = Vector3(-0.9, 0.4, 1.9)
	prop.material_override = WallMaterialLibrary.get_material("wall_shared_utility_pipes")
	add_child(prop)
	if preload("res://scripts/visual/prop_visual.gd").mount(self, "bunker_toolbox", prop.position, mesh.size) != null:
		prop.hide()
	_notify_prompt_updated()
	EconomyManager.status_message.emit("Помещение улучшено: " + display_name)

func decorate_resident(resident: ResidentController) -> void:
	if resident.data == null:
		return
	var key: String = resident.data.default_dialogue_id
	if has_node("Personal_" + key):
		return
	var props := Node3D.new()
	props.name = "Personal_" + key
	var index: int = get_child_count() % 3
	props.position = (home_local + Vector3(-0.55 + 0.24 * index, -0.1, 1.05)) if has_fixed_home else Vector3(-0.95 + 0.28 * index, 0, -1.45)
	add_child(props)
	var color := Color(0.45, 0.32, 0.18)
	var count: int = 2
	var size := Vector3(0.4, 0.16, 0.25)
	match key:
		"semyonich_intro", "zhora_intro", "vitya_intro", "payalnik_intro":
			color = Color(0.31, 0.42, 0.45)
			size = Vector3(0.38, 0.24, 0.27)
			count = 3
		"kovalev_intro", "marina_intro":
			color = Color(0.64, 0.69, 0.58)
			size = Vector3(0.25, 0.18, 0.25)
			count = 3
		"ignaty_intro":
			color = Color(0.72, 0.58, 0.25)
			size = Vector3(0.12, 0.44, 0.12)
			count = 3
		"demid_intro":
			color = Color(0.4, 0.4, 0.38)
			size = Vector3(0.38, 0.38, 0.38)
			count = 2
		"anya_intro", "klava_intro", "arkasha_intro":
			color = Color(0.55, 0.42, 0.25)
			size = Vector3(0.32, 0.07, 0.24)
			count = 4
		"zoya_intro", "narek_intro", "nyura_intro", "valya_intro":
			color = Color(0.26, 0.42, 0.18)
			size = Vector3(0.27, 0.28, 0.27)
			count = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	for i in range(count):
		var visual := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		visual.mesh = mesh
		visual.material_override = mat
		visual.position = Vector3(i * 0.025 if count == 4 else i * (size.x + 0.025), size.y * (i + 0.5) if count == 4 else size.y * 0.5, 0.025 * (i % 2))
		props.add_child(visual)
		var item_key := "bunker_papers" if count == 4 else ("bunker_medkit" if key in ["kovalev_intro","marina_intro"] else ("bunker_toolbox" if key in ["semyonich_intro","zhora_intro","vitya_intro","payalnik_intro"] else ("bunker_jar" if key == "ignaty_intro" else ("bunker_ammo_can" if key == "demid_intro" else "bunker_food_can"))))
		if preload("res://scripts/visual/prop_visual.gd").mount(props, item_key, visual.position, size) != null:
			visual.hide()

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
