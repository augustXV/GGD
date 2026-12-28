extends Control

const PORTRAIT := preload("res://scripts/ui/hud_portrait.gd")

func _ready() -> void:
	call_deferred("_run")

func _run() -> void:
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 7)
	add_child(grid)
	grid.position = Vector2(8, 8)
	var failures := 0
	var keys: Dictionary = {}
	var specs := DirAccess.get_files_at("res://data/residents")
	specs.append("../semyonich_data.tres")
	for file: String in specs:
		if not file.ends_with(".tres"):
			continue
		var data := load("res://data/residents/" + file) as ResidentData
		if data == null:
			failures += 1
			continue
		var spec: Array = ActorVisual.person(data)
		var cell := VBoxContainer.new()
		cell.custom_minimum_size = Vector2(153, 184)
		grid.add_child(cell)
		var portrait := PORTRAIT.create()
		cell.add_child(portrait)
		PORTRAIT.populate(portrait, data)
		var texture := TextureRect.new()
		texture.texture = portrait.get_texture()
		texture.custom_minimum_size = Vector2(132, 156)
		texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		cell.add_child(texture)
		var label := Label.new()
		label.text = data.resident_name
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 13)
		cell.add_child(label)
		var skins: Array[Node] = portrait.find_children("ActorVisual", "Node3D", true, false)
		var skin := skins[0] as ActorVisual if not skins.is_empty() else null
		var valid := skin != null and not keys.has(spec[0]) and not str(skin._clips.get("idle", "")).is_empty() and not str(skin._clips.get("walk", "")).is_empty() and not str(skin._clips.get("run", "")).is_empty() and not str(skin._clips.get("attack", "")).is_empty()
		if valid:
			print("PASS: ", spec[0], " for ", data.default_dialogue_id, " (idle/walk/run/attack + portrait)")
		else:
			print("FAIL: ", data.default_dialogue_id, " -> ", spec[0], " clips: ", skin._clips if skin != null else {})
			failures += 1
		keys[spec[0]] = true
	if keys.size() != ActorVisual.PERSONS.size() or keys.size() != 26:
		print("FAIL: named model count ", keys.size())
		failures += 1
	if DisplayServer.get_name() != "headless":
		for i in range(12):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(preload("res://tests/test_artifacts.gd").path("res://.godot/named_skin_contact_sheet.png"))
	print("NAMED SKINS RESULT: ", keys.size(), " unique, ", failures, " failures")
	get_tree().quit(failures)