extends CanvasLayer

var root: Control
var summary: Label
var event_list: VBoxContainer
var policy: OptionButton
var back: Callable

func _ready() -> void:
	layer = 15
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.63)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(850, 600)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	margin.add_child(box)
	var title := Label.new()
	title.text = "ДЕЛА ЖИЛОГО БЛОКА"
	title.add_theme_font_size_override("font_size", 23)
	box.add_child(title)
	summary = Label.new()
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(summary)
	var policy_row := HBoxContainer.new()
	box.add_child(policy_row)
	var label := Label.new()
	label.text = "При дефиците пайков:"
	policy_row.add_child(label)
	policy = OptionButton.new()
	for id: String in BaseEventManager.RATION_POLICIES:
		policy.add_item(BaseEventManager.RATION_POLICIES[id])
		policy.set_item_metadata(policy.item_count - 1, id)
	policy.item_selected.connect(func(index: int) -> void:
		BaseEventManager.set_ration_policy(str(policy.get_item_metadata(index))))
	policy_row.add_child(policy)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	event_list = VBoxContainer.new()
	event_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	event_list.add_theme_constant_override("separation", 10)
	scroll.add_child(event_list)
	var close := Button.new()
	close.text = "Вернуться к Доске нарядов"
	close.pressed.connect(_close)
	box.add_child(close)
	root.hide()
	BaseEventManager.changed.connect(_refresh)

func open(on_close: Callable) -> void:
	back = on_close
	root.show()
	_refresh()

func _close() -> void:
	root.hide()
	if back.is_valid():
		back.call()

func _refresh() -> void:
	if not is_instance_valid(root) or not root.visible:
		return
	summary.text = "Партия: %d/100  |  Жильцы: %d/100  |  Соседи: %d/100\nОсобые находки: %s\n%s" % [BaseEventManager.party_trust, BaseEventManager.resident_trust, BaseEventManager.neighbor_trust, BaseEventManager.stock_text(), BaseEventManager.return_report if not BaseEventManager.return_report.is_empty() else "Возвращений ещё не было."]
	for i in range(policy.item_count):
		if policy.get_item_metadata(i) == BaseEventManager.ration_policy:
			policy.select(i)
	for child: Node in event_list.get_children():
		event_list.remove_child(child)
		child.queue_free()
	if BaseEventManager.active_events.is_empty():
		_label(event_list, "Нет открытых дел.")
	for event: Dictionary in BaseEventManager.active_events:
		var spec: Dictionary = BaseEventManager.CATALOG.EVENTS[event.kind]
		var card := VBoxContainer.new()
		event_list.add_child(card)
		_label(card, "%s • %s  |  осталось циклов: %d" % [spec.category, spec.title, event.remaining], true)
		_label(card, "%s\nСообщил: %s" % [spec.description, event.actor_name])
		if event.has("target_floor") and not str(event.target_floor).is_empty():
			_label(card, "Подсказка о находке: этаж " + str(event.target_floor))
		var count: int = int(spec.get("clues", 0))
		if count > 0:
			_label(card, "Улики %d/%d. Места: %s" % [event.clues.size(), count, ", ".join(event.get("clue_locations", []))])
			for clue: int in event.clues:
				_label(card, "• " + BaseEventManager.clue_text(event, clue))
		for choice: Dictionary in spec.get("choices", []):
			var button := Button.new()
			button.text = str(choice.label)
			var reward: Dictionary = BaseEventManager.preview_reward(event, choice)
			if not reward.is_empty():
				button.text += " → " + EconomyManager.format_bundle(reward)
			button.disabled = not BaseEventManager.can_resolve(int(event.id), choice)
			button.pressed.connect(_choose.bind(int(event.id), str(choice.id)))
			card.add_child(button)
		event_list.add_child(HSeparator.new())
	_label(event_list, "Последние события", true)
	for entry: String in BaseEventManager.history.slice(0, 8):
		_label(event_list, entry)

func _label(parent: Container, value: String, heading: bool = false) -> void:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if heading:
		label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.44))
		label.add_theme_font_size_override("font_size", 18)
	parent.add_child(label)

func _choose(id: int, choice: String) -> void:
	BaseEventManager.resolve_event(id, choice)
	_refresh()