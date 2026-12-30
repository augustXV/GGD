class_name ExpeditionOverlay
extends CanvasLayer

@onready var panel: PanelContainer = $Root/CardPanel
@onready var title_lbl: Label = $Root/CardPanel/Margin/VBox/TitleLabel
@onready var hint_lbl: Label = $Root/CardPanel/Margin/VBox/HintLabel
@onready var profiles_box: VBoxContainer = $Root/CardPanel/Margin/VBox/FloorScroll/ProfilesBox
@onready var close_btn: Button = $Root/CardPanel/Margin/VBox/CloseButton

var _roster: Array[ResidentData] = []
var initial_leader := 0
var _include_warden: bool = true
var _auto_fill_roster: bool = true

func _ready() -> void:
	add_to_group("expedition_overlay")
	panel.visible = false
	close_btn.pressed.connect(close)

func open_elevator(squad_roster: Array[ResidentData] = [], include_warden: bool = true, auto_fill_roster: bool = true) -> void:
	initial_leader = 0
	_roster = squad_roster.duplicate()
	_include_warden = include_warden
	_auto_fill_roster = auto_fill_roster
	hint_lbl.text = "Выбери номер этажа. Пометки — сведения о необычных сигналах. Груз доставляется при эвакуации."
	_fill(ExpeditionManager.get_floor_destinations(), "Панель лифта — доступные этажи")

func open_secret() -> void:
	initial_leader = 0
	_roster.clear()
	_include_warden = true
	_auto_fill_roster = true
	var profiles: Array[Dictionary] = [ExpeditionManager.get_secret_profile()]
	hint_lbl.text = "Тайный проход. Топливо не требуется. Груз доставляется при возвращении."
	_fill(profiles, "Сервисный лаз")

func close() -> void:
	panel.visible = false

func _fill(destinations: Array[Dictionary], title: String) -> void:
	title_lbl.text = title
	for child: Node in profiles_box.get_children():
		profiles_box.remove_child(child)
		child.queue_free()
	var first_available: Button = null
	for destination: Dictionary in destinations:
		var cost: Dictionary = destination.get("cost", {})
		var btn := Button.new()
		var cost_str: String = EconomyManager.format_bundle(cost)
		var request_mark: String = ""
		for event: Dictionary in BaseEventManager.active_events:
			if not str(event.get("target_floor", "")).is_empty() and str(event.target_floor) == str(destination.id):
				request_mark = " • запрос блока"
				break
		if GameManager.liquidator and destination.id==GameManager.service_post.target:
			request_mark+=" [НАРЯД]"
		btn.text = str(destination.title) + request_mark + ("  [%s]" % cost_str if not cost.is_empty() else "")
		if destination.get("biome_id","")=="BETONVOROT_BIOME":
			btn.text = "Марочные · "+btn.text
			btn.add_theme_color_override("font_color",Color("ffd470"))
		btn.disabled = (not cost.is_empty() and not EconomyManager.has_resources(cost)) or ExpeditionManager.is_expedition_active or GameManager.current_phase != GameManager.Phase.DAY
		btn.custom_minimum_size.y = 56
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var destination_id: String = str(destination.id)
		btn.pressed.connect(_launch.bind(destination_id))
		profiles_box.add_child(btn)
		if first_available == null and not btn.disabled:
			first_available = btn
	panel.visible = true
	if first_available != null:
		first_available.grab_focus()
	else:
		close_btn.grab_focus()

func _launch(destination_id: String) -> void:
	var started: bool = false
	if destination_id == "secret":
		started = ExpeditionManager.start_expedition("secret")
	else:
		started = ExpeditionManager.start_destination(destination_id, _roster, _include_warden, _auto_fill_roster)
	if started:
		ExpeditionManager.squad_manager.select_leader(initial_leader)
		close()