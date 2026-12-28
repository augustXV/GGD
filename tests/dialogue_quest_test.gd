extends Node

var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

func wait_frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := load("res://scenes/main_test.tscn").instantiate() as Node
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in range(30):
		await get_tree().physics_frame
	var overlay := main.get_node("DialogueOverlay") as DialogueOverlay
	var resident := BaseEventManager.residents()[0]
	if not DialogueManager.has_method("quest_topics") or not resident.interactable.has_method("refresh_quest_marker"):
		check(false, "Quest marker and live quest state available")
		get_tree().quit(failures)
		return

	resident.current_dialogue_id = "vitya_intro"
	resident.interactable.refresh_quest_marker()
	check(DialogueManager.quest_topics(resident).is_empty(), "No task marker for ordinary greeting")
	var event_id := BaseEventManager.open_event("medical_request", resident.get_instance_id())
	resident.interactable.refresh_quest_marker()
	check(event_id > 0 and not DialogueManager.quest_topics(resident).is_empty(), "Active incident marks its participant")
	var marker := resident.interactable.get_node_or_null("QuestMarker") as Label3D
	check(marker != null and marker.visible and marker.text == "!" and not marker.no_depth_test, "Depth-tested world exclamation")
	BaseEventManager.reset_run()
	resident.interactable.refresh_quest_marker()
	check(DialogueManager.quest_topics(resident).is_empty() and not marker.visible, "Resolved incident removes marker")
	resident.set_meta("recruitable", true)
	resident.interactable.refresh_quest_marker()
	check(marker.visible, "Recruit waiting for assistance has marker")
	resident.set_meta("recruit_accepted", true)
	resident.interactable.refresh_quest_marker()
	check(marker.visible, "Escorted recruit remains an active task participant")
	resident.remove_meta("recruitable")
	resident.remove_meta("recruit_accepted")
	resident.interactable.refresh_quest_marker()
	check(not marker.visible, "After rescue, ordinary resident no longer marked")
	resident.current_dialogue_id = "borya_intro"
	resident.sanity = 85
	check(not DialogueManager.quest_topics(resident).is_empty(), "Lore quest marked before unlocking passage")
	DialogueManager.start_dialogue("borya_intro", resident)
	await wait_frames(8)
	check(overlay.panel.visible and overlay.choices_box.get_child_count() == 3, "Actual dialogue opens with its choices")
	check(overlay.layer > (main.get_node("Hud") as CanvasLayer).layer, "Modal dialogue stays above HUD")
	_check_layout(overlay)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/dialogue_1200_preview.png"))
	var proceed: Button = overlay.choices_box.get_child(0)
	if DisplayServer.get_name() == "headless":
		proceed.pressed.emit()
	else:
		var click := InputEventMouseButton.new()
		click.position = proceed.get_global_rect().get_center()
		click.global_position = click.position
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		get_viewport().push_input(click, true)
		click.pressed = false
		get_viewport().push_input(click, true)
	await wait_frames(5)
	check(GameManager.has_flag("secret_vent_unlocked") and overlay.choices_box.get_child_count() == 1, "Choice unlocks passage and replaces previous options")
	check(DialogueManager.quest_topics(resident).is_empty(), "Unlocked task no longer advertises quest")
	DialogueManager.close_dialogue()
	resident.current_dialogue_id = "marina_intro"
	DialogueManager.start_dialogue("marina_intro", resident)
	if DisplayServer.get_name() != "headless":
		get_window().size = Vector2i(800, 600)
	await wait_frames(10)
	_check_layout(overlay)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/dialogue_800_preview.png"))
	DialogueManager.close_dialogue()
	resident.current_dialogue_id = "lyokha_intro"
	DialogueManager.start_dialogue("lyokha_intro", resident)
	await wait_frames(8)
	check((overlay.choices_box.get_child(1) as Button).disabled, "Unavailable instruction visibly disabled")
	check(overlay.choices_box.get_child_count() == 4, "Long conversation keeps all choices")
	var scroll := overlay.scroll
	if scroll.get_v_scroll_bar().visible:
		scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
		await wait_frames(3)
	var last_choice := overlay.choices_box.get_child(3) as Button
	check(scroll.get_global_rect().encloses(last_choice.get_global_rect()), "Last choice reachable by scrolling")
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	get_viewport().push_input(event, true)
	await wait_frames(3)
	check(not DialogueManager.is_dialogue_active and not overlay.panel.visible, "Escape closes dialogue and releases input")
	print("DIALOGUE RESULT: ", failures)
	get_tree().quit(failures)

func _check_layout(overlay: DialogueOverlay) -> void:
	var viewport_rect := get_viewport().get_visible_rect()
	check(viewport_rect.encloses(overlay.panel.get_global_rect()), "Dialogue stays inside viewport")
	check(not overlay.speaker_lbl.get_global_rect().intersects(overlay.status_lbl.get_global_rect()), "Speaker and status do not overlap")
	check(not overlay.status_lbl.get_global_rect().intersects(overlay.text_lbl.get_global_rect()), "Status and speech do not overlap")
	check(not overlay.text_lbl.get_global_rect().intersects(overlay.choices_box.get_global_rect()), "Speech and choices do not overlap")
	for child: Button in overlay.choices_box.get_children():
		check(child.size.y >= 40 and child.size.x <= overlay.panel.size.x, "Choice sized for readability")
