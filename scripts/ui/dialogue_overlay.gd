class_name DialogueOverlay
extends CanvasLayer

@onready var panel: PanelContainer = $Root/CardPanel
@onready var speaker_lbl: Label = $Root/CardPanel/Margin/VBox/SpeakerLabel
@onready var status_lbl: Label = $Root/CardPanel/Margin/VBox/StatusLabel
@onready var text_lbl: Label = $Root/CardPanel/Margin/VBox/BodyText
@onready var choices_box: VBoxContainer = $Root/CardPanel/Margin/VBox/ChoicesBox

func _ready() -> void:
	panel.visible = false
	DialogueManager.dialogue_opened.connect(_on_dialogue_opened)
	DialogueManager.dialogue_closed.connect(_on_dialogue_closed)

func _on_dialogue_opened(card: Dictionary, resident: ResidentController) -> void:
	panel.visible = true
	speaker_lbl.text = str(card.get("speaker", "Жилец"))
	text_lbl.text = str(card.get("text", ""))

	if is_instance_valid(resident):
		status_lbl.text = "Сытость: %d%%   |   Рассудок: %d%%   |   Заражение: %d%%" % [
			resident.hunger, resident.sanity, resident.contamination
		]
	else:
		status_lbl.text = ""

	for ch: Node in choices_box.get_children():
		ch.queue_free()

	var choices: Array = card.get("choices", [])
	for item: Variant in choices:
		if not (item is Dictionary):
			continue
		var choice: Dictionary = item as Dictionary
		var cost: Dictionary = choice.get("cost", {})
		var can_afford: bool = cost.is_empty() or EconomyManager.has_resources(cost)
		var available: bool = DialogueManager.is_choice_available(choice)

		var btn := Button.new()
		var suffix: String = " [%s]" % EconomyManager.format_bundle(cost) if not cost.is_empty() else ""
		var req_sanity: int = int(choice.get("require_sanity_min", -1))
		if req_sanity >= 0:
			suffix += " (Рассудок ≥ %d)" % req_sanity
		var req_flag: String = str(choice.get("require_flag", ""))
		if not req_flag.is_empty() and not GameManager.has_flag(req_flag):
			suffix += " (закрыто)"
		btn.text = str(choice.get("label", "...")) + suffix
		btn.disabled = not can_afford or not available
		btn.custom_minimum_size.y = 42
		btn.pressed.connect(func() -> void:
			DialogueManager.select_choice(choice)
		)
		choices_box.add_child(btn)

func _on_dialogue_closed() -> void:
	panel.visible = false
