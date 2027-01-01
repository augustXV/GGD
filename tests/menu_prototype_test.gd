extends SceneTree

const MENU = preload("res://scripts/ui/menu_prototype/menu_controller.gd")
var failures := 0
var signals: Array[String] = []
var scene
var visual := false
var out_dir := "res://.godot/menu_prototype_checks"

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", description)

func snap(name: String) -> void:
	if not visual:
		return
	if root.size.x != 1280 and not (name.begins_with("01_main") or name.begins_with("03_desk") or name.begins_with("05_warden")):
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var suffix := "" if name.ends_with("_" + str(root.size.x)) else "_" + str(root.size.x)
	var path := out_dir.path_join(name + suffix + ".png")
	var image := root.get_texture().get_image()
	check(image != null and not image.is_empty(), "render " + name)
	if image and not image.is_empty():
		check(image.save_png(path) == OK, "save " + name)

func step(seconds: float) -> void:
	scene._process(seconds)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	visual = "--visual" in args
	if visual:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
		for a in args:
			if a.begins_with("--size="):
				var wh := a.trim_prefix("--size=").split("x")
				if wh.size() == 2:
					root.size = Vector2i(int(wh[0]), int(wh[1]))
		await process_frame
	scene = MENU.new()
	root.add_child(scene)
	current_scene = scene
	scene.set_process(false)
	scene.role_confirmed.connect(func(id: String): signals.append(id))
	await process_frame
	check(scene.state == scene.State.MAIN_MENU, "initial menu")
	await snap("01_main_" + str(root.size.x))

	scene.ui.buttons[2].pressed.emit()
	check(scene.state == scene.State.SETTINGS, "settings open")
	scene.ui.options[0].value = 30.0
	scene.ui.options[1].value = 20.0
	check(is_equal_approx(scene.audio.master, 0.30) and is_equal_approx(scene.audio.ambience, 0.20), "volume sliders")
	if not visual:
		scene._action(&"fullscreen")
		check(scene.fullscreen, "fullscreen toggle")
		scene._action(&"fullscreen")
	scene.ui.setting_buttons[&"motion"].pressed.emit()
	check(scene.reduced_motion, "reduced motion")
	scene.ui.setting_buttons[&"motion"].pressed.emit()
	scene.ui.setting_buttons[&"quality"].pressed.emit()
	check(not scene.high_quality, "quality low")
	scene._action(&"quality")
	scene._action(&"settings_back")
	check(scene.state == scene.State.MAIN_MENU, "settings back")

	check(scene.ui.buttons[0].disabled, "continue disabled without save")
	scene.ui.buttons[1].pressed.emit()
	step(scene.transition_seconds * 0.5)
	await snap("02_transition")
	var advance := InputEventMouseButton.new()
	advance.button_index = MOUSE_BUTTON_LEFT
	advance.pressed = true
	root.push_input(advance)
	check(scene.fast_transition, "left click speeds up desk transition")
	step(scene.transition_seconds * 0.08)
	check(not scene.fast_transition, "speed resets on role selection")
	check(scene.state == scene.State.ROLE_SELECTION and is_equal_approx(scene.desk_mix, 1.0), "desk reached")
	scene.hover_values = [0.0, 0.0]
	scene._update_scene(0)
	await snap("03_desk")
	if visual:
		var desk_started := Time.get_ticks_usec()
		for i in 90:
			await RenderingServer.frame_post_draw
		print("DESK_RENDER ", root.size, " 90 frames in ", float(Time.get_ticks_usec() - desk_started) / 1000.0, " ms")
	scene.hover_values[0] = 1.0
	scene._update_scene(0)
	await snap("04_hover")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_RIGHT
	scene._unhandled_input(key)
	var chosen: int = scene.role_index
	scene._update_scene(0)
	check(scene.role_index == chosen, "keyboard selection survives stationary mouse")

	for role in 2:
		scene._open_role(role)
		check(scene.state == scene.State.FOLDER_OPENING, "open role " + str(role))
		var accelerate := InputEventMouseButton.new()
		accelerate.button_index = MOUSE_BUTTON_RIGHT if role == 0 else MOUSE_BUTTON_LEFT
		accelerate.pressed = true
		root.push_input(accelerate)
		check(scene.fast_transition, "mouse speeds up folder " + str(role))
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.double_click = true
		scene._unhandled_input(click)
		check(scene.state == scene.State.FOLDER_OPENING, "double click ignored")
		step(scene.folder_seconds * 0.14)
		check(scene.state == scene.State.FOLDER_INSPECTION, "inspect role")
		scene.confirm_after = 0
		scene._unhandled_input(click)
		check(scene.state == scene.State.FOLDER_INSPECTION, "double click cannot stamp")
		await snap("05_warden" if role == 0 else "06_liquidator")
		scene.confirm_after = 0
		scene._action(&"stamp")
		check(not scene.folders[role].ink.visible, "no ink before contact")
		step(scene.stamp_seconds * 0.61)
		check(not scene.folders[role].ink.visible, "no early ink")
		step(scene.stamp_seconds * 0.01)
		check(scene.folders[role].ink.visible, "ink at contact")
		if role == 0:
			await snap("07_stamp_contact")
		step(scene.stamp_seconds)
		check(scene.state == scene.State.CONFIRMED, "confirmed")
		if role == 0:
			await snap("08_stamped")
		scene._action(&"replay")
		step(scene.folder_seconds)
		check(scene.state == scene.State.ROLE_SELECTION, "replay returns to folders")
		check(not scene.folders[role].ink.visible or role == 0, "replay state")
	check(signals == ["warden", "liquidator"], "role signals exactly once")
	scene._back()
	step(scene.transition_seconds)
	check(scene.state == scene.State.MAIN_MENU and is_zero_approx(scene.desk_mix), "return to menu")
	if visual:
		var started := Time.get_ticks_usec()
		for i in 90:
			await RenderingServer.frame_post_draw
		var ms := float(Time.get_ticks_usec() - started) / 1000.0
		print("RENDER ", root.size, " 90 frames in ", ms, " ms")
	scene.queue_free()
	await process_frame
	print("MENU_PROTOTYPE_TEST ", "PASS" if failures == 0 else "FAIL", " failures=", failures)
	quit(0 if failures == 0 else 1)
