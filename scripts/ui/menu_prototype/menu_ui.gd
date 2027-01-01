extends Control

signal action_requested(action: StringName)
signal menu_hovered(index: int)
signal option_changed(key: StringName, value: Variant)

const FONT = preload("res://assets/ui/menu_prototype/Oswald.ttf")
const INK := Color("e4d8bd")
const AMBER := Color("e6a34d")
const MUTED := Color("a7a399")
const ITEMS := ["Продолжить", "Новая игра", "Настройки", "Выход"]
var main := Control.new()
var desk := Control.new()
var inspect := Control.new()
var settings := Control.new()
var confirmed := Control.new()
var shade := ColorRect.new()
var title: Label
var role_title: Label
var hint: Label
var selected_title: Label
var inspect_title: Label
var inspect_note: Label
var buttons: Array[Button] = []
var lines: Array[ColorRect] = []
var options: Array[Control] = []
var rows: Array[Label] = []
var setting_buttons := {}
var mode := "main"
var active := 1
var can_continue := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sh := Shader.new()
	sh.code = "shader_type canvas_item; void fragment(){ float a=1.0-smoothstep(0.04,0.68,UV.x); COLOR=vec4(0.035,0.05,0.052,a*0.83); }"
	var sm := ShaderMaterial.new()
	sm.shader = sh
	shade.material = sm
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for p in [main, desk, inspect, settings, confirmed]:
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(p)
		p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	title = label(main, "ГИГАХРУЩ", 90)
	var display_font := FontVariation.new()
	display_font.base_font = FONT
	display_font.variation_opentype = {0x77676874: 700}
	title.add_theme_font_override("font", display_font)
	for i in ITEMS.size():
		var b := button(main, ITEMS[i])
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_entered.connect(func(): menu_hovered.emit(i))
		b.pressed.connect(func(): action_requested.emit([&"continue", &"new", &"settings", &"exit"][i]))
		buttons.append(b)
		var line := ColorRect.new()
		line.color = AMBER
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		main.add_child(line)
		lines.append(line)
	role_title = label(desk, "Выберите роль", 38)
	role_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint = label(desk, "A / D  ·  выбрать     Enter  ·  открыть     Esc  ·  назад", 18)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inspect_title = label(inspect, "", 34)
	inspect_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inspect_note = label(inspect, "", 19)
	inspect_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for l in [role_title, hint, inspect_title, inspect_note]:
		l.add_theme_color_override("font_shadow_color", Color("101619"))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 2)
	var back := button(inspect, "Закрыть дело")
	back.name = "Back"
	back.pressed.connect(func(): action_requested.emit(&"back"))
	var stamp := button(inspect, "Поставить печать")
	stamp.name = "Stamp"
	stamp.pressed.connect(func(): action_requested.emit(&"stamp"))
	selected_title = label(confirmed, "Назначение подтверждено", 36)
	selected_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	selected_title.add_theme_color_override("font_shadow_color", Color("101619"))
	var replay := button(confirmed, "Выбрать снова")
	replay.name = "Replay"
	replay.pressed.connect(func(): action_requested.emit(&"replay"))
	var settings_title := label(settings, "Настройки", 42)
	settings_title.name = "Title"
	for data in [["Общая громкость", &"master"], ["Окружение", &"ambience"]]:
		rows.append(label(settings, data[0], 22))
		var slider := HSlider.new()
		slider.min_value = 0
		slider.max_value = 100
		slider.value = 80 if data[1] == &"master" else 65
		settings.add_child(slider)
		slider.value_changed.connect(func(v: float): option_changed.emit(data[1], v))
		options.append(slider)
	for data in [["Полный экран", &"fullscreen"], ["Качество графики", &"quality"], ["Движение камеры", &"motion"]]:
		rows.append(label(settings, data[0], 21))
		var b := button(settings, "Изменить")
		b.pressed.connect(func(): action_requested.emit(data[1]))
		setting_buttons[data[1]] = b
		options.append(b)
	var sb := button(settings, "Назад")
	sb.name = "Back"
	sb.pressed.connect(func(): action_requested.emit(&"settings_back"))
	set_mode("main")
	set_active(1)
	resized.connect(layout)
	layout()

func label(parent: Control, s: String, font_size: int) -> Label:
	var l := Label.new()
	l.text = s
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", INK)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func button(parent: Control, s: String) -> Button:
	var b := Button.new()
	b.text = s
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.flat = true
	b.add_theme_font_override("font", FONT)
	b.add_theme_font_size_override("font_size", 27)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", AMBER)
	b.add_theme_color_override("font_pressed_color", AMBER)
	b.add_theme_color_override("font_disabled_color", Color("777b76"))
	parent.add_child(b)
	return b

func set_mode(next: String) -> void:
	mode = next
	main.visible = next in ["main", "leaving", "returning"]
	settings.visible = next == "settings"
	desk.visible = next == "desk"
	inspect.visible = next == "inspect"
	confirmed.visible = next == "confirmed"
	shade.visible = next in ["main", "settings", "leaving", "returning"]
	if is_inside_tree():
		layout()

func set_inspection_role(title_text: String, note_text: String) -> void:
	inspect_title.text = title_text
	inspect_note.text = note_text

func set_active(index: int) -> void:
	active = index
	for i in buttons.size():
		buttons[i].disabled = i == 0 and not can_continue
		buttons[i].add_theme_color_override("font_color", AMBER if i == active else INK)
		lines[i].visible = i == active and not buttons[i].disabled

func update_setting(key: StringName, value: Variant) -> void:
	if not setting_buttons.has(key):
		return
	var b: Button = setting_buttons[key]
	match key:
		&"fullscreen": b.text = "Включён" if value else "Выключен"
		&"quality": b.text = "Высокая" if value else "Экономная"
		&"motion": b.text = "Сокращено" if value else "Обычное"

func place(c: Control, x: float, y: float, w: float, h: float, scale_factor: float) -> void:
	c.position = Vector2(x, y) * scale_factor
	c.size = Vector2(w, h) * scale_factor

func font(c: Control, px: int, s: float) -> void:
	c.add_theme_font_size_override("font_size", maxi(12, roundi(px * s)))

func layout() -> void:
	var s := minf(size.x / 1152.0, size.y / 648.0)
	if s <= 0:
		return
	var w := size.x / s
	var h := size.y / s
	place(title, 72, 72, 570, 115, s)
	font(title, 90, s)
	for i in buttons.size():
		place(buttons[i], 105 + (5 if i == active else 0), 231 + i * 53, 310, 48, s)
		font(buttons[i], 32, s)
		place(lines[i], 72, 255 + i * 53, 24, 2, s)
	place(role_title, 0, 22, w, 56, s)
	font(role_title, 38, s)
	place(hint, 0, h - 43, w, 32, s)
	font(hint, 18, s)
	place(inspect_title, 0, 12, w, 46, s)
	font(inspect_title, 34, s)
	place(inspect_note, 0, 57, w, 30, s)
	font(inspect_note, 19, s)
	var back := inspect.get_node_or_null("Back") as Button
	var stamp := inspect.get_node_or_null("Stamp") as Button
	if back:
		place(back, 55, h - 63, 220, 42, s)
		font(back, 25, s)
	if stamp:
		place(stamp, w - 270, h - 63, 235, 42, s)
		font(stamp, 25, s)
	place(selected_title, 0, 28, w, 50, s)
	font(selected_title, 36, s)
	var replay := confirmed.get_node_or_null("Replay") as Button
	if replay:
		place(replay, w / 2 - 105, h - 65, 240, 42, s)
		font(replay, 25, s)
	var st := settings.get_node_or_null("Title") as Label
	if st:
		place(st, 72, 64, 440, 65, s)
		font(st, 42, s)
	for i in rows.size():
		place(rows[i], 72, 155 + i * 69, 255, 46, s)
		font(rows[i], 22, s)
		place(options[i], 345, 158 + i * 69, 210, 42, s)
		if options[i] is Button:
			font(options[i], 23, s)
	var sb := settings.get_node_or_null("Back") as Button
	if sb:
		place(sb, 72, h - 70, 200, 46, s)
		font(sb, 26, s)
