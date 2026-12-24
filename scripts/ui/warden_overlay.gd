class_name WardenOverlay
extends CanvasLayer

@onready var panel: PanelContainer = $Root/CardPanel
@onready var floor_lbl: Label = $Root/CardPanel/Margin/VBox/Header/FloorLabel
@onready var day_lbl: Label = $Root/CardPanel/Margin/VBox/Header/DayLabel
@onready var quota_lbl: Label = $Root/CardPanel/Margin/VBox/Header/QuotaLabel
@onready var residents_box: VBoxContainer = $Root/CardPanel/Margin/VBox/Columns/Left/ResidentList
@onready var details_lbl: Label = $Root/CardPanel/Margin/VBox/Columns/Center/DetailsLabel
@onready var squad_box: VBoxContainer = $Root/CardPanel/Margin/VBox/Columns/Right/SquadList
@onready var close_btn: Button = $Root/CardPanel/Margin/VBox/CloseButton
@onready var cover_btn: Button = $Root/CardPanel/Margin/VBox/Columns/Left/CoverButton
@onready var launch_btn: Button = $Root/CardPanel/Margin/VBox/Columns/Right/LaunchButton
@onready var warden_check: CheckBox = $Root/CardPanel/Margin/VBox/Columns/Right/WardenCheck
@onready var details_box: VBoxContainer = $Root/CardPanel/Margin/VBox/Columns/Center

var selected_resident: ResidentController = null
var squad_roster: Array[ResidentData] = []
var squad_checks: Dictionary = {}

func _ready() -> void:
	add_to_group("warden_overlay")
	panel.visible = false
	close_btn.pressed.connect(close)
	cover_btn.pressed.connect(_close_illicit_still)
	launch_btn.pressed.connect(_launch_squad)
	warden_check.button_pressed = true
	if not warden_check.toggled.is_connected(_on_warden_toggled):
		warden_check.toggled.connect(_on_warden_toggled)

func open() -> void:
	_refresh()
	panel.visible = true

func close() -> void:
	panel.visible = false

func _refresh() -> void:
	floor_lbl.text = "ДОСКА НАРЯДОВ ЭТАЖА " + GameManager.current_floor_id
	day_lbl.text = "ДЕНЬ: %d  [ФАЗА: %s]" % [GameManager.current_day, GameManager.get_phase_name()]
	quota_lbl.text = "КВОТА ПАРТИИ: %d / %d ОЧКОВ" % [EconomyManager.quota_progress, EconomyManager.quota_target]

	for child: Node in residents_box.get_children():
		child.queue_free()
	var residents: Array[Node] = get_tree().get_nodes_in_group("residents")
	for node: Node in residents:
		var resident: ResidentController = node as ResidentController
		if resident == null or resident.data == null:
			continue
		var btn := Button.new()
		var work: String = str(resident.data.work_specialty)
		btn.text = "%s  [%s]" % [resident.data.resident_name, work]
		btn.pressed.connect(func() -> void:
			selected_resident = resident
			_show_details(resident)
		)
		residents_box.add_child(btn)

	cover_btn.visible = GameManager.has_flag("moonshine_active")
	_refresh_squad_list()
	_show_details(selected_resident)

func _show_details(resident: ResidentController) -> void:
	if resident == null or resident.data == null:
		details_lbl.text = "Выберите жильца из картотеки."
		return
	details_lbl.text = "ИМЯ: %s\nЧЕРТА: %s\nСытость: %d%%\nРассудок: %d%%\nФон: %d%%\nСМЕНА: %s" % [
		resident.data.resident_name,
		resident.data.role_title,
		resident.hunger,
		resident.sanity,
		resident.contamination,
		resident.data.work_specialty,
	]
	for child: Node in details_box.get_children():
		if child is OptionButton:
			child.queue_free()
	var work_types: Array[String] = ["farm", "workshop", "medbay", "guard", "accounting", "hall", "none"]
	var names: Dictionary = {
		"farm": "Грибная ферма",
		"workshop": "Мастерская",
		"medbay": "Медпункт",
		"guard": "Пост у гермодверей",
		"accounting": "Учёт в каморке",
		"hall": "Отдых / Холл",
		"none": "Отдых / Холл",
	}
	var option := OptionButton.new()
	for work: String in work_types:
		option.add_item(str(names[work]), work_types.find(work))
	option.selected = work_types.find(resident.data.work_specialty)
	if option.selected < 0:
		option.selected = work_types.size() - 1
	option.item_selected.connect(func(index: int) -> void:
		if index >= 0 and index < work_types.size():
			resident.data.work_specialty = work_types[index]
			_show_details(resident)
	)
	details_box.add_child(option)

func _refresh_squad_list() -> void:
	for child: Node in squad_box.get_children():
		child.queue_free()
	squad_checks.clear()
	var resident_nodes: Array[Node] = get_tree().get_nodes_in_group("residents")
	for node: Node in resident_nodes:
		var resident: ResidentController = node as ResidentController
		if resident == null or resident.data == null:
			continue
		if resident.data.roster_category != "base":
			continue
		var check := CheckBox.new()
		check.text = resident.data.resident_name
		check.set_pressed_no_signal(squad_roster.has(resident.data))
		check.toggled.connect(func(on: bool) -> void:
			_set_squad_member(resident.data, on, check)
		)
		squad_checks[resident.data] = check
		squad_box.add_child(check)

func _set_squad_member(data: ResidentData, on: bool, check: CheckBox) -> void:
	if on:
		if not squad_roster.has(data) and squad_roster.size() < (2 if warden_check.button_pressed else 3):
			squad_roster.append(data)
		else:
			check.set_pressed_no_signal(false)
	elif squad_roster.has(data):
		squad_roster.erase(data)

func _on_warden_toggled(on: bool) -> void:
	var max_members: int = 2 if on else 3
	while squad_roster.size() > max_members:
		squad_roster.pop_back()
	_refresh_squad_list()

func _close_illicit_still() -> void:
	GameManager.flags.erase("moonshine_active")
	cover_btn.visible = false
	EconomyManager.status_message.emit("Подпольная бражка прикрыта.")

func _launch_squad() -> void:
	var total: int = squad_roster.size() + (1 if warden_check.button_pressed else 0)
	if total < 1 or total > 3:
		EconomyManager.status_message.emit("Состав отряда должен содержать от 1 до 3 человек.")
		return
	close()
	ExpeditionManager.start_expedition("shallow", "DEFAULT", squad_roster.duplicate(), warden_check.button_pressed)
