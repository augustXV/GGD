class_name SquadHudWidget
extends HBoxContainer

const PORTRAIT_SIZE := Vector2(66, 78)
const PORTRAIT := preload("res://scripts/ui/hud_portrait.gd")
const GOLD := Color("#c4ad80")
const MUTED := Color("#625c50")
const DANGER := Color("#b05242")

var base_player: PlayerController
var _card_nodes: Array[Dictionary] = []

func _ready() -> void:
	name = "SquadHudWidget"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = 16
	offset_top = -108
	offset_right = 16
	offset_bottom = -16
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_theme_constant_override("separation", 8)
	for i in range(3):
		_card_nodes.append(_create_card(i))

func _create_card(index: int) -> Dictionary:
	var card := PanelContainer.new()
	card.name = "Portrait%d" % (index + 1)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.focus_mode = Control.FOCUS_NONE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#191816")
	style.border_color = MUTED
	style.set_border_width_all(1)
	style.set_content_margin_all(3)
	card.add_theme_stylebox_override("panel", style)
	add_child(card)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 3)
	card.add_child(column)

	var portrait := TextureRect.new()
	portrait.custom_minimum_size = PORTRAIT_SIZE
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(portrait)

	var hp := ProgressBar.new()
	hp.custom_minimum_size = Vector2(0, 4)
	hp.show_percentage = false
	hp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = DANGER
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#3a3430")
	hp.add_theme_stylebox_override("fill", fill)
	hp.add_theme_stylebox_override("background", bg)
	column.add_child(hp)
	var status := Label.new()
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size", 12)
	status.add_theme_color_override("font_color", Color("#efb49c"))
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.hide()
	column.add_child(status)
	card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			if ExpeditionManager.is_expedition_active and is_instance_valid(ExpeditionManager.squad_manager):
				ExpeditionManager.squad_manager.select_leader(index)
			card.accept_event()
	)
	return {"card": card, "style": style, "portrait": portrait, "hp": hp, "status": status, "actor": null, "preview": null}

func _process(_delta: float) -> void:
	var mgr: SquadManager = ExpeditionManager.squad_manager
	var raid := ExpeditionManager.is_expedition_active and is_instance_valid(mgr) and not mgr.members.is_empty()
	var members: Array[PlayerController] = []
	if raid:
		members = mgr.members
	elif is_instance_valid(base_player):
		members.append(base_player)
	for i in range(_card_nodes.size()):
		var slot := _card_nodes[i]
		var card: PanelContainer = slot.card
		card.visible = i < members.size() and is_instance_valid(members[i])
		if not card.visible:
			if is_instance_valid(slot.preview):
				slot.preview.queue_free()
				slot.preview = null
				slot.actor = null
				slot.portrait.texture = null
			continue
		var member := members[i]
		if not is_instance_valid(slot.actor) or slot.actor != member:
			_bind_portrait(slot, member)
		var ai := member.get_node_or_null("SquadMateAI") as SquadMateAI
		var life := member.get_life_state()
		var downed := life == PlayerController.LifeState.DOWNED
		var status: Label = slot.status
		status.visible = life != PlayerController.LifeState.ACTIVE
		if downed:
			var caption := "РАНЕН" if not ai.is_stabilized else "СТАБ."
			if is_instance_valid(ai.being_carried_by): caption = "НЕСУТ"
			status.text = "%s\n%d с" % [caption, ceili(ai.downed_timer)]
		elif life == PlayerController.LifeState.DEAD: status.text = "ПОГИБ"
		elif life == PlayerController.LifeState.RESCUED: status.text = "СПАСЁН"
		var active := not raid or mgr.leader_index == i
		var selected := raid and mgr.selected_mate == member
		var hp: ProgressBar = slot.hp
		hp.max_value = member.weapon_config.max_hp if member.weapon_config != null else 100
		hp.value = member.current_hp
		var style: StyleBoxFlat = slot.style
		style.border_color = DANGER if downed else (GOLD if active or selected else MUTED)
		slot.portrait.modulate = Color(0.64, 0.48, 0.43) if downed else Color.WHITE
		var person_name := "Управляющий"
		if member.resident_data != null and not member.resident_data.resident_name.is_empty():
			person_name = member.resident_data.resident_name
		var detail := "%s\nЗдоровье: %d/%d · Фон: %d%%" % [person_name, member.current_hp, int(hp.max_value), member.contamination]
		if raid:
			detail += "\n" + ("Ранен" if downed else ("Управление" if active else _format_command(ai)))
			detail += "\n1–3 — смена героя · Shift+1–3 — выбор бойца"
		if downed:
			detail += "\nДо гибели: %d с" % ceili(ai.downed_timer)
		if card.tooltip_text != detail:
			card.tooltip_text = detail

func _bind_portrait(slot: Dictionary, member: PlayerController) -> void:
	slot.actor = member
	if is_instance_valid(slot.preview):
		slot.preview.queue_free()
	var preview: SubViewport = PORTRAIT.create()
	add_child(preview)
	PORTRAIT.populate(preview, member.resident_data)
	slot.preview = preview
	slot.portrait.texture = preview.get_texture()

func _format_command(ai: SquadMateAI) -> String:
	if ai == null:
		return "В строю"
	if ai.carrying_target != null:
		return "Несёт раненого"
	match ai.current_command:
		SquadMateAI.Command.FOLLOW:
			return "Следует [Z]"
		SquadMateAI.Command.DRIVE:
			return "Держит привод"
		SquadMateAI.Command.GUARD:
			return "Охраняет [H]"
		SquadMateAI.Command.HOLD:
			return "На месте [X]"
		SquadMateAI.Command.INTERACT:
			return "Ищет [G]" if ai.search_origin.is_finite() else "Работает [C]"
		SquadMateAI.Command.RETREAT:
			return "Отходит [V]"
	return "В строю"
