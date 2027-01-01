extends SceneTree

var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label)

func _run() -> void:
	await process_frame
	var baseline := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var menu = load("res://scenes/role_menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await process_frame
	menu._action(&"new")
	menu._skip()
	await create_timer(0.4).timeout
	check(menu.state == menu.State.ROLE_SELECTION, "role selection")
	check(absf(menu.cam.position.y - menu.desk_position.y) < 0.03, "raised selection camera")
	menu.start(true)
	for i in 8: await process_frame
	var post = root.get_node("GameManager").get("service_post")
	check(is_instance_valid(post), "liquidator post")
	if is_instance_valid(post):
		post.use("people")
		await process_frame
		post.board.close()
		post.use("radio")
		await process_frame
		post.board.close()
	if is_instance_valid(current_scene): current_scene.queue_free()
	for i in 8: await process_frame
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	check(orphans <= baseline, "orphan nodes: %d (baseline %d)" % [orphans, baseline])
	if failures > 0: Node.print_orphan_nodes()
	print("MENU_LIFECYCLE failures=", failures)
	quit(failures)
