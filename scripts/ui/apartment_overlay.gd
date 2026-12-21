class_name ApartmentOverlay
extends CanvasLayer

const TYPE_ORDER: Array[String] = ["housing", "farm", "workshop", "medbay", "storage"]

@onready var panel: PanelContainer = $Root/CardPanel
@onready var title_lbl: Label = $Root/CardPanel/Margin/VBox/TitleLabel
@onready var profiles_box: VBoxContainer = $Root/CardPanel/Margin/VBox/ProfilesBox
@onready var close_btn: Button = $Root/CardPanel/Margin/VBox/CloseButton

var _slot: ApartmentSlot = null

func _ready() -> void:
	add_to_group("apartment_overlay")
	panel.visible = false
	close_btn.pressed.connect(close)

func open_for(slot: ApartmentSlot) -> void:
	_slot = slot
	title_lbl.text = "Назначение квартиры — %s" % slot.display_name
	for child: Node in profiles_box.get_children():
		child.queue_free()
	for type_name: String in TYPE_ORDER:
		var cost: Dictionary = slot.config.build_costs.get(type_name, {})
		var can_afford: bool = cost.is_empty() or EconomyManager.has_resources(cost)
		var btn := Button.new()
		var cost_str: String = ""
		if not cost.is_empty():
			cost_str = "  [%s]" % EconomyManager.format_bundle(cost)
		btn.text = str(slot.config.type_names.get(type_name, type_name)) + cost_str
		btn.disabled = not can_afford
		btn.custom_minimum_size.y = 44
		var captured_type: String = type_name
		btn.pressed.connect(func() -> void:
			close()
			if _slot != null:
				_slot.build(captured_type)
		)
		profiles_box.add_child(btn)
	panel.visible = true

func close() -> void:
	panel.visible = false
