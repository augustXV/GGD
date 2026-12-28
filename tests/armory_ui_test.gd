extends Node

var failures := 0
func check(ok: bool,label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok: failures += 1

func _ready() -> void:
	call_deferred("_run")

func frames(n: int) -> void:
	for i in n: await get_tree().process_frame

func _run() -> void:
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25: await get_tree().physics_frame
	for key in ["parts","meds","fuel","ammo"]: EconomyManager.add_resource(key,60)
	for room_slot in get_tree().get_nodes_in_group("convertible_rooms"):
		if room_slot.room_can_build() and room_slot.build("armory"): break
	check(Armory.powered(),"Bench powered")
	Armory.level = 5
	for key in Armory.C.SPECIAL: Armory.known[key] = true
	var spare := Armory.make_part("powder_grip_1")
	spare.hp = 57
	Armory.spares[spare.id] = spare
	Armory.open_bench()
	var ui = Armory.ui
	await frames(6)
	check(ui.visible and ui.preview != null and ui.preview.model!=null,"Bench and isolated model open")
	check(ui.preview.viewport.render_target_update_mode==SubViewport.UPDATE_WHEN_VISIBLE,"Viewport active only on bench")
	var saved_guns := Armory.guns.duplicate(true)
	var saved_spares := Armory.spares.duplicate(true)
	var budget := EconomyManager.get_all().duplicate(true)
	ui._pick_slot("grip")
	ui.stock_filter = 1
	ui._catalog()
	var i := -1
	for n in ui.catalog_entries.size():
		if ui.catalog_entries[n].stock and ui.catalog_entries[n].part.id==spare.id: i=n
	check(i>=0,"Stock filter discovers individually worn module")
	if i>=0: ui._preview_part(i)
	var trial: Dictionary = ui._draft_gun()
	check(trial.parts.grip.hp==57 and trial.parts.grip.key==spare.key,"Preview individual module state")
	check(Armory.guns==saved_guns and Armory.spares==saved_spares and EconomyManager.get_all()==budget,"Preview does not touch stock, funds or owned items")
	ui._cancel_preview()
	check(ui.pending_spare==0 and Armory.guns==saved_guns,"Cancel existing item preview")
	var viewport_before: SubViewport = ui.preview.viewport
	ui._tab(1)
	ui._family("air")
	ui.stock_filter = 0
	ui._pick_slot("frame")
	var pick := -1
	for n in ui.catalog_entries.size():
		if ui.catalog_entries[n].part.key=="air_frame_1": pick=n
	check(pick>=0,"Catalog available variants")
	if pick>=0: ui._preview_part(pick)
	check(ui.plan.frame=="air_frame_1" and ui._draft_gun().parts.frame.key=="air_frame_1","Assembly trial shown")
	var plan: Dictionary = ui.plan.duplicate()
	ui.fit_filter=2
	ui._catalog()
	check(ui.catalog_entries.size()>0,"Incompatible modules visible")
	if not ui.catalog_entries.is_empty(): ui._preview_part(0)
	check(ui.plan==plan and not ui.note.is_empty(),"Incompatibility explained, draft preserved")
	ui.fit_filter=0
	ui._catalog()
	check(Armory.guns==saved_guns and Armory.spares==saved_spares and EconomyManager.get_all()==budget,"Assembly trial does not spend")
	check(ui.preview.viewport==viewport_before,"One viewport reused between pages and family changes")
	var all_models := true
	for f in Armory.C.FAMILIES:
		ui._family(f)
		await frames(1)
		all_models = all_models and ui.preview.model.slot_nodes.size()==11
	check(all_models,"All family previews have eleven selectable nodes")
	ui._family("air")
	ui._pick_slot("frame")
	ui.preview.reset_view()
	await frames(6)
	var dimensions := get_viewport().get_visible_rect().size
	print("LAYOUT ",dimensions," panel=",ui.panel.get_global_rect()," min=",ui.panel.get_combined_minimum_size()," view=",ui.preview.view.size," physical=",DisplayServer.window_get_size())
	check(ui.panel.get_global_rect().end.x<=dimensions.x+1.0 and ui.panel.get_global_rect().end.y<=dimensions.y+1.0,"Responsive panel within screen")
	check(ui.preview.view.size.x>=240 and ui.preview.view.size.y>=185,"Usable view at requested resolution")
	var p = ui.preview.model.slot_nodes["frame"]
	var pointer: Vector2 = ui.preview.camera.unproject_position(p.global_position)
	check(not ui.preview.pick_slot(pointer).is_empty(),"Projected model node selection")
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = Vector2(100,80)
	motion.relative = Vector2(14,9)
	ui.preview.down_at = Vector2.ZERO
	var old_yaw: float = ui.preview.yaw
	ui.preview._pointer(motion)
	check(not is_equal_approx(ui.preview.yaw,old_yaw),"Drag rotates camera")
	motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
	var old_focus: Vector3 = ui.preview.focus
	ui.preview._pointer(motion)
	check(ui.preview.focus!=old_focus,"Right drag pans camera")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	var old_zoom: float = ui.preview.zoom
	ui.preview._pointer(wheel)
	check(ui.preview.zoom<old_zoom,"Wheel zooms model")
	if DisplayServer.get_name()!="headless":
		ui.preview.reset_view()
		ui.preview.yaw += PI * 0.8
		ui.preview.pitch = 0.36
		ui.preview._update_camera()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/armory_rotated_%dx%d.png" % [DisplayServer.window_get_size().x,DisplayServer.window_get_size().y]))
	ui.preview.reset_view()
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/armory_bench_%dx%d.png" % [DisplayServer.window_get_size().x,DisplayServer.window_get_size().y]))
	ui.preview.set_exploded(true)
	await get_tree().create_timer(0.45,true).timeout
	check(ui.preview.explode_amount>0.95,"Smooth exploded layout")
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/armory_exploded_%dx%d.png" % [DisplayServer.window_get_size().x,DisplayServer.window_get_size().y]))
	ui.preview.set_exploded(false)
	await get_tree().create_timer(0.45,true).timeout
	check(ui.preview.explode_amount<0.05,"Smooth reverse assembly")
	ui._cancel_preview()
	check(ui.plan==Armory.defaults("air"),"Reset draft")
	for i2 in [2,3,4]:
		ui._tab(i2)
		check(ui.preview.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED,"Viewport off outside workbench "+str(i2))
	ui.close()
	check(not ui.visible and ui.preview.viewport.render_target_update_mode==SubViewport.UPDATE_DISABLED and not get_tree().paused,"Close releases viewport and pause")
	print("ARMORY UI RESULT: ",failures)
	get_tree().quit(failures)
