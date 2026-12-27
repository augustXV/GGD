class_name HomeWingService
extends InteractableBase

const DOOR_SCENE := preload("res://scenes/interactables/blast_door.tscn")
const SEAL_SCRIPT := preload("res://scripts/interactables/home_wing_seal.gd")
var floor_node: BuildingFloor
var side := 1
var stage := 1
var seam := 0.0
var seal_z := 0.0
var seal_width := 3.4
var state := 0
var health := 100
var route_closed := false
var evacuating := false
var failure := false
var seal_testing := false
var worker_id := 0
var maintenance_requested := false
var door: BlastDoor
var slots: Array[ApartmentSlot] = []

func _ready() -> void:
	add_to_group("home_wing_services")
	display_name = "Насосная крыла %s-%d" % ["П" if side > 0 else "Л", stage]
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8, 1.3, 0.7)
	shape.shape = box
	shape.position.y = 0.65
	add_child(shape)
	var mesh := MeshInstance3D.new()
	var model := BoxMesh.new()
	model.size = box.size
	mesh.mesh = model
	mesh.position.y = 0.65
	mesh.material_override = WallMaterialLibrary.get_material("wall_shared_utility_pipes", false)
	add_child(mesh)
	if preload("res://scripts/visual/prop_visual.gd").mount(self, "custom_console", mesh.position, (mesh.mesh as BoxMesh).size) != null:
		mesh.hide()
	var label := Label3D.new()
	label.text = "Н-%s%d" % ["П" if side > 0 else "Л", stage]
	label.position = Vector3(0, 1.65, 0)
	label.font_size = 28
	label.pixel_size = 0.012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.visibility_range_end = 8.0
	add_child(label)
	door = DOOR_SCENE.instantiate() as BlastDoor
	door.set_script(SEAL_SCRIPT)
	door.set("service", self)
	door.display_name = "Гермошлюз %s-%d" % ["П" if side > 0 else "Л", stage]
	door.position = Vector3(seam, 0, seal_z)
	door.scale.z = seal_width / 3.4
	var collider := door.get_node("CollisionShape3D") as CollisionShape3D
	var seal_shape := collider.shape.duplicate() as BoxShape3D
	seal_shape.size.y = 2.5
	collider.shape = seal_shape
	collider.position.y = 1.25
	var seal_mesh := door.get_node("DoorMesh/CSGBox3D") as CSGBox3D
	seal_mesh.size.y = 2.5
	seal_mesh.position.y = 1.25
	floor_node.add_child(door)
	door.open()
	GameManager.day_started.connect(_on_day)
	floor_node.system_failed.connect(_on_system_failure)

func contains(point: Vector3) -> bool:
	return floor_node.to_local(point).x * side > seam * side + 0.20

func work_accessible() -> bool:
	return state >= 2 and not failure and not route_closed and not evacuating and not seal_testing

func usable() -> bool:
	return state == 3 and work_accessible()

func get_prompt_text() -> String:
	if seal_testing:
		return "%s: проверка герметичности" % display_name
	if failure:
		return "%s: авария. Восстановите путь у гермошлюза." % display_name
	if evacuating or route_closed:
		return "%s: контур изолирован" % display_name
	match state:
		0: return "[SPACE] Обследовать контур " + display_name
		1: return "[SPACE] Устранить повреждения (2 детали, 1 топливо; сначала убрать завалы и угрозы)"
		2: return "[SPACE] Назначить обслуживание насоса; проверка контура у гермошлюза"
		3: return "[SPACE] Назначить обслуживание насоса (%d%%; 1 топливо за смену)%s" % [health, " · работник назначен" if maintenance_requested else ""]
	return display_name

func interact(_actor: Node3D) -> void:
	if state == 2:
		request_worker()
	else:
		advance()

func advance() -> bool:
	if GameManager.current_phase != GameManager.Phase.DAY or failure or evacuating or route_closed or seal_testing:
		return false
	match state:
		0:
			state = 1
		1:
			if not _clear_for_repair() or not EconomyManager.try_spend({"parts": 2, "fuel": 1}):
				EconomyManager.status_message.emit("Сначала расчистите квартиры, устраните угрозы и принесите 2 детали, 1 топливо.")
				return false
			state = 2
		2:
			for id in ["power", "ventilation", "pipes"]:
				if floor_node.is_system_failed(id):
					EconomyManager.status_message.emit("Невозможно проверить контур: коммунальная авария.")
					return false
			seal_testing = true
			door.close()
			_finish_seal_test.call_deferred()
		3:
			return request_worker()
	_notify_prompt_updated()
	door._notify_prompt_updated()
	return true

func _finish_seal_test() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var center := door.global_position + Vector3.UP * 1.25
	var query := PhysicsRayQueryParameters3D.create(center - Vector3.RIGHT, center + Vector3.RIGHT, PhysicsManager.WORLD_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.get("collider") == door and not door.is_open and GameManager.current_phase == GameManager.Phase.DAY and not failure:
		state = 3
		EconomyManager.status_message.emit("Герметичность проверена. Квартиры можно заселять и оборудовать.")
	else:
		EconomyManager.status_message.emit("Проверка гермошлюза не завершена. Повторите её днём.")
	seal_testing = false
	if GameManager.current_phase == GameManager.Phase.DAY and not route_closed:
		door.open()
	_notify_prompt_updated()
	door._notify_prompt_updated()

func _clear_for_repair() -> bool:
	for slot in slots:
		if slot.built_type in ["rubble", "vent_rubble"]:
			return false
	for enemy: Node3D in get_tree().get_nodes_in_group("enemies"):
		if FloorLayout.get_floor_of(enemy) == floor_node and contains(enemy.global_position):
			return false
	return true

func work_position() -> Vector3:
	return global_position + Vector3(-side * 1.1, 0, 0)

func request_worker() -> bool:
	if not work_accessible() or maintenance_requested:
		return false
	var chosen: ResidentController
	var score := -INF
	for node in get_tree().get_nodes_in_group("residents"):
		var resident := node as ResidentController
		if resident == null or resident.data == null or resident.on_expedition or FloorLayout.get_floor_of(resident) != floor_node:
			continue
		if resident.last_work_day == GameManager.current_day or BaseEventManager.is_training_busy(resident) or not resident.can_reach_work(work_position()) or not BaseEventManager.restricted_reason(resident).is_empty():
			continue
		if floor_node.wing_work_target(resident) != Vector3.INF:
			continue
		var rank := -resident.global_position.distance_to(work_position()) * 0.1 + (20.0 if resident.data.work_specialty == "technical" else 0.0)
		if rank > score:
			chosen = resident
			score = rank
	if chosen == null:
		EconomyManager.status_message.emit("Нет свободного работника с безопасным маршрутом к насосу.")
		return false
	worker_id = chosen.get_instance_id()
	maintenance_requested = true
	_notify_prompt_updated()
	door._notify_prompt_updated()
	return true

func worker_arrived(resident: ResidentController) -> bool:
	if not work_accessible() or not maintenance_requested or worker_id != resident.get_instance_id() or resident.global_position.distance_to(work_position()) > 1.5:
		return false
	if resident.last_work_day == GameManager.current_day:
		maintenance_requested = false
		return false
	if not EconomyManager.try_spend({"fuel": 1}):
		maintenance_requested = false
		EconomyManager.status_message.emit("Насосу не хватает топлива.")
		return false
	health = mini(100, health + 30)
	resident.last_work_day = GameManager.current_day
	maintenance_requested = false
	EconomyManager.status_message.emit("%s обслужил насос крыла." % resident.data.resident_name)
	_notify_prompt_updated()
	door._notify_prompt_updated()
	return true

func isolate(alarm := false) -> bool:
	if route_closed or evacuating:
		return false
	failure = alarm
	evacuating = true
	maintenance_requested = false
	EconomyManager.status_message.emit("Контур %s: выходы остановлены, живые отходят к лифту." % display_name)
	_notify_prompt_updated()
	door._notify_prompt_updated()
	return true

func reopen() -> bool:
	if not route_closed or evacuating or GameManager.current_phase != GameManager.Phase.DAY:
		return false
	for id in ["power", "ventilation", "pipes"]:
		if floor_node.is_system_failed(id):
			return false
	if failure and not EconomyManager.try_spend({"parts": 1, "fuel": 1}):
		return false
	if failure:
		health = maxi(60, health)
	failure = false
	route_closed = false
	door.open()
	floor_node.rebuild_wing_navigation()
	_notify_prompt_updated()
	door._notify_prompt_updated()
	return true

func _process(_delta: float) -> void:
	if maintenance_requested:
		var worker := instance_from_id(worker_id) as ResidentController if is_instance_id_valid(worker_id) else null
		if worker == null or worker.on_expedition or not BaseEventManager.restricted_reason(worker).is_empty():
			maintenance_requested = false
			worker_id = 0
			_notify_prompt_updated()
	if state == 3 and not failure and not route_closed and not evacuating:
		if health <= 0:
			isolate(true)
	if not evacuating:
		return
	for node in get_tree().get_nodes_in_group("residents") + get_tree().get_nodes_in_group("player"):
		if node is Node3D and FloorLayout.get_floor_of(node) == floor_node and contains(node.global_position):
			return
	evacuating = false
	route_closed = true
	door.close()
	floor_node.rebuild_wing_navigation()
	_notify_prompt_updated()

func _on_system_failure(_id: String) -> void:
	if state >= 2 and not route_closed and not evacuating:
		isolate(true)

func _on_day(_day: int) -> void:
	if state == 3:
		health = maxi(0, health - 10)
		if not maintenance_requested and worker_id != 0 and is_instance_id_valid(worker_id):
			var resident := instance_from_id(worker_id) as ResidentController
			if resident != null and not resident.on_expedition and usable():
				maintenance_requested = true
		_notify_prompt_updated()