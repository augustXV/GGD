class_name DialogueOverlay
extends CanvasLayer

const PORTRAIT := preload("res://scripts/ui/hud_portrait.gd")

@onready var root: Control = $Root
@onready var panel: PanelContainer = $Root/CardPanel
@onready var speaker_lbl: Label = $Root/CardPanel/Margin/VBox/Header/Identity/SpeakerLabel
@onready var status_lbl: Label = $Root/CardPanel/Margin/VBox/Header/Identity/StatusLabel
@onready var portrait: TextureRect = $Root/CardPanel/Margin/VBox/Header/Portrait
@onready var scroll: ScrollContainer = $Root/CardPanel/Margin/VBox/Scroll
@onready var quest_lbl: Label = $Root/CardPanel/Margin/VBox/Scroll/Content/QuestLabel
@onready var text_lbl: Label = $Root/CardPanel/Margin/VBox/Scroll/Content/BodyText
@onready var choices_title: Label = $Root/CardPanel/Margin/VBox/Scroll/Content/ChoicesTitle
@onready var choices_box: VBoxContainer = $Root/CardPanel/Margin/VBox/Scroll/Content/ChoicesBox
@onready var close_btn: Button = $Root/CardPanel/Margin/VBox/CloseButton

var _preview: SubViewport
var _speaker_id: int = 0

func _ready() -> void:
	root.hide()
	panel.hide()
	root.resized.connect(_reflow)
	choices_box.resized.connect(_resize_choices)
	close_btn.pressed.connect(DialogueManager.close_dialogue)
	DialogueManager.dialogue_opened.connect(_on_dialogue_opened)
	DialogueManager.dialogue_closed.connect(_on_dialogue_closed)
	EconomyManager.resources_changed.connect(_on_resources_changed)
	_reflow()

func _input(event: InputEvent) -> void:
	if root.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		DialogueManager.close_dialogue()

func _reflow() -> void:
	var half_width := minf(380.0, (root.size.x - 32.0) * 0.5)
	var half_height := minf(310.0, (root.size.y - 48.0) * 0.5)
	panel.offset_left = -half_width
	panel.offset_right = half_width
	panel.offset_top = -half_height
	panel.offset_bottom = half_height
	_resize_choices.call_deferred()

func _resize_choices() -> void:
	for btn: Button in choices_box.get_children():
		var font := btn.get_theme_font("font")
		var font_size := btn.get_theme_font_size("font_size")
		var available_width := maxf(60.0, choices_box.size.x - 32.0)
		var bounds := font.get_multiline_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, available_width, font_size)
		btn.custom_minimum_size.y = maxf(44.0, ceilf(bounds.y) + 20.0)

func _on_dialogue_opened(card: Dictionary, resident: ResidentController) -> void:
	root.show()
	panel.show()
	speaker_lbl.text = str(card.get("speaker", "Жилец"))
	text_lbl.text = str(card.get("text", ""))
	status_lbl.visible = is_instance_valid(resident)
	status_lbl.text = "Сытость: %d%%    Рассудок: %d%%    Фон: %d%%" % [resident.hunger, resident.sanity, resident.contamination] if is_instance_valid(resident) else ""
	var topics := DialogueManager.quest_topics(resident)
	quest_lbl.text = "!  " + "  /  ".join(topics)
	quest_lbl.visible = not topics.is_empty()
	_set_portrait(resident)
	for ch: Node in choices_box.get_children():
		choices_box.remove_child(ch)
		ch.queue_free()

	var choices: Array = card.get("choices", [])
	for item: Variant in choices:
		if not item is Dictionary:
			continue
		var choice: Dictionary = item
		var cost: Dictionary = choice.get("cost", {})
		var detail: PackedStringArray = []
		if not cost.is_empty():
			detail.append("Затраты: " + EconomyManager.format_bundle(cost))
		var req_sanity: int = int(choice.get("require_sanity_min", -1))
		if req_sanity >= 0:
			detail.append("Рассудок ≥ %d%%" % req_sanity)
		var req_flag := str(choice.get("require_flag", ""))
		if not req_flag.is_empty() and not GameManager.has_flag(req_flag):
			detail.append("Условие ещё не выполнено")
		var btn := Button.new()
		btn.text = str(choice.get("label", "...")) + ("\n" + "   ·   ".join(detail) if not detail.is_empty() else "")
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.clip_text = true
		btn.custom_minimum_size.y = 44
		btn.set_meta("choice", choice)
		_refresh_choice(btn)
		btn.pressed.connect(DialogueManager.select_choice.bind(choice))
		choices_box.add_child(btn)
	choices_title.visible = choices_box.get_child_count() > 0
	_reflow()
	scroll.set_deferred("scroll_vertical", 0)
	# The initial focus is on the safe exit, not a potentially costly choice.
	close_btn.grab_focus()

func _refresh_choice(btn: Button) -> void:
	var choice: Dictionary = btn.get_meta("choice")
	var cost: Dictionary = choice.get("cost", {})
	var can_afford := cost.is_empty() or EconomyManager.has_resources(cost)
	var available := DialogueManager.is_choice_available(choice)
	btn.disabled = not can_afford or not available
	btn.tooltip_text = "Недостаточно ресурсов" if not can_afford else ("Условия не выполнены" if not available else "")

func _on_resources_changed(_resources: Dictionary) -> void:
	if root.visible:
		for btn: Button in choices_box.get_children():
			_refresh_choice(btn)

func _set_portrait(resident: ResidentController) -> void:
	var next_id := resident.get_instance_id() if is_instance_valid(resident) else 0
	if next_id == _speaker_id and is_instance_valid(_preview):
		return
	if is_instance_valid(_preview):
		_preview.queue_free()
		_preview = null
	portrait.texture = null
	portrait.visible = next_id != 0
	_speaker_id = next_id
	if not portrait.visible:
		return
	_preview = PORTRAIT.create()
	root.add_child(_preview)
	PORTRAIT.populate(_preview, resident.data)
	portrait.texture = _preview.get_texture()

func _on_dialogue_closed() -> void:
	_set_portrait(null)
	panel.hide()
	root.hide()
