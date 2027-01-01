extends SceneTree

class AudioSpy extends RefCounted:
	var calls: Array[StringName] = []
	func play(key: StringName) -> void:
		calls.append(key)
	func set_mix(_value: float) -> void:
		pass

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label)

func _run() -> void:
	var menu = load("res://scripts/ui/menu_prototype/menu_controller.gd").new()
	root.add_child(menu)
	current_scene = menu
	var audio := AudioSpy.new()
	menu.audio = audio
	menu._action(&"new")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_MIDDLE
	click.pressed = true
	Input.parse_input_event(click)
	await process_frame
	check(not menu.fast_transition, "unrelated clicks do not accelerate transitions")
	click.button_index = MOUSE_BUTTON_RIGHT
	root.push_input(click)
	check(menu.fast_transition, "right click accelerates transition to desk")
	await create_timer(0.4).timeout
	check(menu.state == menu.State.ROLE_SELECTION, "role selection")
	menu._open_role(1)
	await create_timer(1.2).timeout
	check(menu.state == menu.State.FOLDER_INSPECTION, "folder opens")
	check(audio.calls.count(&"paper") == 1, "paper on opening")
	menu._action(&"back")
	await create_timer(1.2).timeout
	check(menu.state == menu.State.ROLE_SELECTION, "folder closes")
	check(audio.calls.count(&"paper") == 1, "no paper on closing")
	menu.queue_free()
	for i in 4: await process_frame
	print("MENU_FLOW_TEST failures=", failures)
	quit(failures)
