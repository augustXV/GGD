class_name WardenOverlay
extends CanvasLayer

@onready var panel: PanelContainer = $Root/CardPanel
@onready var floor_lbl: Label = $Root/CardPanel/Margin/VBox/Header/FloorLabel
@onready var day_lbl: Label = $Root/CardPanel/Margin/VBox/Header/DayLabel
@onready var quota_lbl: Label = $Root/CardPanel/Margin/VBox/Header/QuotaLabel
@onready var residents_box: VBoxContainer = $Root/CardPanel/Margin/VBox/Columns/Left/ResidentScroll/ResidentList
@onready var details_lbl: Label = $Root/CardPanel/Margin/VBox/Columns/CenterScroll/Center/DetailsLabel
@onready var squad_box: VBoxContainer = $Root/CardPanel/Margin/VBox/Columns/Right/SquadScroll/SquadList
@onready var close_btn: Button = $Root/CardPanel/Margin/VBox/CloseButton
@onready var finish_day_btn: Button = $Root/CardPanel/Margin/VBox/FinishDayButton
@onready var cover_btn: Button = $Root/CardPanel/Margin/VBox/Columns/Left/CoverButton
@onready var launch_btn: Button = $Root/CardPanel/Margin/VBox/Columns/Right/LaunchButton
@onready var warden_check: CheckBox = $Root/CardPanel/Margin/VBox/Columns/Right/WardenCheck
@onready var details_box: VBoxContainer = $Root/CardPanel/Margin/VBox/Columns/CenterScroll/Center

@onready var incident_box: HBoxContainer = $Root/CardPanel/Margin/VBox/Incident
var selected_resident: ResidentController = null
var events_overlay: CanvasLayer
var district_overlay: CanvasLayer
var events_button: Button
var training_button: Button
var rest_button: Button
var squad_roster: Array[ResidentData] = []
@onready var leader_choice := OptionButton.new()
@onready var briefing := Label.new()
@onready var patrol := Button.new()
var squad_checks: Dictionary = {}

var expanded:=false
var more: Button
var reports: Button

func _ready() -> void:
	more = Button.new()
	reports = Button.new()
	add_to_group("warden_overlay")
	panel.visible = false
	events_overlay = preload("res://scripts/ui/base_event_overlay.gd").new()
	add_child(events_overlay)
	events_button = Button.new()
	events_button.text = "Дела блока"
	var footer := $Root/CardPanel/Margin/VBox
	footer.add_child(events_button)
	footer.move_child(events_button, finish_day_btn.get_index())
	events_button.pressed.connect(_open_events)
	district_overlay = preload("res://scripts/ui/district_overlay.gd").new()
	add_child(district_overlay)
	var district_button := Button.new()
	district_button.text = "Сети и договоры"
	footer.add_child(district_button)
	footer.move_child(district_button, finish_day_btn.get_index())
	district_button.pressed.connect(func():
		close()
		district_overlay.open(open))
	training_button = Button.new()
	training_button.visible = false
	details_box.add_child(training_button)
	training_button.pressed.connect(_toggle_training)
	rest_button = Button.new()
	rest_button.visible = false
	details_box.add_child(rest_button)
	rest_button.pressed.connect(_toggle_rest)
	incident_box.get_node("Help").pressed.connect(_incident_choice.bind("treat"))
	incident_box.get_node("Isolate").pressed.connect(_incident_choice.bind("isolate"))
	incident_box.get_node("Ignore").pressed.connect(_incident_choice.bind("ignore"))
	close_btn.pressed.connect(close)
	finish_day_btn.pressed.connect(_finish_day)
	cover_btn.pressed.connect(_close_illicit_still)
	reports.text="Сводка"
	reports.toggle_mode=true
	reports.toggled.connect(func(on:bool):
		footer.get_node("Forecast").visible=on
		footer.get_node("DailyReport").visible=on
		reports.theme_type_variation="ActiveChoice" if on else &"")
	footer.get_node("Forecast").hide()
	footer.get_node("DailyReport").hide()
	footer.add_child(reports)
	more.text="Опыт и связи"
	more.toggle_mode=true
	more.toggled.connect(func(on:bool):
		expanded=on
		_show_details(selected_resident))
	details_box.add_child(more)
	var actions:=HFlowContainer.new()
	footer.add_child(actions)
	for b in [events_button,district_button,reports,finish_day_btn,close_btn]:
		b.reparent(actions)
		b.custom_minimum_size.y=38
	launch_btn.text="Выбрать этаж  →"
	launch_btn.theme_type_variation="PrimaryAction"
	for column_name in ["Left","CenterScroll/Center","Right"]:
		var section_label:=Label.new()
		section_label.text={"Left":"ЖИЛЬЦЫ","CenterScroll/Center":"СМЕНА","Right":"ВЫЛАЗКА"}[column_name]
		section_label.modulate=Color("edc081")
		var box:=footer.get_node("Columns/"+column_name)
		box.add_child(section_label)
		box.move_child(section_label,0)
	var column := launch_btn.get_parent()
	leader_choice.fit_to_longest_item = false
	briefing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	briefing.add_theme_font_size_override("font_size", 13)
	patrol.text = "Обход крыла  [B]"
	patrol.pressed.connect(_start_patrol)
	for control in [leader_choice, briefing, patrol]:
		column.add_child(control)
		column.move_child(control, launch_btn.get_index())
	launch_btn.pressed.connect(_launch_squad)
	warden_check.button_pressed = true
	if not warden_check.toggled.is_connected(_on_warden_toggled):
		warden_check.toggled.connect(_on_warden_toggled)

func open() -> void:
	_refresh()
	panel.visible = true

func close() -> void:
	panel.visible = false

func _open_events() -> void:
	close()
	events_overlay.open(open)

func _toggle_training() -> void:
	if not is_instance_valid(selected_resident):
		return
	if BaseEventManager.is_training_busy(selected_resident):
		BaseEventManager.cancel_training(selected_resident)
	else:
		BaseEventManager.start_training(selected_resident)
	_refresh()

func _toggle_rest() -> void:
	if is_instance_valid(selected_resident):
		selected_resident.set_rest_requested(not selected_resident.rest_requested)
		_refresh()

func _refresh() -> void:
	events_button.text = "Дела блока (%d)" % BaseEventManager.active_events.size()
	_refresh_incident()
	$Root/CardPanel/Margin/VBox/Forecast.text = GameManager.base_forecast()
	$Root/CardPanel/Margin/VBox/DailyReport.text = (GameManager.last_day_report + " " + ExpeditionManager.last_raid_report).strip_edges()
	finish_day_btn.disabled = GameManager.current_phase != GameManager.Phase.DAY or ExpeditionManager.is_expedition_active
	floor_lbl.text = "ЭТАЖ " + GameManager.current_floor_id
	day_lbl.text = "День %d   ·   %s" % [GameManager.current_day, GameManager.get_phase_name()]
	quota_lbl.text = "Квота   %d / %d" % [EconomyManager.quota_progress, EconomyManager.quota_target]
	$Root/CardPanel/Margin/VBox/Forecast.text+="\nМодули · "+EconomyManager.module_summary()

	for child: Node in residents_box.get_children():
		residents_box.remove_child(child)
		child.queue_free()
	var residents: Array[Node] = get_tree().get_nodes_in_group("residents")
	for node: Node in residents:
		var resident: ResidentController = node as ResidentController
		if resident == null or resident.data == null:
			continue
		var btn := Button.new()
		var work: String = BaseEventManager.role_name(resident.data.work_specialty)
		btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
		btn.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		btn.set_meta("resident_id",resident.get_instance_id())
		if not is_instance_valid(selected_resident): selected_resident=resident
		btn.text = "%s   ·   %s" % [resident.data.resident_name, work]
		if resident.has_meta("neighbor_contract"):
			btn.text += " · на смене у соседей"
		elif resident.has_meta("guest_worker"):
			btn.text += " · приглашённый работник"
		btn.pressed.connect(_select_resident.bind(resident.get_instance_id()))
		residents_box.add_child(btn)

	cover_btn.visible = GameManager.has_flag("moonshine_active")
	_refresh_squad_list()
	if not is_instance_valid(selected_resident):
		selected_resident = null
	_show_details(selected_resident)

func _refresh_incident() -> void:
	var person := GameManager.incident_resident()
	incident_box.visible = is_instance_valid(person) and GameManager.current_phase == GameManager.Phase.DAY
	if incident_box.visible:
		incident_box.get_node("Description").text = "%s слышит голоса за стеной." % person.data.resident_name
		incident_box.get_node("Help").disabled = not EconomyManager.has_resources({"meds": 1})

func _incident_choice(choice: String) -> void:
	if GameManager.resolve_incident(choice):
		_refresh_incident()
		_show_details(selected_resident)

func _select_resident(resident_id: int) -> void:
	selected_resident = instance_from_id(resident_id) as ResidentController
	_show_details(selected_resident)

func _show_details(resident: ResidentController) -> void:
	for b in residents_box.get_children():
		b.theme_type_variation="ActiveChoice" if is_instance_valid(resident) and b.get_meta("resident_id",0)==resident.get_instance_id() else &""
	for child: Node in details_box.get_children():
		if child is OptionButton:
			details_box.remove_child(child)
			child.queue_free()
	training_button.visible = is_instance_valid(resident) and resident.data != null
	rest_button.visible = training_button.visible
	more.visible=training_button.visible
	if not is_instance_valid(resident) or resident.data == null:
		details_lbl.text = "Выберите жильца из картотеки."
		return
	details_lbl.text = "%s   ·   %s\nСытость: %d%%\nРассудок: %d%%\nФон: %d%%\nСмена: %s" % [
		resident.data.resident_name,
		resident.data.role_title,
		resident.hunger,
		resident.sanity,
		resident.contamination,
		BaseEventManager.role_name(resident.data.work_specialty),
	]
	details_lbl.text += "\nЗанятость: " + resident.work_status()
	training_button.text = "Прекратить обучение" if BaseEventManager.is_training_busy(resident) else "Обучить работе"
	rest_button.text = "Вернуть в смену" if resident.rest_requested else "Назначить отдых"
	var skills: PackedStringArray = []
	for role: String in resident.learned_skills:
		skills.append("%s %d/2" % [BaseEventManager.role_name(role), resident.skill_level(role)])
	details_lbl.text += "\nУсталость: %d%%" % resident.fatigue
	if expanded: details_lbl.text+="\nОпыт: "+(", ".join(skills) if not skills.is_empty() else "нет")
	var links: PackedStringArray = []
	for peer: String in resident.relationships:
		var value: int = int(resident.relationships[peer])
		if value != 0:
			links.append("%s %s" % [peer, "друг" if value >= 4 else ("соперник" if value <= -4 else ("симпатия" if value > 0 else "напряжение"))])
	if expanded and not links.is_empty():
		details_lbl.text += "\nСвязи: " + ", ".join(links)
	if expanded and not resident.recent_social_events.is_empty():
		details_lbl.text += "\n\nПоследние события:\n" + "\n".join(resident.recent_social_events)
	if resident.has_meta("neighbor_contract") or resident.has_meta("guest_worker"):
		training_button.visible = false
		rest_button.visible = false
		details_lbl.text += "\nНаряд закреплён договором с соседями."
		return
	var work_types: Array[String] = ["farm", "workshop", "medbay", "technical", "accounting", "none"]
	var names: Dictionary = {
		"farm": "Грибная ферма",
		"workshop": "Мастерская",
		"medbay": "Медпункт",
		"technical": "Техщитовая / Склад",
		"accounting": "Каморка / Быт холла",
		"hall": "Отдых / Холл",
		"none": "Отдых / Холл",
	}
	var option := OptionButton.new()
	for work: String in work_types:
		option.add_item(str(names[work]), work_types.find(work))
	option.selected = work_types.find(resident.data.work_specialty)
	if option.selected < 0:
		option.selected = work_types.size() - 1
	option.item_selected.connect(_set_work_specialty.bind(resident.get_instance_id(), work_types))
	details_box.add_child(option)
	details_box.move_child(option,details_lbl.get_index()+1)
	option.tooltip_text="Назначить работу"

func _set_work_specialty(index: int, resident_id: int, work_types: Array[String]) -> void:
	var resident := instance_from_id(resident_id) as ResidentController
	if is_instance_valid(resident) and resident.data != null and index >= 0 and index < work_types.size():
		resident.set_work_specialty(work_types[index])
		_refresh()

func _refresh_squad_list() -> void:
	for child: Node in squad_box.get_children():
		squad_box.remove_child(child)
		child.queue_free()
	squad_checks.clear()
	var resident_nodes: Array[Node] = get_tree().get_nodes_in_group("residents")
	for node: Node in resident_nodes:
		var resident: ResidentController = node as ResidentController
		if resident == null or resident.data == null:
			continue
		if resident.on_expedition or bool(resident.get_meta("guest_worker", false)) or resident.data.roster_category != "base":
			continue
		var check := CheckBox.new()
		if not resident.can_join_expedition():
			squad_roster.erase(resident.data)
			check.disabled = true
		check.text = resident.data.resident_name + " · " + resident.data.role_title
		check.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		if check.disabled: check.text+=" · занят"
		check.set_pressed_no_signal(squad_roster.has(resident.data))
		check.toggled.connect(_on_squad_check_toggled.bind(resident.data, check.get_instance_id()))
		squad_checks[resident.data] = check
		squad_box.add_child(check)
	for data in squad_roster.duplicate():
		if not squad_checks.has(data):
			squad_roster.erase(data)
	_update_briefing()

func _update_briefing() -> void:
	leader_choice.clear()
	if warden_check.button_pressed:
		leader_choice.add_item("Ведёт Управдом")
	var posts: Array[String] = []
	var tools: Array[String] = []
	for data in squad_roster:
		leader_choice.add_item("Ведёт " + data.resident_name)
		if data.work_specialty != "none":
			posts.append(BaseEventManager.role_name(data.work_specialty))
		if data.field_skill != "none":
			tools.append("тестер" if data.field_skill == "electric" else "ключ")
	var count := leader_choice.item_count
	briefing.text="Отряд %d/3   ·   Груз %d"%[count,ExpeditionManager.capacity_for(count)] if count else "Выберите хотя бы одного бойца"
	if tools: briefing.text+="\nС собой · "+", ".join(tools)
	if posts: briefing.text+="\nБез смены · "+", ".join(posts)
	launch_btn.disabled = count == 0 or ExpeditionManager.is_expedition_active
	patrol.disabled = launch_btn.disabled
	patrol.visible = get_tree().get_nodes_in_group("apartment_slots").size() > 6

func _start_patrol() -> void:
	if ExpeditionManager.start_expedition("patrol", "DEFAULT", squad_roster, warden_check.button_pressed, "", "", false):
		ExpeditionManager.squad_manager.select_leader(leader_choice.selected)
		close()

func _on_squad_check_toggled(on: bool, data: ResidentData, check_id: int) -> void:
	var check := instance_from_id(check_id) as CheckBox
	if is_instance_valid(check):
		_set_squad_member(data, on, check)

func _set_squad_member(data: ResidentData, on: bool, check: CheckBox) -> void:
	if on:
		if not squad_roster.has(data) and squad_roster.size() < (2 if warden_check.button_pressed else 3):
			squad_roster.append(data)
		else:
			check.set_pressed_no_signal(false)
	elif squad_roster.has(data):
		squad_roster.erase(data)
	_update_briefing()

func _on_warden_toggled(on: bool) -> void:
	var max_members: int = 2 if on else 3
	while squad_roster.size() > max_members:
		squad_roster.pop_back()
	_refresh_squad_list()

func _close_illicit_still() -> void:
	GameManager.flags.erase("moonshine_active")
	cover_btn.visible = false
	EconomyManager.status_message.emit("Подпольная бражка прикрыта.")

func _finish_day() -> void:
	if GameManager.finish_day():
		close()

func _launch_squad() -> void:
	var total: int = squad_roster.size() + (1 if warden_check.button_pressed else 0)
	if total < 1 or total > 3:
		EconomyManager.status_message.emit("Состав отряда должен содержать от 1 до 3 человек.")
		return
	close()
	var overlay := get_tree().get_first_node_in_group("expedition_overlay") as ExpeditionOverlay
	if overlay != null:
		overlay.open_elevator(squad_roster.duplicate(), warden_check.button_pressed, false,open)
		overlay.initial_leader = leader_choice.selected
