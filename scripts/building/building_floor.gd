class_name BuildingFloor
extends Node3D

signal system_changed(system_id: String, value: float)
signal system_failed(system_id: String)

const SYSTEM_NAMES := {
	"power": "Электросеть",
	"ventilation": "Вентиляция",
	"pipes": "Трубопровод",
}
const SYSTEMS_CONFIG_PATH := "res://data/default_systems_config.tres"
const FLOOR_LAYOUT_CONFIG_PATH := "res://data/default_floor_layout_config.tres"
const EFFECT_TICK: float = 5.0

@export var building_config: BuildingConfig
@export var floor_display_name: String = "Этаж 401"
@export var is_grey_zone: bool = false
@export var systems_enabled: bool = true
@export var auto_build_navmesh: bool = false
@export var has_stairwell_hole: bool = true
@export var systems_config: SystemsConfig

var floor_index: int = 0

var _systems: Dictionary = {"power": 100.0, "ventilation": 100.0, "pipes": 100.0}
var _failed: Dictionary = {"power": false, "ventilation": false, "pipes": false}
var _lights: Array[OmniLight3D] = []
var _effect_accumulator: float = 0.0

func _ready() -> void:
	assert(building_config != null, "Не назначен BuildingConfig в BuildingFloor!")
	if systems_config == null:
		systems_config = load(SYSTEMS_CONFIG_PATH) as SystemsConfig
	assert(systems_config != null, "Не найден SystemsConfig: " + SYSTEMS_CONFIG_PATH)
	_apply_canon_geometry()
	_collect_lights(self)
	if not has_stairwell_hole:
		var hole: CSGBox3D = get_node_or_null("MeshFloor/StairwellHole") as CSGBox3D
		if hole != null:
			hole.queue_free()
	if auto_build_navmesh:
		_build_base_navmesh()
	_paint_base_walls()

func _apply_canon_geometry() -> void:
	for child: Node in get_children():
		_apply_wall_height(child)

func _apply_wall_height(node: Node) -> void:
	if node is CSGBox3D:
		var wall: CSGBox3D = node as CSGBox3D
		var name: String = wall.name
		if name.begins_with("Wall_") or name.begins_with("B_") or name.begins_with("P_") or \
		name.begins_with("IP") or name.begins_with("CL_") or name.begins_with("CR_") or \
		name.begins_with("CV_"):
			wall.position.y = 1.8
			wall.size.y = FloorLayout.WALL_HEIGHT
	for child: Node in node.get_children():
		_apply_wall_height(child)

func _paint_base_walls() -> void:
	for child: Node in get_children():
		var node_name: String = child.name
		if node_name.begins_with("Wall_"):
			WallMaterialLibrary.paint(child, "wall_shared_concrete_panel")
		elif node_name.begins_with("CR_") or node_name.begins_with("CL_") or node_name.begins_with("CV_"):
			WallMaterialLibrary.paint(child, "wall_base_hallway_teal")
		elif node_name.begins_with("B_") or node_name.begins_with("P_") or node_name.begins_with("IP_"):
			WallMaterialLibrary.paint(child, "wall_base_apartment_wallpaper")

func _process(delta: float) -> void:
	if GameManager.is_game_over or not systems_enabled:
		return
	_decay_system("power", systems_config.power_decay_per_sec * delta)
	_decay_system("ventilation", systems_config.ventilation_decay_per_sec * delta)
	_decay_system("pipes", systems_config.pipes_decay_per_sec * delta)

	_effect_accumulator += delta
	if _effect_accumulator >= EFFECT_TICK:
		_effect_accumulator -= EFFECT_TICK
		_apply_effects_to_residents()

func setup_floor(index: int) -> void:
	floor_index = index

func update_visibility(active_camera_floor: int) -> void:
	# Скрываем этажи строго выше активного, чтобы потолки не закрывали обзор,
	# но оставляем видимыми текущий и нижние этажи (для обзора в лестничный пролёт).
	visible = (floor_index <= active_camera_floor)

func set_floor_active(active: bool) -> void:
	visible = active
	process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	_toggle_collisions_recursive(self, active)

func _toggle_collisions_recursive(node: Node, enabled: bool) -> void:
	if node is CSGShape3D:
		(node as CSGShape3D).use_collision = enabled
	elif node is CollisionShape3D:
		(node as CollisionShape3D).set_deferred("disabled", not enabled)
	for child: Node in node.get_children():
		_toggle_collisions_recursive(child, enabled)


func get_system_value(system_id: String) -> float:
	return float(_systems.get(system_id, 0.0))

func is_system_failed(system_id: String) -> bool:
	return bool(_failed.get(system_id, false))

func repair_system(system_id: String, amount: float) -> void:
	if not _systems.has(system_id):
		return
	_systems[system_id] = clampf(get_system_value(system_id) + amount, 0.0, 100.0)
	if get_system_value(system_id) > 0.0 and bool(_failed[system_id]):
		_failed[system_id] = false
		_update_lights()
		EconomyManager.status_message.emit("%s: %s восстановлена" % [floor_display_name, str(SYSTEM_NAMES[system_id])])
	system_changed.emit(system_id, get_system_value(system_id))

func damage_system(system_id: String, amount: float) -> void:
	if not _systems.has(system_id):
		return
	_systems[system_id] = clampf(get_system_value(system_id) - amount, 0.0, 100.0)
	_check_failure(system_id)
	system_changed.emit(system_id, get_system_value(system_id))

func _decay_system(system_id: String, amount: float) -> void:
	_systems[system_id] = clampf(get_system_value(system_id) - amount, 0.0, 100.0)
	_check_failure(system_id)

func _check_failure(system_id: String) -> void:
	if get_system_value(system_id) <= 0.0 and not bool(_failed[system_id]):
		_failed[system_id] = true
		_update_lights()
		system_failed.emit(system_id)
		EconomyManager.status_message.emit("АВАРИЯ на этаже %s: отказ системы «%s»!" % [floor_display_name, str(SYSTEM_NAMES[system_id])])

func _update_lights() -> void:
	var power_ok: bool = not is_system_failed("power")
	for light: OmniLight3D in _lights:
		light.visible = power_ok

func _collect_lights(node: Node) -> void:
	for child: Node in node.get_children():
		if child is OmniLight3D:
			_lights.append(child as OmniLight3D)
		_collect_lights(child)

func _apply_effects_to_residents() -> void:
	var cycle: CycleConfig = GameManager.config
	var d_sanity: int = 0
	var d_contam: int = 0
	var d_hunger: int = 0
	if is_system_failed("power"):
		d_sanity -= roundi(systems_config.no_power_sanity_per_sec * EFFECT_TICK)
		d_contam += roundi(cycle.no_light_contamination_per_sec * EFFECT_TICK)
	if is_system_failed("ventilation"):
		d_contam += roundi(systems_config.no_vent_contamination_per_sec * EFFECT_TICK)
	if is_system_failed("pipes"):
		d_hunger -= roundi(systems_config.broken_pipes_hunger_per_sec * EFFECT_TICK)
	if is_grey_zone:
		d_contam += roundi(cycle.grey_zone_contamination_per_sec * EFFECT_TICK)
	var housing: ApartmentSlot = _find_housing()
	if housing != null:
		d_sanity += housing.config.housing_sanity_per_tick
		var layout_cfg: FloorLayoutConfig = load(FLOOR_LAYOUT_CONFIG_PATH) as FloorLayoutConfig
		if layout_cfg != null:
			d_sanity += layout_cfg.spacious_sanity_per_tick
	for node: Node in get_tree().get_nodes_in_group("trash_chutes"):
		var chute: TrashChute = node as TrashChute
		if chute != null and chute.is_broken and FloorLayout.get_floor_of(chute) == self:
			d_contam += roundi(chute.config.chute_broken_contamination_per_sec * EFFECT_TICK)
	if d_sanity == 0 and d_contam == 0 and d_hunger == 0:
		return
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident != null and resident.get_floor_index() == floor_index:
			var sanity_delta: int = d_sanity
			if d_sanity < 0 and resident.data != null:
				sanity_delta = roundi(float(d_sanity) * resident.data.darkness_sanity_mult)
			resident.apply_social_deltas(d_hunger, sanity_delta, d_contam)

func has_housing() -> bool:
	return _find_housing() != null

func get_housing_hunger_mult() -> float:
	var housing: ApartmentSlot = _find_housing()
	return housing.config.housing_hunger_mult if housing != null else 1.0

func get_housing_position() -> Vector3:
	var housing: ApartmentSlot = _find_housing()
	return housing.global_position if housing != null else global_position

func get_housing_rest_threshold() -> int:
	var housing: ApartmentSlot = _find_housing()
	return housing.config.housing_rest_sanity_threshold if housing != null else 0

func _find_housing() -> ApartmentSlot:
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot: ApartmentSlot = node as ApartmentSlot
		if slot != null and slot.built_type == "housing" and slot.get_floor() == self:
			return slot
	return null

func _build_base_navmesh() -> void:
	var cells: Array[Rect2] = NavGrid.from_regions(FloorLayout.nav_regions(), [FloorLayout.STAIR_RECT])
	var region := NavigationRegion3D.new()
	region.navigation_mesh = NavGrid.to_mesh(cells, FloorLayout.NAV_Y)
	add_child(region)
