extends Node3D

const CIRCUIT := preload("res://scripts/expedition/service_circuit.gd")
const POST := preload("res://scripts/expedition/service_post.gd")
const STEEL := Color("425456")
const BRASS := Color("d49640")
const BLUE := Color("429ab2")
const RED := Color("b64d36")
const REFUGE := Vector3(-15, 0, -14)

var circuit: CIRCUIT
var state: Dictionary
var sector: ExpeditionSector
var posts := {}
var gate: StaticBody3D
var hatch: StaticBody3D
var sealed := false
var holder: PlayerController
var cargo: HeavyCargo
var water: MeshInstance3D
var frost: MeshInstance3D
var steam: MeshInstance3D
var flow: Label3D
var gauge: Label3D
var hum: AudioStreamPlayer3D
var panel: TechPanel
var _tick := 0.0
var _warned := false
var _rebake := false
var _next_air := 0
var impeller: Node3D

func install(owner_sector: ExpeditionSector, entry: ModularRoom, enabled: bool) -> void:
	sector = owner_sector
	circuit = CIRCUIT.new(sector.floor_memory)
	state = circuit.state
	_build_refuge(entry)
	if not enabled:
		return
	for socket in entry.get_sockets():
		if socket.is_connected:
			# Local +X points from the lift towards an actual open doorway.
			global_basis = Basis(Vector3.UP, Vector3.RIGHT.signed_angle_to(socket.get_outward_direction(), Vector3.UP))
			break
	_build_service()
	_refresh()

func _box(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.75
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	node.mesh = mesh
	node.position = at
	parent.add_child(node)
	return node

func _model(parent: Node3D, key: String, pos: Vector3, size: Vector3, color: Color) -> void:
	if preload("res://scripts/visual/prop_visual.gd").mount(parent, key, pos, size) == null:
		_box(parent, pos, size, color)

func _wall(parent: Node3D, at: Vector3, size: Vector3, color := STEEL) -> StaticBody3D:
	var wall := StaticBody3D.new()
	parent.add_child(wall)
	wall.position = at
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collider.shape = box
	wall.add_child(collider)
	var visual := _box(wall, Vector3.ZERO, size, color)
	visual.material_override = preload("res://scripts/building/base_surface.gd").wall_material_from(visual.mesh.material, size.y)
	return wall

func _label(parent: Node3D, at: Vector3, title: String) -> Label3D:
	var tag := Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 24
	tag.pixel_size = 0.012
	tag.outline_size = 6
	tag.text = title
	tag.position = at
	tag.visibility_range_end = 14
	parent.add_child(tag)
	return tag

func _post(parent: Node3D, code: String, title: String, at: Vector3, tint: Color) -> void:
	var post := POST.new()
	post.code = code
	post.station = self
	post.display_name = title
	post.position = at
	post.name = code
	parent.add_child(post)
	posts[code] = post
	_model(post, "custom_console", Vector3(0, 0.55, 0), Vector3(0.65, 1.1, 0.58), STEEL)
	_box(post, Vector3(0, 1.11, 0), Vector3(0.58, 0.11, 0.5), tint)
	_label(post, Vector3.UP * 1.65, title)

func _build_refuge(entry: ModularRoom) -> void:
	var room := Node3D.new()
	entry.add_child(room)
	room.position = REFUGE
	_box(room, Vector3(0, 0.025, 0), Vector3(8, 0.04, 8), Color("356457"))
	_wall(room, Vector3(0, 1.35, -4), Vector3(8, 2.7, 0.25))
	for side in [-1, 1]:
		_wall(room, Vector3(4 * side, 1.35, 0), Vector3(0.25, 2.7, 8))
		_wall(room, Vector3(2.9 * side, 1.35, 4), Vector3(2.2, 2.7, 0.25))
	hatch = _wall(room, Vector3(0, 1.35, 4), Vector3(3.6, 2.7, 0.3), BRASS)
	hatch.visible = false
	hatch.collision_layer = 0
	hatch.get_child(0).disabled = true
	_post(room, "seal", "ГЗ-01 · Штурвал", Vector3(1.85, 0, 3.2), BRASS)
	_post(room, "wait", "Смена дня", Vector3(0, 0, -2.7), BLUE)
	_label(entry, Vector3(-13, 2.5, -3), "ГЗ-01 ↑  ·  Укрытие у зелёного пола")

func _build_service() -> void:
	for side in [-1, 1]:
		_wall(self, Vector3(10, 1.4, side * 5.5), Vector3(0.35, 2.8, 7))
		_label(self, Vector3(10, 2.95, side * 8.4), "ОБХОД")
	gate = _wall(self, Vector3(10, 1.4, 0), Vector3(0.38, 2.8, 4), BRASS)
	gate.visible = not state.open
	gate.collision_layer = 0 if state.open else PhysicsManager.WORLD_LAYER
	gate.get_child(0).disabled = state.open
	_label(self, Vector3(10, 3.1, 0), "Т-04 · К ЛИФТУ")
	_post(self, "feed", "Подача воды", Vector3(3, 0, -6), BLUE)
	_post(self, "drain", "В коллектор", Vector3(6, 0, -6), BLUE)
	_post(self, "damper", "Заслонка · споры", Vector3(6, 0, 6), RED)
	_post(self, "heat", "Паропровод", Vector3(3, 0, 6), RED)
	_post(self, "patch", "Муфта", Vector3(8.8, 0, 6), RED)
	_post(self, "drive", "Привод · С", Vector3(4, 0, -2.2), BRASS)
	_post(self, "gate", "Затвор Т-04", Vector3(8.8, 0, -2.2), BRASS)
	_post(self, "return", "Затвор Т-04", Vector3(11.3, 0, -2.2), BRASS)
	_post(self, "speaker", "Громкая связь", Vector3(14, 0, -6), BLUE)
	_post(self, "stash", "Тайник двигателя", Vector3(16, 0, 6), BRASS)
	panel = TechPanel.new()
	panel.display_name = "Щит Т-04"
	panel.service = self
	panel.position = Vector3(4, 0, 2.2)
	add_child(panel)
	panel.collision_layer = PhysicsManager.TRIGGER_LAYER
	panel.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1, 1.6, 1)
	shape.shape = box
	shape.position.y = 0.8
	panel.add_child(shape)
	_model(panel, "custom_console", Vector3(0, 0.8, 0), box.size, BRASS)
	_label(panel, Vector3.UP * 1.95, "Т-04 · Насос + вентилятор")
	_box(self, Vector3(4, 0.06, 0), Vector3(0.09, 0.06, 12), BRASS)
	_box(self, Vector3(5, 0.06, 6), Vector3(2, 0.06, 0.09), BRASS)
	_box(self, Vector3(5, 0.06, -6), Vector3(2, 0.06, 0.09), BRASS)
	# Both loads share the ochre trunk. Pipes terminate at their controls.
	_box(self, Vector3(4.5, 0.38, -6), Vector3(3, 0.19, 0.19), BLUE)
	_box(self, Vector3(5.9, 0.38, 6), Vector3(5.8, 0.19, 0.19), RED)
	_model(self, "custom_pump", Vector3(6.55, 0.54, -6), Vector3(1, 0.88, 0.83), BLUE)
	impeller = Node3D.new()
	impeller.position = Vector3(6, 1.28, 6)
	add_child(impeller)
	for turn in [0.0, PI * 0.5]:
		var blade := _box(impeller, Vector3.ZERO, Vector3(1.65, 0.09, 0.15), Color("c6d2c1"))
		blade.rotation.y = turn
	for code in ["feed", "drain", "heat", "seal"]:
		var wheel := MeshInstance3D.new()
		var rim := TorusMesh.new()
		rim.inner_radius = 0.57
		rim.outer_radius = 0.76
		wheel.mesh = rim
		wheel.position.y = 1.25
		posts[code].add_child(wheel)
		_box(posts[code], Vector3(0, 1.25, 0), Vector3(0.62, 0.06, 0.07), BRASS)
	water = _box(self, Vector3(8, 0, 0), Vector3(4, 0.08, 3.9), Color(0.15, 0.52, 0.68, 0.65))
	frost = _box(self, Vector3(9.75, 0.4, 0), Vector3(0.23, 0.8, 4), Color("b4e5f4"))
	steam = _box(self, Vector3(8.8, 1.6, 6), Vector3(1.5, 3, 1.5), Color(0.85, 0.9, 0.95, 0.42))
	flow = _label(self, Vector3(6, 2.35, 4.6), "")
	gauge = _label(self, Vector3(8, 2.5, -4), "")
	hum = AudioStreamPlayer3D.new()
	hum.stream = AudioManager.service_hum()
	hum.bus = "Ambience"
	hum.unit_size = 5.0
	hum.position = Vector3(6, 1, -5)
	hum.max_distance = 17
	hum.volume_db = -10
	add_child(hum)
	if not state.delivered:
		_spawn_motor()
	_label(self, Vector3(15, 2.5, -2), "Т-04 · ОБХОД ПО КРАЯМ")

func _spawn_motor() -> void:
	cargo = HeavyCargo.new()
	cargo.carry_type = HeavyCargo.CarryType.DUO
	cargo.name = "MotorT04"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.4, 0.95, 0.95)
	shape.shape = box
	cargo.add_child(shape)
	_model(cargo, "custom_motor", Vector3.ZERO, box.size, BLUE)
	_label(cargo, Vector3.UP, "Двигатель · двое [C]")
	cargo.position = state.get("motor_pos", Vector3(15, 0.6, 2))
	add_child(cargo)
	if state.get("stashed", false):
		_set_stash(true, false)

func inside(person: Node3D) -> bool:
	var p := sector._entry_room.to_local(person.global_position) - REFUGE
	return absf(p.x) < 3.85 and absf(p.z) < 3.85 and absf(p.y) < 3

func protected(person: Node3D) -> bool:
	return sealed and inside(person)

func prompt(code: String) -> String:
	match code:
		"power": return ("Отключить" if state.power else "Включить") + " насос и вытяжку · открытая заслонка гонит споры!"
		"damper": return "Перекрыть споры" if state.damper else "Открыть заражённую ветку"
		"feed": return "Перекрыть приток воды" if state.feed else "Открыть подачу воды"
		"drain": return "Закрыть слив" if state.drain else "Слить в коллектор"
		"heat": return "Перекрыть пар" if state.heat else "Включить отопление"
		"patch": return "Заменить муфту без давления" if state.leak else "Муфта исправна"
		"drive": return "Зафиксировать за монтажный комплект · [C] поручить напарнику"
		"gate", "return": return "Закрыть затвор" if state.open else "Открыть затвор"
		"speaker": return "Дать сигнал · услышат в радиусе 32 м"
		"stash": return "Спрятать двигатель" if not state.get("stashed", false) else "Достать двигатель"
		"seal": return "Открыть гермодверь" if sealed else "Закрыть гермодверь вручную"
		"wait": return "Завершить день в укрытии · начнётся Сирена"
	return ""

func _say(message: String) -> void:
	EconomyManager.status_message.emit(message)

func hold_drive(actor: PlayerController) -> void:
	if state.fixed or state.open or _holding():
		_say("Привод занят или проход открыт.")
		return
	holder = actor
	actor.get_node("SquadMateAI").set_command(SquadMateAI.Command.DRIVE, actor.global_position)
	_say("Рация · Держу привод. Открывай затвор.")

func _holding() -> bool:
	if not is_instance_valid(holder) or holder.is_queued_for_deletion():
		return false
	var ai := holder.get_node_or_null("SquadMateAI") as SquadMateAI
	return ai != null and ai.current_command == SquadMateAI.Command.DRIVE and not ai.is_downed and not ai.is_leader and holder.global_position.distance_to(posts.drive.global_position) < 2.6

func _release() -> void:
	if is_instance_valid(holder):
		var ai := holder.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai != null and ai.current_command == SquadMateAI.Command.DRIVE:
			ai.set_command(SquadMateAI.Command.FOLLOW)
	holder = null

func _toggle(door: StaticBody3D, closing: bool) -> bool:
	if closing:
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = door.get_child(0).shape
		query.transform = door.global_transform
		query.collision_mask = PhysicsManager.CHARACTER_LAYER | PhysicsManager.HEAVY_CARGO_LAYER
		if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			_say("Освободите дверной проём.")
			return false
	door.visible = closing
	door.get_child(0).disabled = not closing
	door.collision_layer = PhysicsManager.WORLD_LAYER if closing else 0
	_rebake = true
	AudioManager.play_at("door_close" if closing else "door_open",door.global_position,-5.0,26.0)
	return true

func operate(code: String, actor: Node3D) -> void:
	match code:
		"power", "damper", "feed", "drain", "heat":
			state[code] = not state[code]
			AudioManager.play_at("machine" if code == "power" else "repair", actor.global_position,-10.0,17.0)
			_say("Т-04 · " + ("Споры идут в проход!" if circuit.spores() else "Вода %d%% · %d бар · %d °C" % [state.water * 100, circuit.pressure(), state.temperature]))
		"patch":
			if not circuit.repair():
				_say("Сначала перекройте пар." if state.leak else "Муфта уже исправна.")
			else:
				_say("Муфта заменена. Откройте паропровод для оттаивания.")
		"drive":
			if state.fixed or state.open or _holding():
				_say("Привод уже удерживается или затвор открыт.")
			elif EconomyManager.spend_module("mounting_kit"):
				state.fixed = true
				_say("Привод зафиксирован монтажным комплектом.")
			else:
				_say("Нужен монтажный комплект или напарник по команде C.")
		"gate", "return":
			if not state.open:
				if not circuit.blocked_reason().is_empty():
					_say(circuit.blocked_reason())
					return
				if not state.fixed and not _holding():
					_say("Удерживайте привод на стороне лифта. По краям есть обход.")
					return
			if _toggle(gate, state.open):
				state.open = not state.open
				_release()
				_say("Рация · Проход открыт." if state.open else "Рация · Затвор закрыт.")
		"speaker":
			GameManager.emit_noise(posts.speaker.global_position, 32.0)
			AudioManager.play_at("pipe_knock", posts.speaker.global_position,-1.0,35.0)
			_say("Громкоговоритель Т-04 дал сигнал.")
		"seal":
			if GameManager.is_samosbor_active():
				_say("Самосбор. Штурвал заблокирован.")
			elif _toggle(hatch, not sealed):
				sealed = not sealed
				_say("ГЗ-01 герметична." if sealed else "ГЗ-01 открыта.")
		"wait":
			var mgr := ExpeditionManager.squad_manager
			if mgr == null or not sealed or not mgr.members.all(inside):
				_say("Соберите весь отряд внутри и закройте штурвал.")
			elif GameManager.current_phase == GameManager.Phase.DAY:
				GameManager._advance_phase()
		"stash":
			if not is_instance_valid(cargo):
				_say("Двигатель уже доставлен.")
			elif state.get("stashed", false):
				_set_stash(false)
			elif cargo.global_position.distance_to(actor.global_position) < 4.0:
				_set_stash(true)
			else:
				_say("Поднесите двигатель к тайнику.")
	_refresh()

func _set_stash(value: bool, announce := true) -> void:
	cargo.drop_cargo()
	state.stashed = value
	cargo.visible = not value
	cargo.freeze = value
	cargo.collision_layer = 0 if value else PhysicsManager.HEAVY_CARGO_LAYER
	cargo.position = Vector3(16, 0.65, 5)
	cargo.linear_velocity = Vector3.ZERO
	cargo.angular_velocity = Vector3.ZERO
	if value:
		cargo.remove_from_group("interactables")
	else:
		cargo.add_to_group("interactables")
	if announce:
		_say("Двигатель в тайнике." if value else "Двигатель извлечён.")

func leave_floor(deliver: bool) -> void:
	if not is_instance_valid(cargo) or state.delivered:
		return
	var point := sector.get_exit_position()
	if deliver and cargo.carrier_front != null and cargo.carrier_rear != null and cargo.carrier_front.global_position.distance_to(point) < 7 and cargo.carrier_rear.global_position.distance_to(point) < 7:
		state.delivered = true
		EconomyManager.add_module("motor")
	elif not state.get("stashed", false):
		state.motor_pos = Vector3(cargo.position.x, 0.65, cargo.position.z)

func _refresh() -> void:
	if panel == null:
		return
	panel.is_activated = state.power
	panel._notify_prompt_updated()
	water.position.y = 0.45 * state.water
	water.visible = state.water > 0.02
	frost.visible = not state.open and state.temperature < 1
	steam.visible = state.heat and state.leak
	if state.power and not hum.playing:
		hum.play()
	elif not state.power and hum.playing:
		hum.stop()
	_next_air = (_next_air + 1) % 3
	flow.text = "СПОРЫ " + ["↓", "↓↓", "↓↓↓"][_next_air] if circuit.spores() else ("Канал открыт" if state.damper else "Канал закрыт")
	flow.modulate = Color.ORANGE_RED if circuit.spores() else Color.WHITE
	gauge.text = "%d бар · %d °C\nВода %d%% · Сток %.1f" % [circuit.pressure(), state.temperature, state.water * 100, state.collector]

func _physics_process(delta: float) -> void:
	if _rebake and not sector.nav_region.is_baking():
		_rebake = false
		preload("res://scripts/expedition/navigation_baker.gd").bake(sector.nav_region)
	if panel == null:
		return
	if holder != null and not _holding():
		_release()
		_say("Рация · Привод отпущен.")
	if state.power:
		impeller.rotate_y(delta * 5.0)
	circuit.tick(delta)
	_tick += delta
	if _tick < 0.5:
		return
	_tick -= 0.5
	_refresh()
	for person: PlayerController in get_tree().get_nodes_in_group("squad_members"):
		var p := to_local(person.global_position)
		if not _warned and p.distance_to(panel.position) < 7 and person.resident_data != null and person.resident_data.field_skill in ["mechanic", "electric"]:
			_warned = true
			_say("%s: Насос на одной линии с вытяжкой. Сначала закрой заслонку!" % person.resident_data.resident_name)
		if circuit.spores() and p.x > 4 and p.x < 10 and p.z > -2 and p.z < 6:
			person.add_contamination(2)
		if steam.visible and p.distance_to(steam.position - Vector3.UP * 1.6) < 1.45:
			person.take_damage(3)

