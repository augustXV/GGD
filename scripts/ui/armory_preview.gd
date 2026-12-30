extends VBoxContainer

signal slot_picked(slot: String)
const C = preload("res://scripts/combat/armory_catalog.gd")
const MODEL = "res://scripts/visual/armory_weapon_model.gd"
var view: SubViewportContainer
var viewport: SubViewport
var camera: Camera3D
var model: Node3D
var hover_label: Label
var explode_button: Button
var selected_slot := ""
var part_titles := {}
var exploded := false
var explode_amount := 0.0
var transition: Tween
var yaw := 1.25
var pitch := 0.25
var zoom := 0.85
var assembled_zoom := 0.85
var focus := Vector3.ZERO
var model_center := Vector3.ZERO
var down_at := Vector2.ZERO
var dragged := false

func _ready() -> void:
	name = "ArmoryPreview"
	custom_minimum_size = Vector2(260,0)
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	var controls := HBoxContainer.new()
	add_child(controls)
	explode_button = Button.new()
	explode_button.text = "Разнести узлы"
	explode_button.pressed.connect(func(): set_exploded(not exploded))
	controls.add_child(explode_button)
	var reset := Button.new()
	reset.text = "Сброс вида"
	reset.pressed.connect(reset_view)
	controls.add_child(reset)
	hover_label = Label.new()
	hover_label.modulate = Color("e5ca99")
	hover_label.text = "Выберите узел"
	hover_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hover_label.size_flags_horizontal = SIZE_EXPAND_FILL
	controls.add_child(hover_label)
	view = SubViewportContainer.new()
	view.name = "ModelSurface"
	view.stretch = true
	view.size_flags_vertical = SIZE_EXPAND_FILL
	view.size_flags_horizontal = SIZE_EXPAND_FILL
	view.custom_minimum_size = Vector2(0,190)
	add_child(view)
	viewport = SubViewport.new()
	viewport.name = "ModelViewport"
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.msaa_3d = Viewport.MSAA_2X
	view.add_child(viewport)
	var world := Node3D.new()
	viewport.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("252c29")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("b9c2b1")
	env.environment.ambient_light_energy = 0.8
	world.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-48,-32,0)
	key.light_color = Color("fff0d4")
	key.light_energy = 1.5
	world.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-18,138,0)
	fill.light_color = Color("acc9d4")
	fill.light_energy = 0.8
	world.add_child(fill)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true
	world.add_child(camera)
	var source = load(MODEL)
	if source:
		model = source.new()
		world.add_child(model)
	view.gui_input.connect(_pointer)
	view.mouse_exited.connect(func(): select_slot(selected_slot))
	var help := Label.new()
	help.text = "ЛКМ — вращение / выбор   ·   ПКМ — сдвиг   ·   колесо — масштаб"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.modulate = Color("b4bcb1")
	add_child(help)
	_update_camera()

func set_active(active: bool) -> void:
	if is_instance_valid(viewport):
		viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if active else SubViewport.UPDATE_DISABLED

func set_gun(gun: Dictionary) -> void:
	part_titles.clear()
	for key in gun.get("parts",{}):
		part_titles[key] = str(gun.parts[key].get("title",""))
	if is_instance_valid(model):
		model.call("set_weapon",gun,false)
		model.call("set_selected",selected_slot)
		model.call("set_exploded",explode_amount)
		# Keep long profiles centred without losing the user's pan offset.
		model_center.z = (model.get_node("DisplayFront").position.z + 0.32) * 0.5
		_update_camera()

func select_slot(slot: String) -> void:
	selected_slot = slot
	if is_instance_valid(model):
		model.call("set_selected",slot)
	if is_instance_valid(hover_label):
		hover_label.text = _slot_title(slot)

func _slot_title(slot: String) -> String:
	var i := C.SLOTS.find(slot)
	return (C.LABELS[i] + " · " + str(part_titles.get(slot,""))) if i >= 0 else "Выберите узел"

func set_exploded(value: bool) -> void:
	if exploded == value: return
	if value: assembled_zoom = zoom
	exploded = value
	explode_button.text = "Собрать узлы" if value else "Разнести узлы"
	if transition and transition.is_running():
		transition.kill()
	transition = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	transition.tween_method(_animate_explode,explode_amount,1.0 if value else 0.0,0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	transition.parallel().tween_method(_animate_zoom,zoom,maxf(1.6,zoom) if value else assembled_zoom,0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

func _animate_explode(value: float) -> void:
	explode_amount = value
	if is_instance_valid(model):
		model.call("set_exploded",value)

func _animate_zoom(value: float) -> void:
	zoom = value
	_update_camera()

func reset_view() -> void:
	yaw = 1.25
	pitch = 0.25
	zoom = 1.6 if exploded else 0.85
	focus = Vector3.ZERO
	_update_camera()

func _update_camera() -> void:
	if not is_instance_valid(camera):
		return
	var target := focus + model_center
	camera.position = target + Vector3(cos(pitch)*sin(yaw),sin(pitch),cos(pitch)*cos(yaw))*3.0
	camera.look_at(target)
	camera.size = zoom

func pick_slot(at: Vector2) -> String:
	if not is_instance_valid(model):
		return ""
	var slots: Dictionary = model.get("slot_nodes")
	var best := ""
	var distance := 35.0
	for slot in slots:
		var marker := slots[slot] as Node3D
		if not is_instance_valid(marker) or camera.is_position_behind(marker.global_position):
			continue
		var d := camera.unproject_position(marker.global_position).distance_to(at)
		if d < distance:
			distance = d
			best = slot
	return best

func _pointer(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var m := event as InputEventMouseButton
		if m.button_index == MOUSE_BUTTON_WHEEL_UP and m.pressed:
			zoom = clampf(zoom * 0.89,0.45,4.5)
			_update_camera()
		elif m.button_index == MOUSE_BUTTON_WHEEL_DOWN and m.pressed:
			zoom = clampf(zoom * 1.12,0.45,4.5)
			_update_camera()
		elif m.button_index == MOUSE_BUTTON_LEFT:
			if m.pressed:
				down_at = m.position
				dragged = false
			elif not dragged:
				var slot := pick_slot(m.position)
				if slot != "":
					select_slot(slot)
					slot_picked.emit(slot)
		view.accept_event()
	elif event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		if m.button_mask & MOUSE_BUTTON_MASK_LEFT:
			if m.position.distance_to(down_at) > 4:
				dragged = true
			if dragged:
				yaw -= m.relative.x * 0.009
				pitch = clampf(pitch+m.relative.y*0.009,-1.2,1.2)
				_update_camera()
		elif m.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			focus += (-camera.basis.x*m.relative.x+camera.basis.y*m.relative.y)*zoom/maxf(view.size.y,1)
			_update_camera()
		else:
			var slot := pick_slot(m.position)
			hover_label.text = _slot_title(slot if slot != "" else selected_slot)
			if is_instance_valid(model): model.call("set_selected",slot if slot != "" else selected_slot)
		view.accept_event()
