extends InteractableBase

const SURFACE := preload("res://scripts/building/base_surface.gd")
const VISUAL := preload("res://scripts/visual/actor_visual.gd")
var community_id := ""
var block: Node3D
var gate: StaticBody3D
var panel: Window
var _actor: PlayerController

func _ready() -> void:
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8, 1.4, 0.8)
	shape.shape = box
	shape.position.y = 0.7
	add_child(shape)
	var mesh := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = Vector3(0.55, 1.2, 0.35)
	mesh.mesh = m
	mesh.position.y = 0.6
	mesh.material_override = WallMaterialLibrary.get_material("wall_shared_utility_pipes", false)
	add_child(mesh)
	if preload("res://scripts/visual/prop_visual.gd").mount(self, "custom_console", mesh.position, (mesh.mesh as BoxMesh).size) != null:
		mesh.hide()
	add_to_group("community_posts")
	var sign := Label3D.new()
	var c := ExpeditionManager.get_community(community_id)
	sign.text = str(c.title) + "\nДомофон"
	sign.position.y = 1.8
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.font_size = 28
	sign.pixel_size = 0.008
	add_child(sign)

func get_prompt_text() -> String:
	return "[SPACE] Домофон: " + str(ExpeditionManager.get_community(community_id).get("title", ""))

func interact(actor: Node3D) -> void:
	if not ExpeditionManager.is_expedition_active or actor.global_position.distance_to(global_position) > 4.5:
		return
	var c := ExpeditionManager.get_community(community_id)
	if c.is_empty():
		return
	_actor = actor as PlayerController
	if is_instance_valid(_actor):
		_actor.is_input_locked = true
		_actor.velocity = Vector3.ZERO
	var memory := ExpeditionManager.get_floor_state(str(c.floor_number))
	if int(c.get("greeted_visit", -1)) != int(memory.visits):
		c.greeting = ExpeditionManager.community_world.greet(community_id)
		c.greeted_visit = memory.visits
	_show_dialog()

func can_admit() -> bool:
	var c := ExpeditionManager.get_community(community_id)
	return ExpeditionManager.community_world.admit(c) or (c.status == "ruined" and not bool(c.rescued) and bool(c.route_open)) or (c.status == "abandoned" and bool(c.route_open))

func open_gate() -> bool:
	if not can_admit():
		EconomyManager.status_message.emit("Гермодверь закрыта: без допуска.")
		return false
	gate.collision_layer = 0
	gate.hide()
	var link := gate.get_node("GateRoute") as NavigationLink3D
	link.enabled = true
	gate.set_meta("opened", true)
	return true

func trade() -> bool:
	var c := ExpeditionManager.get_community(community_id)
	if c.attitude == "hostile" or c.status in ["ruined", "abandoned"] or not bool(c.route_open) or int(c.last_trade) == GameManager.current_day:
		return false
	var item := "fuel" if c.profile == "workshop" else ("meds" if c.profile == "medbay" else "food")
	var cost: Dictionary = {str(c.need): 2}
	var gain: Dictionary = {item: 2}
	if item == str(c.need) or int(c.stock.get(item, 0)) < 2 or not ExpeditionManager.field_has_resources(cost):
		return false
	if ExpeditionManager.carried_weight() - ExpeditionManager.cargo_weight(cost) + ExpeditionManager.cargo_weight(gain) > ExpeditionManager.cargo_capacity:
		return false
	if not ExpeditionManager.spend_field_resources(cost):
		return false
	ExpeditionManager.collect_supplies(gain)
	c.stock[item] -= 2
	c.stock[c.need] = int(c.stock.get(c.need, 0)) + 2
	c.last_trade = GameManager.current_day
	ExpeditionManager.adjust_community_trust(community_id, 5)
	return true

func _show_dialog() -> void:
	if is_instance_valid(panel):
		panel.queue_free()
	var c := ExpeditionManager.get_community(community_id)
	panel = Window.new()
	panel.title = str(c.title)
	panel.size = Vector2i(580, 480)
	panel.min_size = Vector2i(440, 320)
	panel.transient = true
	panel.exclusive = true
	add_child(panel)
	panel.close_requested.connect(_close)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(box)
	var state := {"active":"действует", "quarantine":"карантин", "ruined":"погибший блок"}
	var attitudes := {"friendly":"доброжелательные", "neutral":"закрытые нейтралы", "hostile":"реквизиторы"}
	var profiles := {"workshop":"ремонт", "farm":"пища", "medbay":"медицина", "guard":"охрана"}
	var utilities: Array[String] = []
	for key in c.utilities:
		if not bool(c.utilities[key]):
			utilities.append(str(key))
	var info := Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "%s\nУправдом: %s • %s • %s\nУслуга: %s. Нужда: %s\nДоверие: %d. Запасы: %s\nСвязь: %s\n%s" % [c.get("greeting", ""), c.leader, state.get(c.status, c.status), attitudes.get(c.attitude, c.attitude), profiles.get(c.profile,c.profile), EconomyManager.format_bundle({str(c.need): 2}), int(c.trust), EconomyManager.format_bundle(c.stock), ", ".join(utilities) if not utilities.is_empty() else "системы доступны", c.last_report]
	GameManager.district.ensure(ExpeditionManager.communities)
	GameManager.district_social.ensure(ExpeditionManager.communities, GameManager.district.connected)
	info.text += "\n" + GameManager.district_social.describe(community_id)
	box.add_child(info)
	if c.attitude != "hostile" and c.status not in ["ruined", "abandoned"]:
		_button(box, "Передать 3 пайка из груза", func():
			EconomyManager.status_message.emit("Помощь передана." if GameManager.district_social.help(community_id, "food", 3, true) else "Недостаточно груза или путь закрыт.")
			_show_dialog())
	_button(box, "Попросить открыть гермодверь" if can_admit() else "Отказ во входе (переговоры через шлюз)", func(): 
		open_gate()
		_close())
	if c.attitude != "hostile" and c.status not in ["ruined", "abandoned"]:
		_button(box, "Обмен: " + EconomyManager.format_bundle({str(c.need): 2}) + " на припасы", func():
			EconomyManager.status_message.emit("Обмен состоялся." if trade() else "Обмен недоступен: запасы, груз или маршрут.")
			_show_dialog())
	if c.status == "ruined":
		_button(box, "Выслушать историю Н-17", func(): 
			EconomyManager.status_message.emit("Квоту забрали до аварии. Последние выжившие переждали самосбор в герметичной мастерской.")
			_close())
	_add_labor_options(box, c)
	_button(box, "Уйти", _close)
	panel.popup_centered()

func _add_labor_options(box: VBoxContainer, c: Dictionary) -> void:
	var offers := ExpeditionManager.get_labor_offers(str(c.id))
	if offers.is_empty():
		return
	var header := Label.new()
	header.text = "Рабочие смены: 1/3 цикла; по ресурсу либо ремонтом."
	box.add_child(header)
	for offer: Dictionary in offers:
		var title := ("Отправить" if offer.direction == "outgoing" else "Пригласить") + ": %s (%s, пост: %s)" % [offer.name, offer.profession, offer.post]
		var label := Label.new()
		label.text = title
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(label)
		var row := HBoxContainer.new()
		box.add_child(row)
		for duration: int in [1, 3]:
			for payment: String in ["resource", "service"]:
				var text := "%d ц. • %s" % [duration, "ресурс" if payment == "resource" else "ремонт"]
				var btn := Button.new()
				btn.text = text
				btn.disabled = not bool(offer.available)
				btn.tooltip_text = "За цикл: 2 ресурса или ремонт; расчёт один раз."
				btn.pressed.connect(_sign_labor.bind(offer.id, offer.direction, duration, payment))
				row.add_child(btn)

func _sign_labor(person_id: String, direction: String, duration: int, payment: String) -> void:
	if ExpeditionManager.hire_worker(community_id, person_id, direction, duration, payment):
		_close()
	else:
		EconomyManager.status_message.emit("Договор недоступен: пост, путь, здоровье или оплата.")

func _button(parent: VBoxContainer, title: String, action: Callable) -> Button:
	var btn := Button.new()
	btn.text = title
	btn.custom_minimum_size.y = 43
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn

func _exit_tree() -> void:
	if is_instance_valid(_actor):
		_actor.is_input_locked = false

func _close() -> void:
	if is_instance_valid(_actor):
		_actor.is_input_locked = false
	if is_instance_valid(panel):
		panel.queue_free()
	panel = null
