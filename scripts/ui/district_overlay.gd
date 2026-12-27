extends CanvasLayer

var root: Control
var list: VBoxContainer
var back: Callable
var outcome := ""

func _ready() -> void:
	layer = 15
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 580)
	center.add_child(panel)
	var outer := VBoxContainer.new()
	panel.add_child(outer)
	var title := Label.new()
	title.text = "Связь с соседями · районное хозяйство"
	title.add_theme_font_size_override("font_size", 21)
	outer.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	var close := Button.new()
	close.text = "Вернуться к Доске нарядов"
	close.pressed.connect(func():
		root.hide()
		if back.is_valid(): back.call())
	outer.add_child(close)
	root.hide()

func open(on_close: Callable) -> void:
	back = on_close
	root.show()
	_refresh()

func _label(text: String, header := false) -> void:
	var node := Label.new()
	node.text = text
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if header:
		node.add_theme_color_override("font_color", Color("d8b879"))
		node.add_theme_font_size_override("font_size", 18)
	list.add_child(node)

func _button(text: String, callback: Callable, disabled := false) -> void:
	var btn := Button.new()
	btn.text = text
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.disabled = disabled
	btn.pressed.connect(func():
		callback.call()
		_refresh())
	list.add_child(btn)

func _refresh() -> void:
	for child: Node in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var world: Dictionary = ExpeditionManager.communities
	ExpeditionManager.community_ids()
	var net = GameManager.district
	var social = GameManager.district_social
	net.ensure(world)
	social.ensure(world, net.connected)
	_label("Родной блок", true)
	_label(net.summary())
	if GameManager.household_powered():
		_label("Оплаченное обслуживание районной сети: дом и грибницы работают без расхода аварийного топлива.")
	if not outcome.is_empty():
		_label(outcome)
	for service: String in net.SERVICES:
		var supply_ok: bool = net.raw_supply("home", service)
		if not supply_ok:
			_button("Выяснить причину: " + str(net.LABELS[service]), func():
				outcome = net.diagnose_home(service)
				EconomyManager.status_message.emit(outcome))
	if not net.raw_supply("home", "power"):
		_button("Подключить местный резерв (1 топливо / цикл)", func():
			outcome = "Резерв работает." if net.reserve_power() else "Резерв уже включён или нет топлива.")
	_button("Перекрыть транзит тепла (соседи останутся без подачи)" if net.heat_transit_open else "Восстановить транзит тепла", func():
		net.set_heat_transit(not net.heat_transit_open, world))
	if net.redirected_to != "":
		_button("Согласовать общий поток воды", func(): net.redirect_water("", world))
	for site: String in net.sites:
		var node: Dictionary = net.sites[site]
		if not node.known:
			continue
		_label("%s · этаж №%s · %s" % [net.site_title(site), node.floor_number, "неисправен" if node.fault else ("изолирован" if node.isolated else "работает")])
		if node.fault:
			for id: String in net.connected:
				if id == "home" or not world.has(id): continue
				var c: Dictionary = world[id]
				_button("Попросить %s устранить сбой (2 пайка)" % c.title, func():
					outcome = net.last_report if net.ask_repair(site, id) else "Договор невозможен: нет запасов, допуск закрыт или не хватает оплаты.")
	_label("Известные блоки", true)
	for id: String in world:
		var c: Dictionary = world[id]
		if not c.known:
			continue
		if not net.home_system_available("comms"):
			_label("%s · этаж №%s · связь потеряна; состояние нужно проверить лично." % [c.title, c.floor_number], true)
			continue
		_label("%s · этаж №%s · %s" % [c.title, c.floor_number, {"active": "живой блок", "quarantine": "карантин", "ruined": "погибший", "abandoned": "опустел"}.get(c.status, c.status)], true)
		_label("Последняя весть: " + str(c.last_report) + "\n" + social.describe(id))
		if not c.route_open or c.attitude == "hostile" or c.status == "ruined":
			continue
		_button("Помочь: 3 пайка", func():
			outcome = "Пайки отправлены." if social.help(id, "food", 3) else "Недостаточно ресурсов, нет связи или нет места.")
		_button("Помочь: 2 детали", func():
			outcome = "Детали отправлены." if social.help(id, "parts", 2) else "Недостаточно ресурсов, нет связи или нет места.")
		if net.connected.has(id) and c.status == "active":
			_button("Совместное обслуживание насосной · 1 деталь сейчас и каждые 3 цикла", func():
				outcome = "Договор заключён." if social.sign_maintenance(id) else "Нет возможности заключить договор.", social.maintenance.has(id))
		if c.status == "abandoned":
			_button("Поддержать заселение (4 пайка + 3 детали)", func():
				outcome = "Есть новый житель." if social.resettle(id) else "Нужен переселенец, открытый путь и ресурсы.")
	if social.assembly_pending:
		_button("Редкое собрание Управдомов по общей беде (1 паёк)", func():
			outcome = "Собрание состоялось." if social.convene() else "Нет условий для собрания.")
	if net.home_system_available("comms") and not social.notices.is_empty():
		_label("Последние вести", true)
		for notice: String in social.notices:
			_label(notice)
