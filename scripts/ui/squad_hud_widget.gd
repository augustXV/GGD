class_name SquadHudWidget
extends Control

## Нижняя портретная панель отряда в стиле Disco Elysium (слоты 1–3 по центру внизу).
## Вертикальные карточки с портретной заглушкой, боковыми шкалами HP и Фона,
## подсветкой активного Лидера, приказами Z/X/C/V и таймером DOWNED 90 с.

const CARD_WIDTH: float = 136.0
const CARD_HEIGHT: float = 176.0
const CARD_GAP: float = 12.0

var _main_vbox: VBoxContainer
var _cards_hbox: HBoxContainer
var _hint_lbl: Label
var _card_nodes: Array[Dictionary] = []
var _blink_t: float = 0.0

func _ready() -> void:
	name = "SquadHudWidget"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	offset_left = -230.0
	offset_top = -206.0
	offset_right = 230.0
	offset_bottom = -6.0
	pivot_offset = Vector2(230.0, 200.0)
	scale = Vector2(0.45, 0.45)

	_main_vbox = VBoxContainer.new()
	_main_vbox.alignment = BoxContainer.ALIGNMENT_END
	_main_vbox.add_theme_constant_override("separation", 6)
	_main_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_main_vbox)

	_cards_hbox = HBoxContainer.new()
	_cards_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards_hbox.add_theme_constant_override("separation", roundi(CARD_GAP))
	_main_vbox.add_child(_cards_hbox)

	for i: int in range(3):
		_card_nodes.append(_create_de_card(i))

	_hint_lbl = Label.new()
	_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_lbl.text = "[Tab / 1–3] Боец   [Z] За мной   [X] Держать   [C] Задача / Спасти   [V] К лифту!"
	_hint_lbl.add_theme_font_size_override("font_size", 11)
	_hint_lbl.modulate = Color(0.76, 0.74, 0.66, 0.9)
	_main_vbox.add_child(_hint_lbl)

	visible = false

func _create_de_card(slot_idx: int) -> Dictionary:
	var slot_holder := Control.new()
	slot_holder.custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT + 8.0)
	slot_holder.mouse_filter = Control.MOUSE_FILTER_PASS
	_cards_hbox.add_child(slot_holder)

	var card := PanelContainer.new()
	card.position = Vector2(0.0, 8.0)
	card.size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.09, 0.08, 0.92)
	style.border_color = Color(0.36, 0.34, 0.28, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(2)
	style.set_content_margin_all(6)
	card.add_theme_stylebox_override("panel", style)
	slot_holder.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	# Верхняя строка: номер слота и роль
	var header_row := HBoxContainer.new()
	vbox.add_child(header_row)

	var num_lbl := Label.new()
	num_lbl.text = "[%d]" % (slot_idx + 1)
	num_lbl.add_theme_font_size_override("font_size", 12)
	num_lbl.modulate = Color(0.88, 0.76, 0.42)
	header_row.add_child(num_lbl)

	var role_lbl := Label.new()
	role_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	role_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	role_lbl.text = "ОТРЯД"
	role_lbl.add_theme_font_size_override("font_size", 10)
	header_row.add_child(role_lbl)

	# Центральный блок Disco Elysium: левая шкала (HP) + портрет + правая шкала (Фон)
	var mid_row := HBoxContainer.new()
	mid_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_row.add_theme_constant_override("separation", 5)
	vbox.add_child(mid_row)

	var hp_bar := ProgressBar.new()
	hp_bar.custom_minimum_size = Vector2(8, 0)
	hp_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hp_bar.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP
	hp_bar.show_percentage = false
	hp_bar.max_value = 100.0
	hp_bar.value = 100.0
	var hp_fill := StyleBoxFlat.new()
	hp_fill.bg_color = Color(0.82, 0.24, 0.20, 1.0)
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.16, 0.14, 0.13, 1.0)
	hp_bar.add_theme_stylebox_override("fill", hp_fill)
	hp_bar.add_theme_stylebox_override("background", bar_bg)
	mid_row.add_child(hp_bar)

	# Портретная рамка с индустриальным силуэтом персонажа
	var portrait_frame := ColorRect.new()
	portrait_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	portrait_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	portrait_frame.color = Color(0.18, 0.21, 0.19, 1.0)
	mid_row.add_child(portrait_frame)

	var silhouette_head := ColorRect.new()
	silhouette_head.set_anchors_preset(Control.PRESET_CENTER_TOP)
	silhouette_head.offset_left = -14.0
	silhouette_head.offset_top = 14.0
	silhouette_head.offset_right = 14.0
	silhouette_head.offset_bottom = 44.0
	silhouette_head.color = Color(0.58, 0.56, 0.50, 0.85)
	portrait_frame.add_child(silhouette_head)

	var silhouette_body := ColorRect.new()
	silhouette_body.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	silhouette_body.offset_left = 10.0
	silhouette_body.offset_top = -46.0
	silhouette_body.offset_right = -10.0
	silhouette_body.offset_bottom = 0.0
	silhouette_body.color = Color(0.42, 0.44, 0.39, 0.85)
	portrait_frame.add_child(silhouette_body)

	var hp_num_lbl := Label.new()
	hp_num_lbl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hp_num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hp_num_lbl.offset_top = -18.0
	hp_num_lbl.add_theme_font_size_override("font_size", 11)
	hp_num_lbl.text = "100 HP"
	portrait_frame.add_child(hp_num_lbl)

	var contam_bar := ProgressBar.new()
	contam_bar.custom_minimum_size = Vector2(8, 0)
	contam_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contam_bar.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP
	contam_bar.show_percentage = false
	contam_bar.max_value = 100.0
	contam_bar.value = 0.0
	var contam_fill := StyleBoxFlat.new()
	contam_fill.bg_color = Color(0.84, 0.68, 0.22, 1.0)
	contam_bar.add_theme_stylebox_override("fill", contam_fill)
	contam_bar.add_theme_stylebox_override("background", bar_bg)
	mid_row.add_child(contam_bar)

	# Имя бойца
	var name_lbl := Label.new()
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.clip_text = true
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.text = "Управдом"
	vbox.add_child(name_lbl)

	# Плашка статуса / приказа Z-X-C-V или таймера DOWNED
	var status_lbl := Label.new()
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_lbl.add_theme_font_size_override("font_size", 11)
	status_lbl.text = "ЗА МНОЙ"
	vbox.add_child(status_lbl)

	card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb: InputEventMouseButton = ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and ExpeditionManager.squad_manager != null:
				ExpeditionManager.squad_manager.select_leader(slot_idx)
	)

	return {
		"holder": slot_holder,
		"card": card,
		"style": style,
		"name_lbl": name_lbl,
		"role_lbl": role_lbl,
		"hp_bar": hp_bar,
		"contam_bar": contam_bar,
		"hp_num_lbl": hp_num_lbl,
		"status_lbl": status_lbl,
		"portrait": portrait_frame,
	}
func _process(delta: float) -> void:
	var mgr: SquadManager = ExpeditionManager.squad_manager
	if not ExpeditionManager.is_expedition_active or mgr == null or mgr.members.is_empty():
		visible = false
		return

	visible = true
	_blink_t += delta * 6.0
	var members: Array[PlayerController] = mgr.members

	for i: int in range(3):
		var slot: Dictionary = _card_nodes[i]
		var holder: Control = slot["holder"] as Control
		if i >= members.size() or not is_instance_valid(members[i]):
			holder.visible = false
			continue

		holder.visible = true
		var m: PlayerController = members[i]
		var ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		var card: PanelContainer = slot["card"] as PanelContainer
		var style: StyleBoxFlat = slot["style"] as StyleBoxFlat
		var name_lbl: Label = slot["name_lbl"] as Label
		var role_lbl: Label = slot["role_lbl"] as Label
		var hp_bar: ProgressBar = slot["hp_bar"] as ProgressBar
		var contam_bar: ProgressBar = slot["contam_bar"] as ProgressBar
		var hp_num_lbl: Label = slot["hp_num_lbl"] as Label
		var status_lbl: Label = slot["status_lbl"] as Label
		var portrait: ColorRect = slot["portrait"] as ColorRect

		var char_name: String = "Управдом" if i == 0 else "Боец %d" % (i + 1)
		if m.resident_data != null and not m.resident_data.resident_name.is_empty():
			char_name = m.resident_data.resident_name
		name_lbl.text = char_name

		var max_hp: int = m.weapon_config.max_hp if m.weapon_config != null else 100
		hp_bar.max_value = float(max_hp)
		hp_bar.value = float(m.current_hp)
		contam_bar.value = float(m.contamination)
		hp_num_lbl.text = "%d HP" % m.current_hp

		var is_downed: bool = (ai != null and ai.is_downed)
		var is_leader: bool = (i == mgr.leader_index)

		# Приподнимаем активную карточку Лидера вверх, как в Disco Elysium
		card.position.y = 0.0 if is_leader else 8.0

		if is_downed:
			var pulse: float = 0.65 + 0.35 * sin(_blink_t)
			style.border_color = Color(1.0, 0.22, 0.22, pulse)
			style.bg_color = Color(0.24, 0.07, 0.07, 0.94)
			portrait.color = Color(0.35, 0.10, 0.10, 1.0)
			role_lbl.text = "DOWNED"
			role_lbl.modulate = Color(1.0, 0.35, 0.35)
			var stab_tag: String = " +" if ai.is_stabilized else ""
			status_lbl.text = "ГИБЕЛЬ: %d с%s" % [ceili(ai.downed_timer), stab_tag]
			status_lbl.modulate = Color(1.0, 0.42, 0.42)
		elif is_leader:
			style.border_color = Color(0.92, 0.74, 0.28, 1.0)
			style.bg_color = Color(0.15, 0.15, 0.11, 0.95)
			portrait.color = Color(0.24, 0.26, 0.20, 1.0)
			role_lbl.text = "ЛИДЕР"
			role_lbl.modulate = Color(0.96, 0.84, 0.38)
			status_lbl.text = "НЕСЁТ ГРУЗ" if m.is_carrying_heavy else "УПРАВЛЕНИЕ"
			status_lbl.modulate = Color(0.92, 0.88, 0.68)
		else:
			style.border_color = Color(0.36, 0.35, 0.30, 1.0)
			style.bg_color = Color(0.09, 0.09, 0.08, 0.90)
			portrait.color = Color(0.17, 0.20, 0.18, 1.0)
			role_lbl.text = "ОТРЯД"
			role_lbl.modulate = Color(0.68, 0.74, 0.68)
			status_lbl.text = _format_command(ai)
			status_lbl.modulate = Color(0.76, 0.80, 0.72)

func _format_command(ai: SquadMateAI) -> String:
	if ai == null:
		return "В СТРОЮ"
	if ai.carrying_target != null:
		return "НЕСЁТ РАНЕНОГО"
	match ai.current_command:
		SquadMateAI.Command.FOLLOW:
			return "[Z] ЗА МНОЙ"
		SquadMateAI.Command.HOLD:
			return "[X] ДЕРЖИТ"
		SquadMateAI.Command.INTERACT:
			return "[C] ЗАДАЧА"
		SquadMateAI.Command.RETREAT:
			return "[V] В ЛИФТ!"
	return "В СТРОЮ"
