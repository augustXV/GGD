extends Node

var failures := 0
var checks := 0
var captures := false
var output_dir := ""

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL: ", message)

func wait_frames(count: int = 8) -> void:
	for i in count: await get_tree().process_frame

func wait_ui(seconds: float = 0.7) -> void:
	await get_tree().create_timer(seconds, true).timeout

func capture(stage: String) -> void:
	if not captures: return
	for dims in [Vector2i(1280,720), Vector2i(1600,900), Vector2i(1920,1080), Vector2i(1024,768)]:
		get_window().size = dims
		await wait_frames(4)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		check(image != null and not image.is_empty(), "capture " + stage)
		if image:
			var name := "%s_%dx%d.png" % [stage,dims.x,dims.y]
			check(image.save_png(output_dir.path_join(name)) == OK, "save " + name)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	captures = DisplayServer.get_name() != "headless" and OS.get_cmdline_user_args().has("--capture-radio")
	if captures:
		output_dir = OS.get_environment("GGD_TEST_ARTIFACTS")
		if output_dir.is_empty(): output_dir = ProjectSettings.globalize_path("res://.godot/dev-tests/radio-review")
		DirAccess.make_dir_recursive_absolute(output_dir)
	call_deferred("run")

func run() -> void:
	var menu = load("res://scenes/role_menu.tscn").instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu
	await wait_frames(2)
	menu.start(true)
	await wait_frames(12)
	var post = GameManager.service_post
	check(is_instance_valid(post) and GameManager.liquidator, "role starts on post")
	var board = post.board
	var view = board.radio_view
	check(not board.main.visible, "no modal at spawn")
	post.player.global_position = Vector3(-3.4,0.4,-1.8)
	await wait_ui(0.5)
	await capture("post")
	post.use("radio")
	check(board.main.visible and board.radio_mode == "incoming", "physical incoming")
	await wait_ui(0.4)
	check(view.incoming.is_visible_in_tree(), "incoming visible")
	await capture("incoming")
	var first_id: String = board.radio_preview
	check(board.radio_seen.has(first_id) and post.orders.active.is_empty(), "read is not accept")
	board._radio_repeat()
	await wait_ui(0.2)
	board.close()
	check(not get_tree().paused, "close unpauses")
	check(post.open_nearby_menu(), "local J path")
	check(board.radio_mode == "journal", "J opens journal")
	await wait_ui()
	var jobs: Array = post.orders.offers.duplicate()
	check(not jobs.is_empty(), "real offers")
	if jobs.is_empty():
		get_tree().quit(1)
		return
	var original_target = post.target
	var original_route = post.route
	var first: Dictionary = jobs[0]
	for job in jobs:
		if job.kind == "survey":
			first = job
			break
	check(first.kind == "survey", "live survey available")
	board._radio_preview(first.id)
	check(post.orders.active.is_empty() and post.target == original_target and post.route == original_route, "preview has no gameplay effect")
	# Synthetic data is for layout only; the live orders remain untouched.
	var sample: Array = []
	var kinds := ["survey","route","clear","search","escort","isolate","cargo","boss","seal","team","draft","signal","network"]
	for kind in kinds:
		var item: Dictionary = first.duplicate(true)
		item.kind = kind
		item.id = "layout/" + kind
		item.title = "Проверка · 0042 · Управление → Жилой блок северного перехода · Длинное уточнение о повреждённом участке и состоянии оборудования"
		item.number = "0042"
		item.priority = 90
		sample.append(item)
		check(not view.phrase(item, post.orders.GUIDE).is_empty(), "phrase " + kind)
		check(view.floor_text(item) == "Этаж 0042", "floor " + kind)
	sample[0].route_plan = {"count":2, "label":"Обход через соседний блок"}
	view.show_journal(sample, sample[0].id, {}, post.orders.TITLES, post.orders.GUIDE, true)
	check(view.guide_label.text.contains("Обход через соседний блок"), "route complication")
	check(view.source({"title":"Без блока"}) == "Пост", "missing block")
	await wait_ui(0.2)
	check(view.rows.get_child_count() == 13, "all kinds displayed")
	await capture("long_entry_synthetic")
	view.show_journal([], "", {}, post.orders.TITLES, post.orders.GUIDE, false)
	check(view.primary.text == "Свободная вылазка", "empty list offers free sortie")
	view.set_clean_status("До срыва поставок: 2 цикл.")
	check(view.cleaning_button.text == "Уборка · 2 ц.", "cleanup deadline")
	view.set_clean_status("Подвоз сорван")
	check(view.cleaning_button.text == "Уборка · срыв", "cleanup blocked")
	board.refresh()
	await wait_ui(0.2)
	board._radio_primary(first.id)
	await wait_ui(0.65)
	check(post.orders.active.get("id","") == first.id, "accepted id")
	check(post.target == first.number, "accepted target")
	check(post.route >= 0, "accepted route")
	var next_id := ""
	for job in post.orders.offers:
		if job.id != first.id:
			next_id = job.id
			break
	if not next_id.is_empty():
		post.orders.evidence[first.id] = true
		board._radio_preview(next_id)
		check(post.orders.active.id == first.id and post.target == first.number, "preview keeps accepted task")
		board._radio_primary(next_id)
		check(post.orders.active.id == next_id and post.orders.evidence.has(first.id), "switch keeps evidence")
		board._radio_primary(first.id)
		check(post.orders.active.id == first.id and post.target == first.number, "switch back")
		post.orders.evidence.erase(first.id)
	board._radio_primary("missing-id")
	check(board.radio_message == "Вызов снят" and post.orders.active.id == first.id, "stale id rejected")
	board.radio_message = ""
	board.refresh()
	check(view.mode == "journal" and view.primary.text == "Собрать отряд", "accepted action")
	await capture("accepted")
	board._radio_primary(first.id)
	check(board.page == "lift", "squad preparation")
	var crew = post.crew()
	post.dispatch.assign([crew[0],crew[1]])
	board._launch()
	var overlay = get_tree().get_first_node_in_group("expedition_overlay")
	check(overlay.panel.visible, "alternate floor picker")
	overlay.close_btn.pressed.emit()
	await wait_frames()
	check(board.page == "lift" and post.dispatch.size() == 2, "back retains squad")
	board.primary.pressed.emit()
	check(ExpeditionManager.is_expedition_active, "real departure")
	await wait_frames(15)
	if first.kind == "survey":
		var sector = ExpeditionManager.active_sector
		var leader = ExpeditionManager.squad_manager.get_active_leader()
		var origin: Vector3 = leader.global_position
		for room in sector.room_bounds:
			if room != sector._entry_room:
				var center: Vector2 = sector.room_bounds[room].get_center()
				leader.global_position = Vector3(center.x,origin.y,center.y)
				post.check_patrol()
				leader.global_position = origin
				break
	ExpeditionManager.evacuate()
	await wait_frames(15)
	if post.orders.grade > 0:
		post.use("radio")
		await wait_ui(0.4)
		check(view.primary.text == "Передать рапорт", "receipt action")
		await capture("receipt")
		var before: int = EconomyManager.get_amount("ammo")
		var history_count: int = post.orders.history.size()
		board._radio_primary("")
		board._radio_primary("")
		await wait_ui(0.8)
		check(post.orders.grade == 0 and post.orders.history.size() == mini(history_count + 1,10), "report once")
		check(EconomyManager.get_amount("ammo") > before, "real reward")
		board.close()
	else:
		check(false, "real survey produced report")
	# Reopen/close repeatedly, including during the camera transition.
	var node_count: int = view.get_child_count()
	for i in 10:
		post.use("radio")
		board.close()
	check(view.get_child_count() == node_count, "no duplicate surface")
	check(view.incoming_primary.pressed.get_connections().size() == 1, "one primary connection")
	check(view.viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED and not view.is_processing(), "hidden desk stopped")
	check(not view.sound.playing, "sound stops on close")
	check(not get_tree().paused, "no stuck pause")
	GameManager._advance_phase()
	post.use("radio")
	check(not board.main.visible, "alarm blocks radio")
	GameManager.restart_game()
	await wait_frames(8)
	get_tree().current_scene.start(false)
	await wait_frames(8)
	check(not GameManager.liquidator and get_tree().current_scene.has_node("WardenOverlay"), "warden unaffected")
	print("RADIO_RESULT checks=", checks, " failures=", failures)
	get_tree().quit(1 if failures else 0)
