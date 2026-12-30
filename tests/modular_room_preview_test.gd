extends "res://scripts/expedition/room_preview.gd"
var failures := 0
func _ready() -> void:
	super._ready()
	call_deferred("_test")
func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok:
		failures += 1
func fingerprint() -> String:
	var rows := []
	for node in room.find_children("*","MeshInstance3D",true,false):
		rows.append([str(room.to_local(node.global_position)),str(node.scale)])
	return var_to_str(rows).sha256_text()
func capture(name: String) -> void:
	var tag := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-tag="):
			tag = arg.trim_prefix("--capture-tag=").get_file()
	if DisplayServer.get_name() == "headless" or tag.is_empty():
		return
	var path := "res://doc/modular-preview-"+name+"-"+tag+".png"
	if FileAccess.file_exists(path):
		check(false,"refuse to overwrite evidence")
		return
	for i in 12:
		await get_tree().physics_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path(path))
func _test() -> void:
	while not is_instance_valid(room):
		await get_tree().process_frame
	for i in modules.item_count:
		if modules.get_item_text(i) == "room_template_1x1":
			modules.select(i)
	for i in variant.item_count:
		if variant.get_item_text(i) == "storage":
			variant.select(i)
	check(rebuild(),"storage template rebuild")
	var first := fingerprint()
	check(room.get_meta("room_style") == "storage" and room.find_children("*","MeshInstance3D",true,false).size() > 5,"real furnishings")
	await capture("storage")
	check(rebuild() and fingerprint() == first,"same seed, same geometry")
	check(generator._placed_rooms.size() == 1 and generator.get_child_count() == 1,"one accepted module, no duplicate")
	seed_number.value = 54321
	check(rebuild() and fingerprint() != first,"different seed changes furnishings")
	seed_number.value = 54320
	for i in variant.item_count:
		if variant.get_item_text(i) == "service":
			variant.select(i)
	check(rebuild() and fingerprint() != first,"different furnishing variant")
	await capture("service")
	for i in modules.item_count:
		if modules.get_item_text(i) == "room_atrium_2x2":
			modules.select(i)
	module_rotation.select(1)
	check(rebuild() and room.grid_size == Vector2i(2,2) and room.rotation_steps == 1 and room.get_meta("room_style") == "atrium","registered atrium rotation and real style")
	await capture("atrium")
	get_tree().quit(1 if failures else 0)
