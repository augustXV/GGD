class_name ApartmentOverlay
extends CanvasLayer

const TYPE_ORDER: Array[String] = ["housing", "farm", "workshop", "medbay", "storage"]

@onready var panel: PanelContainer = $Root/CardPanel
@onready var title_lbl: Label = $Root/CardPanel/Margin/VBox/TitleLabel
@onready var profiles_box: VBoxContainer = $Root/CardPanel/Margin/VBox/RoomScroll/ProfilesBox
@onready var close_btn: Button = $Root/CardPanel/Margin/VBox/CloseButton

var _slot: ApartmentSlot = null

func _ready() -> void:
	add_to_group("apartment_overlay")
	panel.visible = false
	close_btn.pressed.connect(close)

func open_for(slot: ApartmentSlot) -> void:
	_slot = slot
	title_lbl.text = "%s" % slot.display_name
	for child: Node in profiles_box.get_children():
		child.queue_free()
	if not slot.room_can_build():
		var upgrade_btn := Button.new()
		var module_id: String = slot.upgrade_module_id()
		upgrade_btn.text = "Улучшить   ·   %s + %s" % [EconomyManager.format_bundle(slot.upgrade_cost()), EconomyManager.MODULE_LABELS.get(module_id, module_id)]
		upgrade_btn.disabled = not slot.can_upgrade() or not EconomyManager.has_resources(slot.upgrade_cost()) or not EconomyManager.has_module(module_id)
		upgrade_btn.custom_minimum_size.y = 44
		upgrade_btn.theme_type_variation="PrimaryAction"
		upgrade_btn.pressed.connect(_request_upgrade)
		profiles_box.add_child(upgrade_btn)
		var info := Label.new()
		info.text = "На складе: " + EconomyManager.module_summary()
		info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		profiles_box.add_child(info)
		panel.visible = true
		return
	for type_name: String in slot.type_choices():
		var cost: Dictionary = slot.build_cost(type_name)
		var can_afford: bool = cost.is_empty() or EconomyManager.has_resources(cost)
		var btn := Button.new()
		var cost_str: String = ""
		if not cost.is_empty():
			cost_str = "  [%s]" % EconomyManager.format_bundle(cost)
		btn.text = slot.type_title(type_name) + cost_str
		btn.disabled = not can_afford or (type_name=="armory" and Armory.station()!=null)
		btn.custom_minimum_size.y = 44
		var captured_type: String = type_name
		btn.pressed.connect(func() -> void:
			close()
			if _slot != null:
				_slot.build(captured_type)
		)
		profiles_box.add_child(btn)
	panel.visible = true

func _request_upgrade() -> void:
	if is_instance_valid(_slot) and _slot.request_upgrade():
		close()

func close() -> void:
	panel.visible = false
