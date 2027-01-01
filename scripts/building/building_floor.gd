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
const EFFECT_TICK: float = 10.0
const LAMP_SHADOW := preload("res://scripts/visual/lamp_shadow.gd")

@export var building_config: BuildingConfig
@export var floor_display_name: String = "Этаж 401"
@export var is_grey_zone: bool = false
@export var systems_enabled: bool = true
@export var auto_build_navmesh: bool = false
@export var procedural_base: bool = false
var generated_regions: Array[Rect2] = []
var home_wing_services: Array[Node] = []
var rogue_builder
var _base_nav_region: NavigationRegion3D
var technical_upgrade: bool = false
@export var has_stairwell_hole: bool = true
@export var systems_config: SystemsConfig

var floor_index: int = 0

var _systems: Dictionary = {"power": 100.0, "ventilation": 100.0, "pipes": 100.0}
var _failed: Dictionary = {"power": false, "ventilation": false, "pipes": false}
var _lights: Array[OmniLight3D] = []
var _floor_active: bool = true
var _saved_collision_states: Dictionary = {}


func _ready() -> void:
	assert(building_config != null, "Не назначен BuildingConfig в BuildingFloor!")
	if systems_config == null:
		systems_config = load(SYSTEMS_CONFIG_PATH) as SystemsConfig
	assert(systems_config != null, "Не найден SystemsConfig: " + SYSTEMS_CONFIG_PATH)
	if procedural_base:
		add_to_group("building_floors")
		rogue_builder = load("res://scripts/building/rogue_base_builder.gd").new()
		generated_regions = rogue_builder.build(self, int(GameManager.current_floor_id))
	_apply_canon_geometry()
	var models := {"ClosetWorkbench/CSGBox3D":"custom_workbench","StatusBoard/CSGBox3D":"custom_console","WardenDesk/DeskVisual":"custom_desk","WardenBoard/BoardVisual":"bunker_fusebox","PneumaticTube/TubeVisual":"bunker_cylinder","AlarmSwitch/AlarmVisual":"bunker_fusebox"}
	for path: String in models:
		preload("res://scripts/visual/prop_visual.gd").replace_csg(get_node_or_null(path) as CSGShape3D, models[path])
	_collect_lights(self)
	if not has_stairwell_hole:
		var hole: CSGBox3D = get_node_or_null("MeshFloor/StairwellHole") as CSGBox3D
		if hole != null:
			hole.queue_free()
	if auto_build_navmesh:
		_build_base_navmesh()
	GameManager.day_started.connect(_on_base_cycle_wear)
	_paint_base_walls()
	if procedural_base:
		var hall := get_node_or_null("MeshFloor") as CSGBox3D
		if hall != null:
			hall.material = load("res://scripts/building/base_surface.gd").floor_material("hall")
		set_meta("coplanar_faces_removed", preload("res://scripts/building/coplanar_face_cleanup.gd").base(self))


func assign_resident_home(resident: ResidentController) -> bool:
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot := node as ApartmentSlot
		if slot == null or slot.get_floor() != self or not slot.room_is_safe() or (slot.built_type not in ["occupied", "housing"] and (not slot.has_fixed_home or slot.built_type in ["rubble", "vent_rubble"])):
			continue
		var count: int = 0
		for child: Node in slot.get_children():
			if child is ResidentController and not child.is_queued_for_deletion():
				count += 1
		if count >= 2:
			continue
		if resident.get_parent() != slot:
			resident.reparent(slot)
		resident.position = slot.home_spawn(count)
		resident.set_home(resident.global_position)
		resident.data.roster_category = "base"
		slot.decorate_resident(resident)
		return true
	return false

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
			wall.size.y = 2.7 if procedural_base else FloorLayout.WALL_HEIGHT
			wall.position.y = wall.size.y * 0.5
	for child: Node in node.get_children():
		_apply_wall_height(child)

func _paint_wall(node: Node, kind: String) -> void:
	if node is CSGBox3D:
		var wall := node as CSGBox3D
		var visual := preload("res://scripts/building/base_surface.gd").wall_visual(wall.size, kind, true)
		visual.position += wall.position
		visual.rotation = wall.rotation
		add_child(visual)
		wall.visible = false
	else:
		WallMaterialLibrary.paint(node, kind)

func _paint_base_walls() -> void:
	for child: Node in get_children():
		var node_name: String = child.name
		if node_name.begins_with("Wall_"):
			_paint_wall(child, "wall_shared_concrete_panel")
		elif node_name.begins_with("CR_") or node_name.begins_with("CL_") or node_name.begins_with("CV_"):
			_paint_wall(child, "wall_base_hallway_teal")
		elif node_name.begins_with("B_") or node_name.begins_with("P_") or node_name.begins_with("IP_"):
			_paint_wall(child, "wall_base_apartment_wallpaper")

func _process(_delta: float) -> void:
	if is_instance_valid(ExpeditionManager.active_sector):
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if is_instance_valid(player):
		var camera: Camera3D = get_viewport().get_camera_3d()
		var direction: Vector3 = camera.global_basis.z if is_instance_valid(camera) else Vector3(1, 1, 1)
		var bounds := Rect2()
		if procedural_base and rogue_builder != null:
			var point := Vector2(player.global_position.x-global_position.x,player.global_position.z-global_position.z)
			for area: Rect2 in rogue_builder.sight_rects:
				if area.has_point(point):
					bounds = area
					break
			if not bounds.has_area():
				for area: Rect2 in generated_regions:
					if minf(area.size.x,area.size.y)>1.1 and area.grow(0.38).has_point(point):
						bounds = area.grow(0.38)
						break
			bounds.position += Vector2(global_position.x,global_position.z)
		preload("res://scripts/building/base_surface.gd").update_wall_fade(player.global_position, direction.normalized(),bounds)

func _on_base_cycle_wear(_day: int) -> void:
	if not systems_enabled or GameManager.is_game_over:
		return
	var maintenance: float = 0.8 if technical_upgrade else 1.0
	_decay_system("power", systems_config.power_decay_per_sec * 60.0 * maintenance)
	_decay_system("ventilation", systems_config.ventilation_decay_per_sec * 60.0 * maintenance)
	_decay_system("pipes", systems_config.pipes_decay_per_sec * 60.0 * maintenance)
	_apply_effects_to_residents()
	_apply_room_facilities()

func _apply_room_facilities() -> void:
	var types: Dictionary = {}
	for node: Node in get_tree().get_nodes_in_group("convertible_rooms"):
		var slot := node as ApartmentSlot
		if slot != null and slot.get_floor() == self:
			types[slot.built_type] = true
	var residents: Array[ResidentController] = []
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident := node as ResidentController
		if resident != null and not resident.on_expedition and resident.get_floor_index() == floor_index:
			residents.append(resident)
	if types.has("lounge") and not is_system_failed("power"):
		for resident: ResidentController in residents:
			resident.apply_social_deltas(0, 2, 0)
	if types.has("laundry") and not is_system_failed("power") and not is_system_failed("pipes"):
		var contaminated := residents.filter(func(resident: ResidentController) -> bool: return resident.contamination > 0)
		if not contaminated.is_empty() and EconomyManager.try_spend({"fuel": 1}):
			for resident: ResidentController in contaminated:
				resident.apply_social_deltas(0, 0, -2)
			EconomyManager.status_message.emit("Прачечная: одежда очищена от осевшего фона.")
	if types.has("sewing"):
		residents.sort_custom(func(a: ResidentController, b: ResidentController) -> bool: return a.sanity < b.sanity)
		if not residents.is_empty() and residents[0].sanity < 90 and EconomyManager.try_spend({"parts": 1}):
			for i: int in range(mini(2, residents.size())):
				residents[i].apply_social_deltas(0, 3, 0)
			EconomyManager.status_message.emit("Швейная: одежда двух жильцов приведена в порядок.")

func setup_floor(index: int) -> void:
	floor_index = index

func update_visibility(active_camera_floor: int) -> void:
	# Скрываем этажи строго выше активного, чтобы потолки не закрывали обзор,
	# но оставляем видимыми текущий и нижние этажи (для обзора в лестничный пролёт).
	visible = (floor_index <= active_camera_floor)

func set_floor_active(active: bool) -> void:
	visible = active
	process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	if _floor_active == active:
		return
	_floor_active = active
	if not active:
		_suspend_collisions(self)
		return
	# Restore each collider's own previous state, never turn decorative CSG into solid walls.
	for id: int in _saved_collision_states:
		if not is_instance_id_valid(id):
			continue
		var node := instance_from_id(id) as Node
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if node is CSGShape3D:
			node.use_collision = bool(_saved_collision_states[id])
		elif node is CollisionShape3D:
			node.set_deferred("disabled", bool(_saved_collision_states[id]))
	_saved_collision_states.clear()
	for node: Node in get_tree().get_nodes_in_group("blast_doors"):
		if node is BlastDoor and FloorLayout.get_floor_of(node) == self:
			node.sync_after_floor_activation()

func _suspend_collisions(node: Node) -> void:
	if node is CSGShape3D:
		_saved_collision_states[node.get_instance_id()] = node.use_collision
		node.use_collision = false
	elif node is CollisionShape3D:
		_saved_collision_states[node.get_instance_id()] = node.disabled
		node.set_deferred("disabled", true)
	for child: Node in node.get_children():
		_suspend_collisions(child)


func get_system_value(system_id: String) -> float:
	return float(_systems.get(system_id, 0.0))

func is_system_failed(system_id: String) -> bool:
	return bool(_failed.get(system_id, false)) or (procedural_base and not GameManager.district.home_system_available(system_id))

func reveal_masonry(side := 0) -> void:
	for gate in get_tree().get_nodes_in_group("base_expansion_gates"):
		if gate.target_floor == self and gate.stage == 1 and not gate.discovered and (side == 0 or side == gate.side):
			gate.reveal()
			return

func repair_system(system_id: String, amount: float) -> void:
	if not _systems.has(system_id):
		return
	if procedural_base and amount > 0 and get_system_value(system_id) < 100:
		reveal_masonry()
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
			if not child.is_in_group("hand_lights") and not child.get_parent() is CharacterBody3D:
				LAMP_SHADOW.configure(child)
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
	for node: Node in get_tree().get_nodes_in_group("trash_chutes"):
		var chute: TrashChute = node as TrashChute
		if chute != null and chute.is_broken and FloorLayout.get_floor_of(chute) == self:
			d_contam += roundi(chute.config.chute_broken_contamination_per_sec * EFFECT_TICK)
	if d_sanity == 0 and d_contam == 0 and d_hunger == 0:
		return
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident: ResidentController = node as ResidentController
		if resident != null and not resident.on_expedition and resident.get_floor_index() == floor_index:
			var sanity_delta: int = d_sanity
			if d_sanity < 0 and resident.data != null:
				sanity_delta = roundi(float(d_sanity) * resident.data.darkness_sanity_mult)
			resident.apply_social_deltas(d_hunger, sanity_delta, d_contam)

func has_housing() -> bool:
	return _find_housing() != null

func get_housing_hunger_mult() -> float:
	var housing: ApartmentSlot = _find_housing()
	if housing == null:
		return 1.0
	return housing.config.housing_hunger_mult * (0.8 if housing.upgrade_level > 0 else 1.0)

func get_housing_position() -> Vector3:
	var housing: ApartmentSlot = _find_housing()
	return housing.global_position if housing != null else global_position

func get_housing_rest_threshold() -> int:
	var housing: ApartmentSlot = _find_housing()
	return housing.config.housing_rest_sanity_threshold if housing != null else 0

func _find_housing() -> ApartmentSlot:
	for node: Node in get_tree().get_nodes_in_group("convertible_rooms"):
		var slot: ApartmentSlot = node as ApartmentSlot
		if slot != null and slot.built_type == "housing" and slot.get_floor() == self and slot.room_is_safe():
			return slot
	return null

func _build_base_navmesh() -> void:
	var regions: Array[Rect2] = generated_regions if procedural_base else FloorLayout.nav_regions()
	var exclusions: Array[Rect2] = []
	if has_stairwell_hole:
		exclusions.append(FloorLayout.STAIR_RECT)
	for service in home_wing_services:
		if service.route_closed:
			exclusions.append(Rect2(service.seam - 0.26, service.seal_z - service.seal_width * 0.5 - 0.25, 0.52, service.seal_width + 0.5))
	var cells: Array[Rect2] = NavGrid.from_regions(regions, exclusions)
	if not is_instance_valid(_base_nav_region):
		_base_nav_region = NavigationRegion3D.new()
		add_child(_base_nav_region)
	_base_nav_region.navigation_mesh = NavGrid.to_mesh(cells, FloorLayout.NAV_Y)

func expand_rogue_wing(side: int, stage: int) -> void:
	if not procedural_base or rogue_builder == null:
		return
	var seam_position := Vector3(side * (6.0 + float(rogue_builder._wing_lengths.get(side, 0.0))), 0, 0)
	for gate in get_tree().get_nodes_in_group("base_expansion_gates"):
		if gate.target_floor == self and gate.side == side and gate.stage == stage:
			seam_position = gate.position
			break
	var new_slots: Array[ApartmentSlot] = rogue_builder.expand(side, stage)
	if new_slots.is_empty():
		return
	var service := preload("res://scripts/interactables/home_wing_service.gd").new()
	service.floor_node = self
	service.side = side
	service.stage = stage
	service.seam = seam_position.x
	service.seal_z = seam_position.z
	service.seal_width = 3.4 if stage == 1 else 1.25
	service.position = Vector3(seam_position.x + side * 1.7, 0, -1.45 if stage == 1 else signf(seam_position.z) * 1.45)
	service.slots = new_slots
	home_wing_services.append(service)
	for primary in new_slots:
		for room in primary.get_parent().get_children():
			if room is ApartmentSlot:
				room.wing_service = service
	add_child(service)
	set_meta("coplanar_faces_removed", preload("res://scripts/building/coplanar_face_cleanup.gd").base(self))
	generated_regions = rogue_builder.get_regions()
	var generator := get_node_or_null("FloorLayoutGenerator") as FloorLayoutGenerator
	if generator != null:
		generator.setup_new_wing(new_slots)
		if stage == 1:
			for gate in get_tree().get_nodes_in_group("base_expansion_gates"):
				if gate.target_floor == self and gate.side == side and gate.stage == 2:
					for primary in new_slots:
						if not bool(primary.get_meta("hidden_exit", false)):
							continue
						for child in primary.get_children():
							if child is RubblePile:
								child.cleared.connect(gate.reveal, CONNECT_ONE_SHOT)
	_lights.clear()
	_collect_lights(self)
	_update_lights()
	_build_base_navmesh()
	EconomyManager.status_message.emit("Новое крыло открыто: %d квартир доступны для освоения." % new_slots.size())

func rebuild_wing_navigation() -> void:
	_build_base_navmesh()

func can_start_wing_patrol() -> bool:
	for service in home_wing_services:
		if service.failure or service.evacuating:
			return false
	return true

func can_expand_wing(side: int, stage: int) -> bool:
	if stage == 1:
		return can_start_wing_patrol()
	for service in home_wing_services:
		if service.side == side and service.stage == stage - 1:
			return service.usable()
	return false

func can_dispatch_to(point: Vector3) -> bool:
	for service in home_wing_services:
		if service.contains(point) and not service.usable():
			return false
	return true

func wing_evacuation_target(point: Vector3, home: Vector3 = Vector3.INF) -> Vector3:
	for service in home_wing_services:
		if (service.evacuating and service.contains(point)) or ((service.evacuating or service.route_closed) and home != Vector3.INF and service.contains(home)):
			return to_global(Vector3(service.side * 3.2, 0, 0))
	return Vector3.INF

func wing_work_target(resident: ResidentController) -> Vector3:
	for service in home_wing_services:
		if service.work_accessible() and service.maintenance_requested and service.worker_id == resident.get_instance_id():
			return service.work_position()
	return Vector3.INF

func complete_wing_work(resident: ResidentController) -> void:
	for service in home_wing_services:
		if service.worker_arrived(resident):
			return

func settle_wing_housing(slot: ApartmentSlot) -> bool:
	if not slot.has_fixed_home or not slot.room_is_safe():
		return false
	for candidate in get_tree().get_nodes_in_group("residents"):
		var resident := candidate as ResidentController
		if resident == null or resident.on_expedition or FloorLayout.get_floor_of(resident) != self:
			continue
		var old := resident.get_parent() as ApartmentSlot
		if old == null or old == slot:
			continue
		var occupants := 0
		for child in old.get_children():
			if child is ResidentController:
				occupants += 1
		if occupants < 2:
			continue
		resident.reparent(slot)
		resident.position = slot.home_spawn(0)
		resident.set_home(resident.global_position)
		slot.decorate_resident(resident)
		return true
	return false