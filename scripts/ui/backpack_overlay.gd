extends Control

const TONES := {"resource": Color("#4c5342"), "module": Color("#61533c"), "request": Color("#584641"), "reserved": Color("#373939")}
var modal := ColorRect.new()
var grid := GridContainer.new()
var scroll := ScrollContainer.new()
var title := Label.new()
var info := Label.new()
var consumables := Label.new()
var detail := Label.new()
var drop := Button.new()
var close_button := Button.new()
var selected: Dictionary = {}
var _owns_pause := false
var _cells: Array[Dictionary] = []

func _ready() -> void:
	name = "BackpackOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 5
	add_child(modal)
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal.color = Color(0.025, 0.023, 0.02, 0.72)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var center := CenterContainer.new()
	modal.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	panel.custom_minimum_size.x = 480
	panel.add_theme_stylebox_override("panel", _plate(Color("#201f1b"), 16))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	panel.add_child(body)
	var head := HBoxContainer.new()
	body.add_child(head)
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	close_button.text = "Закрыть  [I]"
	close_button.pressed.connect(close)
	head.add_child(close_button)
	info.text = "СБОР И ПЕРЕНОСКА  /  ОБЩИЙ РЮКЗАК"
	info.add_theme_color_override("font_color", Color("#b9ab89"))
	info.add_theme_font_size_override("font_size", 13)
	body.add_child(info)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	scroll.add_child(grid)
	consumables.add_theme_font_size_override("font_size", 14)
	body.add_child(consumables)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size = Vector2(320, 44)
	body.add_child(detail)
	drop.text = "Выложить на пол"
	drop.disabled = true
	drop.pressed.connect(_drop_selected)
	body.add_child(drop)
	modal.hide()
	resized.connect(_resize_panel)
	ExpeditionManager.cargo_changed.connect(refresh)
	ExpeditionManager.expedition_started.connect(func(_sector_name: String): refresh())
	ExpeditionManager.squad_dismissed.connect(_dismiss)
	EconomyManager.resources_changed.connect(func(_resources: Dictionary): _refresh_consumables())
	refresh()

func _plate(color: Color, margin: float = 4) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("#807359")
	style.set_border_width_all(1)
	style.set_content_margin_all(margin)
	return style

func _input(event: InputEvent) -> void:
	if event is not InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_I and (modal.visible or ExpeditionManager.is_expedition_active):
		get_viewport().set_input_as_handled()
		if modal.visible:
			close()
		else:
			open()
	elif event.physical_keycode == KEY_ESCAPE and modal.visible:
		get_viewport().set_input_as_handled()
		close()

func open() -> void:
	if modal.visible or not ExpeditionManager.is_expedition_active or GameManager.is_game_over or DialogueManager.is_dialogue_active or get_tree().paused:
		return
	modal.show()
	_owns_pause = true
	get_tree().paused = true
	selected.clear()
	refresh()
	close_button.grab_focus()

func close() -> void:
	if not modal.visible:
		return
	modal.hide()
	if _owns_pause and not GameManager.is_game_over:
		get_tree().paused = false
	_owns_pause = false
	selected.clear()

func _dismiss() -> void:
	close()
	refresh()

func _exit_tree() -> void:
	if _owns_pause and not GameManager.is_game_over:
		get_tree().paused = false

func _resize_panel() -> void:
	var rows := ceili(float(ExpeditionManager.cargo_capacity) / 6.0)
	var height := maxf(rows * 66.0, grid.get_combined_minimum_size().y + 2.0)
	scroll.custom_minimum_size.y = clampf(height, 100.0, maxf(100, size.y - 260))
	
func refresh() -> void:
	if not modal.visible:
		return
	title.text = "%d / %d ЯЧЕЕК" % [ExpeditionManager.carried_weight(), ExpeditionManager.cargo_capacity]
	_resize_panel()
	_refresh_consumables()
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	_cells.clear()
	var used := 0
	for entry: Dictionary in ExpeditionManager.backpack_entries():
		entry["slot"] = used
		for cell in entry.cells:
			_add_cell(entry, cell)
			used += 1
	for cell in maxi(0, ExpeditionManager.cargo_capacity - used):
		_add_cell({}, 0)
	_select({})
	_resize_panel.call_deferred()
	
func _refresh_consumables() -> void:
	consumables.text = "Расходники отдельно   •   Патроны %d   Химия %d" % [EconomyManager.get_amount("ammo"), EconomyManager.get_amount("meds")]

func _add_cell(entry: Dictionary, index: int) -> void:
	var cell := Button.new()
	cell.custom_minimum_size = Vector2(66, 62)
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_font_size_override("font_size", 13)
	grid.add_child(cell)
	if entry.is_empty():
		cell.disabled = true
		cell.add_theme_stylebox_override("disabled", _plate(Color("#292722")))
		cell.tooltip_text = "Свободная ячейка"
		return
	cell.text = str(entry.short) if index == 0 else "%d/%d" % [index + 1, entry.cells]
	var icon_id := str(entry.id if entry.kind in ["resource", "reserved"] else entry.kind)
	var icon_path := "res://assets/ui/backpack/" + icon_id + ".svg"
	if ResourceLoader.exists(icon_path):
		cell.icon = load(icon_path)
		cell.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		cell.add_theme_constant_override("icon_max_width", 24)
	cell.tooltip_text = "%s · %d яч." % [entry.label, entry.cells]
	cell.add_theme_stylebox_override("normal", _plate(TONES[entry.kind]))
	cell.add_theme_stylebox_override("pressed", _plate(TONES[entry.kind].lightened(0.22)))
	cell.toggle_mode = true
	_cells.append({"button":cell, "slot":entry.slot})
	cell.pressed.connect(_select.bind(entry))

func _select(entry: Dictionary) -> void:
	selected = entry.duplicate()
	for cell: Dictionary in _cells:
		cell.button.set_pressed_no_signal(cell.slot == entry.get("slot", -1))
	drop.disabled = entry.is_empty() or entry.kind == "reserved" or not is_instance_valid(ExpeditionManager.active_sector)
	if entry.is_empty():
		detail.text = "Выберите предмет. Выложенный груз можно подобрать снова до ухода с этажа."
	else:
		detail.text = "%s · %d яч.\n%s" % [entry.label, entry.cells, "Место занято при эвакуации или переноске." if entry.kind == "reserved" else "Груз попадёт на склад после возвращения."]

func _drop_selected() -> void:
	if drop.disabled or selected.is_empty():
		return
	var actor := ExpeditionManager.squad_manager.get_active_leader() if is_instance_valid(ExpeditionManager.squad_manager) else null
	if not ExpeditionManager.drop_backpack_item(selected.kind, selected.id, actor):
		detail.text = "Сейчас невозможно выложить этот груз."
