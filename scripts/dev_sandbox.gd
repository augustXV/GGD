extends Node

const MAIN := preload("res://scenes/main_test.tscn")
const PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
var world: Node
var panel: PanelContainer
var form: VBoxContainer
var status: Label
var floor_number: SpinBox
var seed_number: SpinBox
var day: SpinBox
var seconds: SpinBox
var biome: OptionButton
var profile: OptionButton
var phase: OptionButton
var event: OptionButton
var roster: ItemList
var warden: CheckBox
var resources: Dictionary = {}
var busy := false

func _ready() -> void:
	call_deferred("_initialize")

func _initialize() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var toggle := Button.new()
	toggle.text = "DEV / Sandbox"
	toggle.position = Vector2(12, 12)
	layer.add_child(toggle)
	panel = PanelContainer.new()
	panel.position = Vector2(12, 48)
	panel.custom_minimum_size = Vector2(430, 0)
	layer.add_child(panel)
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0.055, 0.065, 0.072, 0.97)
	background.content_margin_left = 10
	background.content_margin_right = 10
	background.content_margin_top = 8
	background.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", background)
	var body := VBoxContainer.new()
	panel.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(430, 440)
	body.add_child(scroll)
	form = VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(form)
	var title := Label.new()
	title.text = "DEV · Temporary session (no progress saved)"
	form.add_child(title)
	floor_number = _number("Floor", 10000, 99999, 54320)
	seed_number = _number("Seed (nonzero)", 1, 2147483647, 54320)
	biome = _options("Biome", PROFILE.ORDINARY + PROFILE.SPECIAL + ["DEFAULT"])
	profile = _options("Profile", ["shallow", "deep", "secret"])
	day = _number("Day", 1, 999, 1)
	phase = _options("Phase", ["DAY", "SIREN", "SAMOSBOR"])
	seconds = _number("Seconds left (non-day)", 1, 600, 30)
	for key: String in EconomyManager.RESOURCE_NAMES:
		resources[key] = _number(EconomyManager.RESOURCE_NAMES[key], 0, preload("res://data/default_economy_config.tres").base_storage_cap, 20)
	warden = CheckBox.new()
	warden.text = "Include warden"
	warden.button_pressed = true
	form.add_child(warden)
	roster = ItemList.new()
	roster.select_mode = ItemList.SELECT_MULTI
	roster.custom_minimum_size.y = 95
	form.add_child(roster)
	event = _options("Base event", ["None"])
	var build := Button.new()
	build.text = "Create / reset expedition"
	build.pressed.connect(func(): rebuild.call_deferred())
	body.add_child(build)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(status)
	toggle.pressed.connect(func():
		if not busy:
			_set_open(not panel.visible))
	await _fresh_world()
	for person in BaseEventManager.residents():
		if person.data != null and person.can_join_expedition() and person.data.roster_category == "base":
			roster.add_item(person.data.resident_name)
			roster.set_item_metadata(roster.item_count - 1, person.data.default_dialogue_id)
	for kind in BaseEventManager.CATALOG.EVENTS:
		event.add_item(kind)
	_set_open(true)

func _row(caption: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	form.add_child(row)
	var label := Label.new()
	label.text = caption
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row

func _number(caption: String, low: int, high: int, initial: int) -> SpinBox:
	var control := SpinBox.new()
	control.min_value = low
	control.max_value = high
	control.value = initial
	_row(caption).add_child(control)
	return control

func _options(caption: String, choices: Array) -> OptionButton:
	var control := OptionButton.new()
	for choice in choices:
		control.add_item(str(choice))
	_row(caption).add_child(control)
	return control

func _set_open(open: bool) -> void:
	panel.visible = open
	get_tree().paused = open

func _fresh_world() -> void:
	if is_instance_valid(world):
		DialogueManager.close_dialogue()
		GameManager.reset_run()
		GameManager.moonshine_active = false
		GameManager.moonshine_cycles = 0
		GameManager.field_surgery_days = 0
		GameManager.school_loot_runs = 0
		GameManager.school_base_days = 0
		ExpeditionManager.last_destination = ""
		world.queue_free()
		await get_tree().process_frame
	GameManager.current_floor_id = "54321" if int(floor_number.value) != 54321 else "54322"
	GameManager.current_day = int(day.value)
	world = MAIN.instantiate()
	add_child(world)
	for i in range(20):
		await get_tree().physics_frame

func rebuild() -> bool:
	if busy:
		return false
	var ids: Array = []
	for i in roster.get_selected_items():
		ids.append(roster.get_item_metadata(i))
	var include := warden.button_pressed
	if ids.size() + int(include) not in [1, 2, 3]:
		status.text = "Choose 1–3 squad members."
		return false
	busy = true
	_set_open(false)
	await _fresh_world()
	var selected: Array[ResidentData] = []
	for person in BaseEventManager.residents():
		if person.data != null and person.data.default_dialogue_id in ids:
			selected.append(person.data)
	for key in resources:
		EconomyManager.add_resource(key, int(resources[key].value) - EconomyManager.get_amount(key))
	var kind := event.get_item_text(event.selected)
	var event_id := 0
	if kind != "None":
		if kind in BaseEventManager.available_kinds():
			event_id = BaseEventManager.open_event(kind)
		if event_id == 0:
			status.text = "Event unavailable with this state: " + kind
			busy = false
			_set_open(true)
			return false
	var started := selected.size() == ids.size() and ExpeditionManager.start_expedition(profile.get_item_text(profile.selected), biome.get_item_text(biome.selected), selected, include, str(int(floor_number.value)), "DEV floor %d" % int(floor_number.value), false, int(seed_number.value))
	if started:
		if phase.selected >= 1:
			GameManager._advance_phase()
		if phase.selected == 2:
			# The real Samosbor transition kills exposed actors; begin the preset in its existing refuge.
			var sector := ExpeditionManager.active_sector
			var members := ExpeditionManager.squad_manager.members
			for i in range(members.size()):
				members[i].global_position = sector._entry_room.to_global(sector.service.REFUGE + Vector3(float(i - 1) * 1.4, 0.25, 0))
				members[i].velocity = Vector3.ZERO
			await get_tree().physics_frame
			sector.service.operate("seal", members[0])
			if not members.all(sector.service.protected):
				status.text = "Cannot seal refuge for Samosbor preset."
				busy = false
				_set_open(true)
				return false
			GameManager._advance_phase()
		if phase.selected != 0:
			GameManager.seconds_left = seconds.value
			GameManager.time_updated.emit(seconds.value)
		status.text = "Created. Event: %d" % event_id
	else:
		status.text = "Cannot start: check squad and fuel."
	busy = false
	_set_open(not started)
	return started
