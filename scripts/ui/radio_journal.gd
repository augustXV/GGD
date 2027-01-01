extends Control

signal preview_requested(id: String)
signal primary_requested(id: String)
signal journal_requested
signal repeat_requested
signal aux_requested(kind: String)
signal close_requested
signal back_requested

const Desk := preload("res://scripts/ui/post_desk_scene.gd")
const Radio := preload("res://scripts/visual/post_radio.gd")
const FONT := preload("res://assets/ui/menu_prototype/Oswald.ttf")
const INK := Color("272119")
const BLUE := Color("233c62")
const OCHRE := Color("dca957")
const CREAM := Color("f6e7c4")
const STAMP := Color("8b3024")
const PHRASES := {
	"survey":"Пост, проверьте, что за лифтовым залом. Ждём доклада.",
	"route":"Сообщение прервано. Проверьте щит, может, удастся пройти в обход.",
	"clear":"У нас следы одержимых. Проверьте, откуда они идут.",
	"search":"Специалист на связь не вышел. Поищите его и доведите до лифта.",
	"escort":"Ремонтник ждёт у лифта. Одного к щиту не пустим.",
	"isolate":"По ветке идёт заражение. Надо её перекрыть.",
	"cargo":"Приказ управления. Заберите генератор. Подумайте, чем его заменить.",
	"boss":"Выясните, из-за чего мы там теряем людей. Устраните угрозу.",
	"seal":"Вывести жильцов к лифту. Когда все выйдут, опечатать отсек.",
	"team":"Ищите журнал звена. Служебный ящик доставьте на пост.",
	"draft":"Вручите повестку у проходной. Призывника сопроводите к лифту.",
	"signal":"Со старой проходной пришёл сигнал. Проверьте, кто там.",
	"network":"Авария в районной сети. Доберитесь до пульта и запустите ветку."
}

var viewport: SubViewport
var desk
var incoming: VBoxContainer
var gradient: TextureRect
var journal_left: VBoxContainer
var journal_right: VBoxContainer
var rows: VBoxContainer
var scroll: ScrollContainer
var detail_scroll: ScrollContainer
var source_label: Label
var floor_label: Label
var note_label: Label
var guide_label: Label
var warning_label: Label
var incoming_source: Label
var incoming_quote: Label
var incoming_warning: Label
var incoming_primary: Button
var primary: Button
var aux_back: Button
var free_button: Button
var cleaning_button: Button
var journal_exit: Button
var _replay: Tween
var stamp: Label
var sound: AudioStreamPlayer
var mode := ""
var preview_id := ""
var active_id := ""
var current_id := ""
var _offers: Array = []
var _titles: Dictionary = {}
var _guides: Dictionary = {}
var _row_buttons: Dictionary = {}
var _aux := ""
var _locked := false
var _pose := 0.0
var _tween: Tween
var _last_size := Vector2.ZERO
var _scale := 1.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	var holder := SubViewportContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.stretch = true
	add_child(holder)
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	holder.add_child(viewport)
	desk = Desk.new()
	viewport.add_child(desk)
	gradient = TextureRect.new()
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.34, 1.0])
	grad.colors = PackedColorArray([Color(0.025,0.036,0.028,0),Color(0.025,0.036,0.028,0.81),Color(0.025,0.036,0.028,0.98)])
	var gradient_tex := GradientTexture2D.new()
	gradient_tex.gradient = grad
	gradient_tex.fill_from = Vector2(0,0)
	gradient_tex.fill_to = Vector2(0,1)
	gradient.texture = gradient_tex
	gradient.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gradient.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(gradient)
	gradient.anchor_top = 0.61
	gradient.anchor_right = 1.0
	gradient.anchor_bottom = 1.0
	incoming = VBoxContainer.new()
	incoming.add_theme_constant_override("separation", 9)
	add_child(incoming)
	incoming.anchor_left = 0.055
	incoming.anchor_right = 0.95
	incoming.anchor_top = 0.64
	incoming.anchor_bottom = 0.97
	incoming_source = _label(incoming, 29, OCHRE, true)
	incoming_quote = _label(incoming, 41, CREAM, true)
	incoming_warning = _label(incoming, 23, CREAM)
	var actions := HBoxContainer.new()
	incoming.add_child(actions)
	actions.add_theme_constant_override("separation", 18)
	incoming_primary = _button(actions, "Принять вызов", true)
	incoming_primary.pressed.connect(_primary)
	_dark_action(_button(actions, "Повторить")).pressed.connect(func(): if not _locked: repeat_requested.emit())
	_dark_action(_button(actions, "К журналу")).pressed.connect(func(): if not _locked: journal_requested.emit())
	_dark_action(_button(actions, "Esc  Назад")).pressed.connect(func(): if not _locked: close_requested.emit())
	journal_left = VBoxContainer.new()
	journal_right = VBoxContainer.new()
	for pane in [journal_left, journal_right]:
		add_child(pane)
		pane.add_theme_constant_override("separation", 8)
		pane.mouse_filter = Control.MOUSE_FILTER_PASS
	_label(journal_left, 40, INK, true).text = "Вызовы"
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	journal_left.add_child(scroll)
	rows = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)
	var tabs := HBoxContainer.new()
	journal_left.add_child(tabs)
	tabs.add_theme_constant_override("separation", 4)
	_button(tabs, "История").pressed.connect(func(): if not _locked: aux_requested.emit("history"))
	_button(tabs, "Условия").pressed.connect(func(): if not _locked: aux_requested.emit("help"))
	var cleaning := _button(tabs, "Уборка")
	cleaning_button = cleaning
	cleaning.name = "Cleaning"
	cleaning.pressed.connect(func(): if not _locked: aux_requested.emit("clean"))
	detail_scroll = ScrollContainer.new()
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	journal_right.add_child(detail_scroll)
	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 12)
	detail_scroll.add_child(detail)
	source_label = _label(detail, 40, INK, true)
	floor_label = _label(detail, 29, INK, true)
	_rule(detail)
	note_label = _label(detail, 31, BLUE, true)
	note_label.add_theme_font_override("font", ThemeDB.fallback_font)
	guide_label = _label(detail, 27, INK, true)
	guide_label.add_theme_font_override("font", ThemeDB.fallback_font)
	warning_label = _label(detail, 25, STAMP, true)
	_rule(detail)
	primary = _button(journal_right, "", true)
	_stamp_action(primary)
	primary.pressed.connect(_primary)
	free_button = _button(journal_right, "Свободная вылазка")
	free_button.pressed.connect(func(): if not _locked: aux_requested.emit("lift"))
	aux_back = _button(journal_right, "Назад к записи")
	aux_back.pressed.connect(func(): if not _locked: back_requested.emit())
	journal_exit = _button(self, "Esc  Назад")
	journal_exit.pressed.connect(func(): close_requested.emit())
	journal_exit.hide()
	stamp = Label.new()
	stamp.text = "ПЕРЕДАН"
	stamp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stamp.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	stamp.add_theme_font_override("font", FONT)
	stamp.add_theme_color_override("font_color", STAMP)
	stamp.add_theme_font_size_override("font_size", 52)
	stamp.add_theme_stylebox_override("normal", _style(Color(0.91,0.79,0.60,0.92), STAMP, 3))
	stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stamp)
	stamp.hide()
	sound = AudioStreamPlayer.new()
	sound.bus = "UI"
	sound.volume_db = -12
	add_child(sound)
	incoming.hide()
	journal_left.hide()
	journal_right.hide()
	gradient.hide()
	resized.connect(_resize)
	set_process(false)
	hide()

func _style(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(width)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 5
	box.content_margin_bottom = 5
	return box

func _label(parent: Control, font_size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.set_meta("base_font_size", font_size)
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l

func _rule(parent: Control) -> void:
	var line := ColorRect.new()
	line.color = Color("8b3024")
	line.custom_minimum_size.y = 2
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)

func _button(parent: Control, title: String, main: bool = false) -> Button:
	var b := Button.new()
	b.set_meta("post_desk_audio", true)
	b.set_meta("base_font_size", 28 if main else 24)
	b.text = title
	b.add_theme_font_override("font", FONT)
	b.add_theme_font_size_override("font_size", 28 if main else 24)
	b.add_theme_color_override("font_color", INK if mode == "incoming" else INK)
	b.add_theme_color_override("font_hover_color", STAMP)
	b.add_theme_color_override("font_pressed_color", BLUE)
	b.add_theme_color_override("font_disabled_color", Color("685f50"))
	b.add_theme_stylebox_override("normal", _style(CREAM if main else Color(0.88,0.79,0.63,0.84), STAMP if main and mode != "incoming" else Color("a58b66"), 2 if main else 1))
	b.add_theme_stylebox_override("hover", _style(Color("f8e7c5"), STAMP, 2))
	b.add_theme_stylebox_override("pressed", _style(Color("cdb58b"), STAMP, 2))
	b.add_theme_stylebox_override("disabled", _style(Color("b9a589"), Color("93836c"), 1))
	var focus := _style(Color(0,0,0,0), BLUE, 3)
	b.add_theme_stylebox_override("focus", focus)
	b.custom_minimum_size.y = 42
	b.autowrap_mode = TextServer.AUTOWRAP_OFF
	b.clip_text = false
	b.add_theme_color_override("font_focus_color", INK)
	b.add_theme_color_override("font_hover_pressed_color", INK)
	parent.add_child(b)
	return b

func _resize() -> void:
	if not is_instance_valid(desk): return
	_last_size = size
	if is_instance_valid(journal_exit):
		journal_exit.position = Vector2(size.x * 0.02, size.y * 0.94)
		journal_exit.size = Vector2(130, 40) * clampf(size.y / 900.0, 0.65, 1.6)
	_scale = clampf(minf(size.x / 1600.0, size.y / 900.0), 0.65, 1.6)
	desk.set_pose(_pose, size.x / maxf(size.y, 1.0))
	_scale_fonts(self)
	if mode == "journal" and not _locked: _place_book()
	call_deferred("_place_book")

func _scale_fonts(node: Node) -> void:
	for child in node.get_children():
		if child is Control and child.has_meta("base_font_size"):
			child.add_theme_font_size_override("font_size", roundi(float(child.get_meta("base_font_size")) * _scale))
		if child != viewport: _scale_fonts(child)

func _place_book() -> void:
	if not is_inside_tree() or not is_instance_valid(desk) or not is_instance_valid(desk.camera) or not desk.camera.is_inside_tree() or viewport.size.x < 2 or viewport.size.y < 2: return
	var ratio := size / Vector2(viewport.size)
	for left in [true, false]:
		var rect: Rect2 = desk.page_rect(left)
		rect.position *= ratio
		rect.size *= ratio
		var margin := Vector2(rect.size.x * 0.055, rect.size.y * 0.065)
		rect.position += margin
		rect.size -= margin * 2
		var pane: Control = journal_left if left else journal_right
		pane.position = rect.position
		pane.size = rect.size

func _pose_step(t: float) -> void:
	_pose = t
	desk.set_pose(t, size.x / maxf(size.y, 1.0))

func _change(next: String, target: float, animate: bool) -> void:
	var was := mode
	mode = next
	set_process(true)
	desk.radio.set_pending(true)
	desk.radio.set_process(next == "incoming")
	show()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if _tween != null and _tween.is_valid(): _tween.kill()
	incoming.hide()
	journal_left.hide()
	journal_right.hide()
	gradient.visible = next == "incoming"
	journal_exit.visible = next == "journal"
	_locked = animate and (absf(_pose - target) > 0.001 or (was.is_empty() and next == "incoming"))
	if _locked:
		_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		if was.is_empty() and next == "incoming":
			_tween.tween_method(_open_step, 0.0, 1.0, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		else:
			_tween.tween_method(_pose_step, _pose, target, 0.55 if target == 1.0 else 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_tween.tween_callback(_finish_change)
	else:
		_pose_step(target)
		_finish_change()
	if was != next and next == "incoming": play("crackle")
	elif was != next and next == "journal": play("paper")

func _finish_change() -> void:
	_locked = false
	if mode == "incoming":
		incoming.show()
		call_deferred("_focus_primary")
	else:
		journal_left.show()
		journal_right.show()
		_place_book()
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		if is_instance_valid(primary) and primary.visible and not primary.disabled:
			call_deferred("_focus_primary")

func deactivate() -> void:
	if _tween != null and _tween.is_valid(): _tween.kill()
	if _replay != null and _replay.is_valid(): _replay.kill()
	_locked = false
	mode = ""
	journal_exit.hide()
	set_process(false)
	if is_instance_valid(desk) and is_instance_valid(desk.radio): desk.radio.set_process(false)
	sound.stop()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	stamp.hide()
	hide()

func play(kind: String) -> void:
	if DisplayServer.get_name() == "headless": return
	var stream: AudioStream
	match kind:
		"crackle": stream = Radio.crackle()
		"switch": stream = preload("res://assets/ui/menu_prototype/mechanical_switch.wav")
		"paper": stream = preload("res://assets/ui/menu_prototype/paper_move.wav")
		"stamp": stream = preload("res://assets/ui/menu_prototype/stamp_impact.wav")
	if stream:
		sound.stop()
		sound.stream = stream
		sound.play()

static func source(job: Dictionary) -> String:
	if job.is_empty(): return ""
	var parts := str(job.get("title", "")).split(" · ", false, 3)
	return parts[2] if parts.size() > 2 else "Пост"

static func floor_text(job: Dictionary) -> String:
	var n := str(job.get("number", ""))
	return n if n.to_lower().begins_with("этаж") else "Этаж " + n

static func phrase(job: Dictionary, guides: Dictionary) -> String:
	return PHRASES.get(str(job.get("kind", "")), guides.get(job.get("kind", ""), str(job.get("title", ""))))

static func detail(job: Dictionary) -> String:
	var parts := str(job.get("title", "")).split(" · ", false, 3)
	return parts[3] if parts.size() > 3 else ""

func show_incoming(job: Dictionary, active: Dictionary, guides: Dictionary, animate: bool) -> void:
	current_id = str(job.id)
	incoming_source.text = source(job).to_upper() + "  ·  " + floor_text(job).to_upper() + ("  ·  СРОЧНО" if int(job.priority) >= 80 else "")
	incoming_quote.text = "«" + phrase(job, guides) + "»"
	incoming_warning.text = ""
	if job.kind in ["cargo", "route", "draft", "seal"]:
		incoming_warning.text = str(guides.get(job.kind, ""))
	var replacing: bool = not active.is_empty() and active.id != job.id
	incoming_primary.text = "Сменить наряд" if replacing else "Принять вызов"
	if replacing: incoming_warning.text = ("Заменит: " + str(active.title) + ". " + incoming_warning.text).strip_edges()
	incoming_warning.visible = not incoming_warning.text.is_empty()
	_change("incoming", 0.0, animate)

func show_journal(offers: Array, id: String, active: Dictionary, titles: Dictionary, guides: Dictionary, can_clean: bool, message := "", animate := false) -> void:
	_offers = offers
	_titles = titles
	_guides = guides
	active_id = str(active.get("id", ""))
	preview_id = id
	_aux = ""
	aux_back.hide()
	var clean := journal_left.get_child(2).get_node("Cleaning") as Button
	clean.visible = can_clean
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	_row_buttons.clear()
	if offers.is_empty():
		_label(rows, 30, INK).text = "Новых вызовов нет"
	for job in offers:
		var b := _button(rows, "")
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.tooltip_text = str(job.title)
		b.add_theme_stylebox_override("normal", _style(Color(0,0,0,0), Color("a58b6655"), 1))
		b.add_theme_stylebox_override("hover", _style(Color("d4b680dd"), Color("8b6b42"), 2))
		b.add_theme_stylebox_override("pressed", _style(Color("ceb17c"), STAMP, 2))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = job.id
		_row_buttons[key] = b
		b.mouse_entered.connect(func(): if not _locked and _aux.is_empty(): preview_requested.emit(key))
		b.focus_entered.connect(func(): if not _locked and _aux.is_empty(): preview_requested.emit(key))
		b.pressed.connect(func(): if not _locked: preview_requested.emit(key))
	_refresh_rows()
	show_detail(_find(preview_id), active, message)
	if mode != "journal": _change("journal", 1.0, animate)
	else:
		journal_left.show()
		journal_right.show()
		_place_book()

func _find(id: String) -> Dictionary:
	for job in _offers:
		if job.id == id: return job
	return {}

func _refresh_rows() -> void:
	for job in _offers:
		var b := _row_buttons.get(job.id) as Button
		if not b: continue
		var mark := ("▸ " if job.id == preview_id else "  ") + ("! " if int(job.priority) >= 80 else "")
		b.add_theme_stylebox_override("normal", _style(Color("d4ad6a55") if job.id == preview_id else Color(0,0,0,0), Color("a58b6655"), 1))
		b.text = mark + str(_titles.get(job.kind, job.kind)) + ("  ·  Принят" if job.id == active_id else "") + "\n" + source(job) + " · " + floor_text(job)
		b.set_meta("base_font_size", 26)
		b.add_theme_font_size_override("font_size", roundi(26 * _scale))

func show_detail(job: Dictionary, active: Dictionary, message := "") -> void:
	if not job.is_empty(): preview_id = job.id
	_refresh_rows()
	_aux = ""
	aux_back.hide()
	primary.show()
	primary.disabled = false
	free_button.visible = active.is_empty() and not job.is_empty()
	warning_label.text = message
	warning_label.visible = not message.is_empty()
	if job.is_empty():
		source_label.text = "Журнал нарядов"
		floor_label.text = ""
		note_label.text = "Новых вызовов нет."
		guide_label.text = "Можно отправиться на свободную вылазку."
		primary.text = "Свободная вылазка"
	else:
		source_label.text = source(job)
		floor_label.text = floor_text(job) + "  ·  " + str(_titles.get(job.kind, job.kind))
		note_label.text = phrase(job, _guides)
		var extra := detail(job)
		guide_label.text = (extra + "\n\n" if not extra.is_empty() else "") + str(_guides.get(job.kind, ""))
		var plan: Dictionary = job.get("route_plan", {})
		if int(plan.get("count", 0)) > 0: guide_label.text += "\n\n" + str(plan.get("label", ""))
		if job.id == active_id:
			primary.text = "Собрать отряд"
		elif not active.is_empty():
			primary.text = "Сменить наряд"
			warning_label.text = "Заменит: " + str(active.title)
			warning_label.show()
		else:
			primary.text = "Принять вызов"

func show_receipt(job: Dictionary, outcome: String) -> void:
	if mode != "journal": _change("journal", 1.0, false)
	journal_left.show()
	journal_right.show()
	_aux = "receipt"
	free_button.hide()
	source_label.text = str(job.get("title", source(job)))
	floor_label.text = floor_text(job)
	note_label.text = outcome
	guide_label.text = ""
	warning_label.visible = false
	primary.text = "Передать рапорт"
	primary.show()
	primary.disabled = false
	aux_back.hide()
	_place_book()

func show_aux(kind: String, lines: String) -> void:
	_aux = kind
	free_button.hide()
	source_label.text = "История рапортов" if kind == "history" else "Оплата и правила службы"
	floor_label.text = ""
	note_label.text = ""
	guide_label.text = lines
	warning_label.hide()
	primary.hide()
	aux_back.show()
	aux_back.grab_focus()
	detail_scroll.scroll_vertical = 0

func close_aux() -> bool:
	if _aux.is_empty() or _aux == "receipt": return false
	back_requested.emit()
	return true

func move_preview(delta: int) -> void:
	if _locked or not _aux.is_empty() or _offers.is_empty(): return
	var index := 0
	for i in _offers.size():
		if _offers[i].id == preview_id: index = i
	index = clampi(index + delta, 0, _offers.size() - 1)
	var key: String = _offers[index].id
	preview_requested.emit(key)
	var b := _row_buttons.get(key) as Button
	if b:
		b.grab_focus()
		scroll.ensure_control_visible(b)

func _primary() -> void:
	if not _locked: primary_requested.emit(current_id if mode == "incoming" else preview_id)

func transmit_stamp() -> void:
	_locked = true
	primary.disabled = true
	stamp.position = journal_right.position + journal_right.size * Vector2(0.06,0.42)
	stamp.size = journal_right.size * Vector2(0.88,0.16)
	stamp.pivot_offset = stamp.size * 0.5
	stamp.scale = Vector2(1.12,1.12)
	stamp.modulate.a = 1
	stamp.show()
	play("stamp")
	if _tween != null and _tween.is_valid(): _tween.kill()
	_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_property(stamp, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_interval(0.30)
	_tween.tween_property(stamp, "modulate:a", 0.0, 0.16)
	_tween.tween_callback(func(): stamp.hide(); _locked = false)

func _process(_delta: float) -> void:
	if visible and size != _last_size: _resize()

func current_primary() -> Button:
	return incoming_primary if mode == "incoming" else primary

func repeat_phrase() -> void:
	if mode != "incoming" or _locked: return
	play("crackle")
	if _replay != null and _replay.is_valid(): _replay.kill()
	incoming_quote.modulate.a = 0.35
	_replay = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_replay.tween_property(incoming_quote, "modulate:a", 1.0, 0.18)

func _open_step(t: float) -> void:
	_pose_step(0.0)
	desk.camera.fov *= lerpf(1.10, 1.0, t)

func set_clean_status(status: String) -> void:
	cleaning_button.text = "Уборка"
	cleaning_button.tooltip_text = status
	# Keep the deadline with the cleanup action, not on every page.
	cleaning_button.text = "Уборка · " + ("срыв" if status == "Подвоз сорван" else status.trim_prefix("До срыва поставок: ").get_slice(" ", 0) + " ц.")

func _focus_primary() -> void:
	if not is_inside_tree() or not is_visible_in_tree(): return
	var target := current_primary()
	if is_instance_valid(target) and target.is_inside_tree() and target.is_visible_in_tree() and not target.disabled:
		target.grab_focus()

func _dark_action(b: Button) -> Button:
	b.add_theme_color_override("font_color", CREAM)
	b.add_theme_color_override("font_focus_color", CREAM)
	b.add_theme_color_override("font_hover_color", CREAM)
	b.add_theme_color_override("font_pressed_color", CREAM)
	b.add_theme_color_override("font_hover_pressed_color", CREAM)
	b.add_theme_stylebox_override("normal", _style(Color("24332ce8"), Color("8b7959"), 1))
	b.add_theme_stylebox_override("hover", _style(Color("36473b"), OCHRE, 2))
	b.add_theme_stylebox_override("pressed", _style(Color("19231e"), OCHRE, 2))
	b.add_theme_stylebox_override("focus", _style(Color(0,0,0,0), OCHRE, 2))
	return b

func _stamp_action(b: Button) -> void:
	for state in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, CREAM)
	b.add_theme_stylebox_override("normal", _style(STAMP, Color("62241d"), 2))
	b.add_theme_stylebox_override("hover", _style(Color("a44231"), Color("62241d"), 2))
	b.add_theme_stylebox_override("pressed", _style(Color("70271e"), Color("62241d"), 2))
	b.add_theme_stylebox_override("focus", _style(Color(0,0,0,0), Color("dca957"), 3))
