extends Node3D

signal role_confirmed(role_id: String)
signal continue_requested
signal exit_requested

enum State {
	MAIN_MENU, SETTINGS, TRANSITION_TO_DESK, ROLE_SELECTION, FOLDER_OPENING,
	FOLDER_INSPECTION, FOLDER_CLOSING, STAMPING, CONFIRMED, TRANSITION_TO_MENU
}

const Facade = preload("res://scripts/ui/menu_prototype/facade_controller.gd")
const Room = preload("res://scripts/ui/menu_prototype/dispatch_room.gd")
const Folder = preload("res://scripts/ui/menu_prototype/personnel_folder.gd")
const RoleDocument = preload("res://scripts/ui/menu_prototype/role_document.gd")
const Stamp = preload("res://scripts/ui/menu_prototype/stamp_controller.gd")
const UI = preload("res://scripts/ui/menu_prototype/menu_ui.gd")
const Audio = preload("res://scripts/ui/menu_prototype/menu_audio.gd")

@export_group("Камера")
@export var home_position := Vector3(0, 2.9, -3.65)
@export var home_target := Vector3(0, 2.9, -15)
@export var desk_position := Vector3(0, 3.55, 3.55)
@export var desk_target := Vector3(0, 1.10, -0.25)
@export var inspect_position := Vector3(0, 3.55, 2.1)
@export var inspect_target := Vector3(-0.2, 0.9, 0)
@export_range(0.2, 5.0) var transition_seconds := 2.5
@export_range(0.2, 3.0) var folder_seconds := 1.05
@export_range(0.2, 3.0) var stamp_seconds := 1.65
@export_group("Оформление")
@export_range(0.25, 4.0) var event_interval_scale := 1.0
@export_range(0.2, 3.0) var lamp_energy := 1.0
@export var continue_available := false
@export var warden_document: RoleDocument = preload("res://assets/ui/menu_prototype/warden.tres")
@export var liquidator_document: RoleDocument = preload("res://assets/ui/menu_prototype/liquidator.tres")
@export var warden_portrait: Texture2D
@export var liquidator_portrait: Texture2D

var state: State = State.MAIN_MENU
var phase := 0.0
var fast_transition := false
var desk_mix := 0.0
var inspect_mix := 0.0
var transition_start := 0.0
var clock := 0.0
var menu_index := 1
var role_index := 0
var marked := false
var confirm_after := 0
var hover_values := [0.0, 0.0]
var last_pointer := Vector2.INF
var hovered_folder := -1
var folders: Array[Node3D] = []
var cold_light: DirectionalLight3D
var cam: Camera3D
var room
var facade
var stamp
var ui
var audio
var reduced_motion := false
var high_quality := true
var fullscreen := false
var original_mode := DisplayServer.WINDOW_MODE_WINDOWED
var original_scale := 1.0

func _ready() -> void:
	original_mode = DisplayServer.window_get_mode()
	original_scale = get_viewport().scaling_3d_scale
	fullscreen = original_mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("171d20")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("bbcbd0")
	env.ambient_light_energy = 0.42
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	world.environment = env
	add_child(world)
	cold_light = DirectionalLight3D.new()
	cold_light.light_color = Color("b2c8d1")
	cold_light.light_energy = 0.95
	cold_light.rotation_degrees = Vector3(-48, -30, 0)
	cold_light.shadow_enabled = true
	add_child(cold_light)
	facade = Facade.new()
	facade.event_interval_scale = event_interval_scale
	add_child(facade)
	room = Room.new()
	add_child(room)
	room.lamp.light_energy *= lamp_energy
	for i in 2:
		var f = Folder.new()
		f.role = i
		f.document = _document(i)
		f.portrait_override = warden_portrait if i == 0 else liquidator_portrait
		add_child(f)
		folders.append(f)
	stamp = Stamp.new()
	add_child(stamp)
	cam = Camera3D.new()
	cam.current = true
	cam.near = 0.04
	cam.far = 80.0
	add_child(cam)
	audio = Audio.new()
	add_child(audio)
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	ui = UI.new()
	ui.can_continue = continue_available
	layer.add_child(ui)
	facade.distant_signal.connect(func(): audio.play(&"distant"))
	ui.action_requested.connect(_action)
	ui.menu_hovered.connect(_menu_hover)
	ui.option_changed.connect(_option)
	ui.set_active(menu_index)
	_refresh_settings()
	_update_scene(0.0)

func _exit_tree() -> void:
	if is_instance_valid(get_viewport()):
		get_viewport().scaling_3d_scale = original_scale
	if DisplayServer.get_name() != "headless" and DisplayServer.window_get_mode() != original_mode:
		DisplayServer.window_set_mode(original_mode)

func _process(delta: float) -> void:
	clock += delta
	var duration := 0.0
	match state:
		State.TRANSITION_TO_DESK, State.TRANSITION_TO_MENU:
			duration = 0.18 if reduced_motion else transition_seconds
		State.FOLDER_OPENING, State.FOLDER_CLOSING:
			duration = 0.16 if reduced_motion else folder_seconds
		State.STAMPING:
			duration = 0.55 if reduced_motion else stamp_seconds
	if duration > 0:
		phase = minf(1.0, phase + delta * (8.0 if fast_transition else 1.0) / duration)
		var e := smoothstep(0.0, 1.0, phase)
		match state:
			State.TRANSITION_TO_DESK:
				desk_mix = e
				if phase >= 1:
					_go(State.ROLE_SELECTION, "desk")
			State.TRANSITION_TO_MENU:
				desk_mix = lerpf(transition_start, 0.0, e)
				inspect_mix = 0.0
				if phase >= 1:
					_go(State.MAIN_MENU, "main")
			State.FOLDER_OPENING:
				inspect_mix = e
				if phase >= 1:
					confirm_after = Time.get_ticks_msec() + 90
					ui.set_inspection_role(_document(role_index).title, _document(role_index).subtitle)
					_go(State.FOLDER_INSPECTION, "inspect")
			State.FOLDER_CLOSING:
				inspect_mix = 1.0 - e
				if phase >= 1:
					for f in folders:
						f.reset_mark()
					_go(State.ROLE_SELECTION, "desk")
			State.STAMPING:
				var target: Vector3 = folders[role_index].position + Vector3(0.24, 0.084, 0.55)
				stamp.pose(phase, target, _stamp_rest())
				if phase >= 0.62 and not marked:
					marked = true
					folders[role_index].mark()
					audio.play(&"stamp")
				if phase >= 1:
					_go(State.CONFIRMED, "confirmed")
					role_confirmed.emit(_document(role_index).role_id)
	_update_scene(delta)

func _stamp_rest() -> Vector3:
	return Stamp.HOME.lerp(Vector3(1.18, 0.806, -0.40), inspect_mix)

func _update_scene(delta: float) -> void:
	if not cam:
		return
	if state == State.TRANSITION_TO_DESK:
		ui.main.modulate.a = 1.0 - smoothstep(0.0, 0.12, phase)
	elif state == State.TRANSITION_TO_MENU:
		ui.main.modulate.a = smoothstep(0.88, 1.0, phase)
	else:
		ui.main.modulate.a = 1.0
	if state in [State.TRANSITION_TO_DESK, State.TRANSITION_TO_MENU]:
		ui.shade.modulate.a = ui.main.modulate.a
	else:
		ui.shade.modulate.a = 1.0
	var p: Vector3 = home_position.lerp(desk_position, desk_mix).lerp(inspect_position, inspect_mix)
	var target: Vector3 = home_target.lerp(desk_target, desk_mix).lerp(inspect_target, inspect_mix)
	if not reduced_motion:
		p.x += sin(clock * 0.13) * 0.018 * (1.0 - desk_mix)
		p.y += sin(clock * 0.17) * 0.012 * (1.0 - desk_mix)
	cam.position = p
	cam.look_at(target, Vector3.UP)
	cam.fov = lerpf(lerpf(66.0, 49.0, desk_mix), 48.0, inspect_mix)
	room.glass.albedo_color.a = 0.025 * smoothstep(-2.6, -1.8, cam.position.z)
	room.set_motion_light(clock)
	room.lamp.light_energy *= lamp_energy
	var over := _hit_folder() if state == State.ROLE_SELECTION else -1
	if state == State.ROLE_SELECTION:
		var mouse_pos := get_viewport().get_mouse_position()
		if mouse_pos.distance_squared_to(last_pointer) > 0.5:
			if over != hovered_folder and over >= 0:
				role_index = over
			hovered_folder = over
		last_pointer = mouse_pos
	for i in folders.size():
		var home := Vector3(-0.82 if i == 0 else 0.82, 0.806, 0.08)
		var open_pos := Vector3(0.25, 0.806, 0.03) if i == role_index else Vector3(2.02, 0.806, 0.12)
		folders[i].position = home.lerp(open_pos, inspect_mix)
		folders[i].visible = desk_mix > 0.12
		var goal := 0.0
		if state == State.ROLE_SELECTION:
			goal = 1.0 if i == hovered_folder else (0.30 if i == role_index else 0.0)
		hover_values[i] = move_toward(hover_values[i], goal, delta * 5.5)
		folders[i].set_hover(hover_values[i])
		folders[i].set_open(inspect_mix if i == role_index else 0.0)
	if state != State.STAMPING:
		stamp.position = _stamp_rest()
	stamp.visible = desk_mix > 0.12
	stamp.hover(1.0 if state == State.FOLDER_INSPECTION and _hit_stamp() else 0.0)
	audio.set_mix(desk_mix)
	if state in [State.ROLE_SELECTION, State.FOLDER_INSPECTION]:
		var pointer := over >= 0 or (state == State.FOLDER_INSPECTION and _hit_stamp())
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if pointer else Input.CURSOR_ARROW)
	else:
		Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func _go(next: State, mode: String = "") -> void:
	state = next
	phase = 0.0
	fast_transition = false
	if next == State.ROLE_SELECTION:
		last_pointer = Vector2.INF
		hovered_folder = -1
	if ui and not mode.is_empty():
		ui.set_mode(mode)

func _menu_hover(index: int) -> void:
	if state == State.MAIN_MENU and (index != 0 or continue_available):
		menu_index = index
		ui.set_active(index)

func _action(action: StringName) -> void:
	match action:
		&"continue":
			if state == State.MAIN_MENU and continue_available:
				continue_requested.emit()
		&"new":
			if state == State.MAIN_MENU:
				audio.play(&"switch")
				_go(State.TRANSITION_TO_DESK)
				ui.set_mode("leaving")
		&"settings":
			if state == State.MAIN_MENU:
				audio.play(&"switch")
				_go(State.SETTINGS, "settings")
		&"settings_back":
			if state == State.SETTINGS:
				_go(State.MAIN_MENU, "main")
		&"exit":
			if state == State.MAIN_MENU:
				exit_requested.emit()
				if get_tree().current_scene == self:
					get_tree().quit()
		&"back", &"replay":
			if state in [State.FOLDER_INSPECTION, State.CONFIRMED]:
				_go(State.FOLDER_CLOSING)
				ui.set_mode("none")
		&"stamp":
			if state == State.FOLDER_INSPECTION and Time.get_ticks_msec() >= confirm_after:
				marked = false
				_go(State.STAMPING)
				ui.set_mode("none")
		&"fullscreen":
			if state == State.SETTINGS:
				fullscreen = not fullscreen
				if DisplayServer.get_name() != "headless":
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
				_refresh_settings()
		&"quality":
			if state == State.SETTINGS:
				high_quality = not high_quality
				room.lamp.shadow_enabled = high_quality
				cold_light.shadow_enabled = high_quality
				facade.set_quality(high_quality)
				get_viewport().scaling_3d_scale = 1.0 if high_quality else 0.78
				_refresh_settings()
		&"motion":
			if state == State.SETTINGS:
				reduced_motion = not reduced_motion
				_refresh_settings()

func _option(key: StringName, value: Variant) -> void:
	if key == &"master":
		audio.master = float(value) / 100.0
	elif key == &"ambience":
		audio.ambience = float(value) / 100.0

func _refresh_settings() -> void:
	ui.update_setting(&"fullscreen", fullscreen)
	ui.update_setting(&"quality", high_quality)
	ui.update_setting(&"motion", reduced_motion)

func _open_role(index: int) -> void:
	if state != State.ROLE_SELECTION:
		return
	role_index = clampi(index, 0, 1)
	folders[role_index].reset_mark()
	marked = false
	audio.play(&"paper")
	_go(State.FOLDER_OPENING)
	ui.set_mode("none")

func _back() -> void:
	match state:
		State.SETTINGS:
			_action(&"settings_back")
		State.ROLE_SELECTION, State.TRANSITION_TO_DESK:
			transition_start = desk_mix
			_go(State.TRANSITION_TO_MENU)
			ui.set_mode("returning")
		State.FOLDER_INSPECTION, State.CONFIRMED:
			_action(&"back")

func _skip() -> void:
	if state in [State.TRANSITION_TO_DESK, State.TRANSITION_TO_MENU, State.FOLDER_OPENING, State.FOLDER_CLOSING, State.STAMPING]:
		fast_transition = true

func _hit_folder() -> int:
	if not cam or not is_inside_tree():
		return -1
	var p = Plane(Vector3.UP, 0.90).intersects_ray(cam.project_ray_origin(get_viewport().get_mouse_position()),
		cam.project_ray_normal(get_viewport().get_mouse_position()))
	if p == null:
		return -1
	for i in folders.size():
		var local: Vector3 = p - folders[i].global_position
		if absf(local.x) < 0.61 and absf(local.z) < 0.75:
			return i
	return -1

func _hit_stamp() -> bool:
	if not cam:
		return false
	var p = Plane(Vector3.UP, 1.0).intersects_ray(cam.project_ray_origin(get_viewport().get_mouse_position()),
		cam.project_ray_normal(get_viewport().get_mouse_position()))
	return p != null and Vector2(p.x - stamp.position.x, p.z - stamp.position.z).length() < 0.23

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_skip()
		if fast_transition:
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if event.double_click:
			return
		if state == State.ROLE_SELECTION:
			var i := _hit_folder()
			if i >= 0:
				_open_role(i)
				get_viewport().set_input_as_handled()
		elif state == State.FOLDER_INSPECTION and _hit_stamp():
			_action(&"stamp")
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if state in [State.FOLDER_INSPECTION, State.CONFIRMED]:
			_back()
	elif event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.keycode
		var physical: Key = event.physical_keycode
		if key == KEY_ESCAPE:
			_back()
		elif key == KEY_SPACE:
			_skip()
		elif state == State.MAIN_MENU:
			if key in [KEY_UP, KEY_DOWN]:
				var step := -1 if key == KEY_UP else 1
				menu_index = posmod(menu_index + step, 4)
				if menu_index == 0 and not continue_available:
					menu_index = posmod(menu_index + step, 4)
				ui.set_active(menu_index)
				audio.play(&"switch")
			elif key in [KEY_ENTER, KEY_KP_ENTER]:
				_action([&"continue", &"new", &"settings", &"exit"][menu_index])
		elif state == State.ROLE_SELECTION:
			if physical in [KEY_A, KEY_D] or key in [KEY_LEFT, KEY_RIGHT]:
				role_index = 1 - role_index
				hovered_folder = -1
			elif key in [KEY_ENTER, KEY_KP_ENTER]:
				_open_role(role_index)
		elif state == State.FOLDER_INSPECTION and key in [KEY_ENTER, KEY_KP_ENTER]:
			_action(&"stamp")
		elif state == State.CONFIRMED and key in [KEY_ENTER, KEY_KP_ENTER]:
			_action(&"replay")

func _document(index: int) -> RoleDocument:
	return warden_document if index == 0 else liquidator_document
