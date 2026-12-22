class_name ExpeditionOverlay
extends CanvasLayer

@onready var panel: PanelContainer = $Root/CardPanel
@onready var title_lbl: Label = $Root/CardPanel/Margin/VBox/TitleLabel
@onready var profiles_box: VBoxContainer = $Root/CardPanel/Margin/VBox/ProfilesBox
@onready var close_btn: Button = $Root/CardPanel/Margin/VBox/CloseButton

func _ready() -> void:
	add_to_group("expedition_overlay")
	panel.visible = false
	close_btn.pressed.connect(close)

func open_elevator() -> void:
	_fill(ExpeditionManager.get_elevator_profiles(), "Шахта лифта — выбор глубины вылазки")

func open_secret() -> void:
	var profiles: Array[Dictionary] = [ExpeditionManager.get_secret_profile()]
	_fill(profiles, "Секретный вентиляционный лаз")

func close() -> void:
	panel.visible = false

func _fill(profiles: Array[Dictionary], title: String) -> void:
	title_lbl.text = title
	for child: Node in profiles_box.get_children():
		child.queue_free()
	for profile: Dictionary in profiles:
		var cost: Dictionary = profile.get("cost", {})
		var can_afford: bool = cost.is_empty() or EconomyManager.has_resources(cost)
		var btn := Button.new()
		var cost_str: String = ""
		if not cost.is_empty():
			cost_str = "  [%s" % EconomyManager.format_bundle(cost) + "]"
		btn.text = "%s%s\nОпасность: %d/3   Фон: %d%%   Комнат: %d–%d\n%s" % [
			str(profile.get("title", "Сектор")),
			cost_str,
			int(profile.get("danger", 1)),
			int(profile.get("background", 0)),
			int(profile.get("rooms_min", 0)),
			int(profile.get("rooms_max", 0)),
			str(profile.get("subtitle", "")),
		]
		btn.disabled = not can_afford or ExpeditionManager.is_expedition_active
		btn.custom_minimum_size.y = 72
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var profile_id: String = str(profile.get("id", ""))
		btn.pressed.connect(func() -> void:
			close()
			ExpeditionManager.start_expedition(profile_id)
		)
		profiles_box.add_child(btn)
	panel.visible = true
