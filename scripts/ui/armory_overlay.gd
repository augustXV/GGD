extends CanvasLayer

const C := preload("res://scripts/combat/armory_catalog.gd")
const PREVIEW := preload("res://scripts/ui/armory_preview.gd")
const PAGES := ["Арсенал","Сборка","Производство","Чертежи","Мастерская"]
const INK := Color("d5dbd0")
const ACCENT := Color("e6c68b")
const MUTED := Color("98a39a")
var page := 0
var selected := 0
var family := "powder"
var plan := {}
var draft := ""
var confirming := false
var paused_before := false
var owners := []
var slot := "frame"
var maker_filter := 0
var fit_filter := 0
var stock_filter := 0
var pending_spare := 0
var note := ""
var panel: VBoxContainer
var rows: VBoxContainer
var scroll: ScrollContainer
var preview
var catalog_list: ItemList
var catalog_entries := []
var slot_filter: OptionButton
var inspector: VBoxContainer
var footer_label: Label
var confirm_button: Button
var cancel_button: Button

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color("171d1a")
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.theme = _theme()
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = VBoxContainer.new()
	bg.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,12)
	panel.add_theme_constant_override("separation",8)
	hide()

func _theme() -> Theme:
	var t:=preload("res://scenes/ui/dispatch_theme.tres").duplicate() as Theme
	t.default_font_size = 15
	var colors := {"normal":"27302b","hover":"38463c","pressed":"55533e","focus":"303a31","disabled":"222825"}
	for state in colors:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(colors[state])
		style.border_color = Color("a28757" if state in ["pressed","focus"] else "515d53")
		style.set_border_width_all(1)
		style.content_margin_left = 9
		style.content_margin_right = 9
		style.content_margin_top = 4
		style.content_margin_bottom = 4
		for type in ["Button","OptionButton"]:
			t.set_stylebox(state,type,style)
	for type in ["Button","OptionButton","Label","ItemList","LineEdit"]:
		t.set_color("font_color",type,INK)
		t.set_color("font_hover_color",type,Color("fff5dc"))
		t.set_color("font_pressed_color",type,ACCENT)
		t.set_color("font_disabled_color",type,MUTED)
	var board := StyleBoxFlat.new()
	board.bg_color = Color("202823")
	board.border_color = Color("465349")
	board.set_border_width_all(1)
	board.content_margin_left = 10
	board.content_margin_right = 10
	board.content_margin_top = 8
	board.content_margin_bottom = 8
	t.set_stylebox("panel","PanelContainer",board)
	t.set_stylebox("panel","ItemList",board)
	t.set_stylebox("normal","LineEdit",board)
	var selected_style := StyleBoxFlat.new()
	selected_style.bg_color = Color("514e39")
	selected_style.border_color = ACCENT
	selected_style.set_border_width_all(1)
	t.set_stylebox("selected","ItemList",selected_style)
	t.set_stylebox("selected_focus","ItemList",selected_style)
	t.set_constant("v_separation","ItemList",5)
	return t

func open() -> void:
	if visible: return
	owners = [Armory.WARDEN]
	for r in BaseEventManager.residents():
		if r.data and not r.data.is_warden and r.data.resident_name not in owners:
			owners.append(r.data.resident_name)
	for person in owners: Armory.ensure(person)
	paused_before = get_tree().paused
	get_tree().paused = true
	show()
	_tab(0)

func close() -> void:
	plan.clear()
	draft = ""
	pending_spare = 0
	if is_instance_valid(preview):
		preview.set_active(false)
	hide()
	get_tree().paused = paused_before

func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()

func _text(parent: Control, value: String, accent := false, font_size := 15) -> Label:
	var label := Label.new()
	label.text = value
	label.modulate = ACCENT if accent else INK
	label.add_theme_font_size_override("font_size",font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func _button(parent: Control, value: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = value
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func _line(parent: Control) -> HFlowContainer:
	var box := HFlowContainer.new()
	box.add_theme_constant_override("h_separation",6)
	box.add_theme_constant_override("v_separation",5)
	parent.add_child(box)
	return box

func _section(parent: Control, caption: String, width: float = 0.0) -> VBoxContainer:
	var board := PanelContainer.new()
	board.custom_minimum_size.x = width
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(board)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation",4)
	board.add_child(content)
	_text(content,caption,true,17)
	return content

func _options(parent: Control, values: Array, index: int, callback: Callable) -> OptionButton:
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.fit_to_longest_item = false
	for value in values: o.add_item(str(value))
	o.select(index)
	o.item_selected.connect(callback)
	parent.add_child(o)
	return o

func _tab(index: int) -> void:
	page = index
	confirming = false
	pending_spare = 0
	note = ""
	_refresh(false)

func _refresh(keep := true) -> void:
	var pos := scroll.scroll_vertical if keep and is_instance_valid(scroll) else 0
	if is_instance_valid(preview):
		preview.set_active(false)
		if preview.get_parent(): preview.get_parent().remove_child(preview)
		add_child(preview)
		preview.hide()
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	var heading := HBoxContainer.new()
	panel.add_child(heading)
	var title := _text(heading,"О Р У Ж Е Й Н А Я    /    УЧАСТОК %02d" % Armory.level,true,22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var level_label := _text(heading,C.LEVELS[Armory.level],false,15)
	level_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_button(heading,"Закрыть  [Esc]",close)
	var nav := _line(panel)
	for i in PAGES.size():
		var tab:=_button(nav,PAGES[i],_tab.bind(i))
		if i==page: tab.theme_type_variation="ActiveChoice"
	var job := Armory.job
	var status := "Свободных мастеров: %d" % Armory.workers().size()
	if not job.is_empty():
		status = "%s · осталось %d дн." % [job.artisan.data.resident_name if is_instance_valid(job.artisan) else "Нужен мастер",job.left]
	_text(panel,("ПИТАНИЕ: НОРМА" if Armory.powered() else "ПИТАНИЕ: < 50%")+"   |   "+status,true)
	if page in [0,1]:
		_bench()
		return
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	rows = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	if not Armory.notice.is_empty(): _text(rows,Armory.notice,true)
	match page:
		2: _production()
		3:
			for key in C.SPECIAL:
				var v: Array = C.SPECIAL[key]
				var state := "Изучен" if Armory.known.has(key) else ("На складе" if BaseEventManager.request_stock.get(key,0)>0 else "Не найден")
				_text(rows,"%s / %s · ур. %d · %s"%[state,v[0],v[2],v[4]],true)
				if state=="На складе": _order("Изучить","research",key)
		4:
			_text(rows,"Мастер занят до окончания заказа. При падении питания работа приостанавливается. Для ремонта оружие сдаётся на склад.")
			for i in range(1,6): _text(rows,"%d / %s"%[i,C.LEVELS[i]],i==Armory.level)
			if Armory.level<5: _order("Улучшить","upgrade")
	scroll.set_deferred("scroll_vertical",pos)

func _order(label: String, action: String, param := "", id := 0, target: Control = null) -> void:
	var q := Armory.quote(action,param,id,plan)
	_button(target if target else rows,"%s · %s / %d дн."%[label,EconomyManager.format_bundle(q.cost),q.days],_submit.bind(action,param,id))

func _submit(action: String,param: String,id: int) -> void:
	if Armory.order(action,param,id,plan if action=="assemble" else {},draft) and action=="assemble":
		draft = ""
		plan.clear()
	_refresh()

func _part(p: Dictionary) -> String:
	return "%s · %s · %.2f кг"%[p.title,C.MAKERS[p.maker],p.weight]

func _production() -> void:
	var bar := _line(rows)
	for f in C.FAMILIES:
		_button(bar,("● " if family==f else "")+C.FAMILIES[f][0],_family.bind(f))
	_text(rows,"Партия боезапаса · %d обычных и 8 усиленных"%[8 if family=="powder" else 12])
	if Armory.unlocked(family) or family=="powder": _order("Боезапас обоих калибров","ammo",family)
	for key in Armory.catalog:
		var part: Dictionary = Armory.catalog[key]
		if part.family in [family,"*"] and C.fits(family,part) and Armory.allowed(key):
			_order(_part(part)+(" + трос" if key=="bp_coil" else ""),"part",key)

func _family(f: String) -> void:
	family = f
	plan = Armory.defaults(f)
	pending_spare = 0
	note = ""
	_refresh(false)

func _select(index: int, ids: Array) -> void:
	selected = ids[index]
	pending_spare = 0
	note = ""
	_refresh(false)

func _active_family() -> String:
	if page==0 and Armory.guns.has(selected):
		return str(Armory.guns[selected].family)
	return family

func _bench() -> void:
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation",10)
	panel.add_child(body)
	var left := _section(body,"КАРТОТЕКА УЗЛОВ",290)
	if page==0:
		var ids: Array = []
		var names: Array = []
		for gun in Armory.guns.values():
			if gun.lost == "":
				ids.append(gun.id)
				names.append("№%d %s / %s" % [gun.id,gun.title,Armory.equipped.find_key(gun.id) if gun.id in Armory.equipped.values() else "склад"])
		if selected not in ids: selected = ids[0] if not ids.is_empty() else 0
		if not ids.is_empty(): _options(left,names,ids.find(selected),_select.bind(ids))
		else: _text(left,"В арсенале нет доступных изделий.")
		for gun in Armory.guns.values():
			if gun.lost!="": _text(left,"№%d потеряно: этаж %s" % [gun.id,gun.lost],false,13)
	else:
		var families: Array = C.FAMILIES.keys()
		var names: Array = []
		for f in families: names.append(C.FAMILIES[f][0])
		_options(left,names,families.find(family),func(i: int): _family(families[i]))
		if plan.is_empty(): plan = Armory.defaults(family)
		var title := LineEdit.new()
		title.placeholder_text = "Наименование проекта"
		title.text = draft
		title.max_length = 30
		title.text_changed.connect(func(value: String): draft=value; _update_inspector())
		left.add_child(title)
	_text(left,"Узел",true,13)
	slot_filter = _options(left,C.LABELS,C.SLOTS.find(slot),_choose_slot)
	_text(left,"Изготовитель",true,13)
	_options(left,["Все производители"]+C.MAKERS,maker_filter,func(i: int): maker_filter=i; _catalog())
	_options(left,["Все · совместимость","Только совместимые","Только несовместимые"],fit_filter,func(i: int): fit_filter=i; _catalog())
	_options(left,["Все · наличие","На складе","Доступно изготовить","Недоступно"],stock_filter,func(i: int): stock_filter=i; _catalog())
	catalog_list = ItemList.new()
	catalog_list.name = "PartCatalog"
	catalog_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	catalog_list.custom_minimum_size.y = 72
	catalog_list.allow_reselect = true
	catalog_list.item_selected.connect(_preview_part)
	left.add_child(catalog_list)
	_text(left,"Выбор ничего не списывает. Причина недоступности — справа.",false,13)
	if not is_instance_valid(preview):
		preview = PREVIEW.new()
	else:
		preview.get_parent().remove_child(preview)
	body.add_child(preview)
	preview.show()
	if not preview.slot_picked.is_connected(_pick_slot): preview.slot_picked.connect(_pick_slot)
	preview.set_active(true)
	var right := _section(body,"ПАСПОРТ ИЗДЕЛИЯ",318)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(sc)
	inspector = VBoxContainer.new()
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(inspector)
	var foot := HBoxContainer.new()
	panel.add_child(foot)
	footer_label = _text(foot,"",true)
	footer_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel_button = _button(foot,"Отменить",_cancel_preview)
	confirm_button = _button(foot,"ПОДТВЕРДИТЬ",_confirm_preview)
	confirm_button.theme_type_variation="PrimaryAction"
	_catalog()
	_update_inspector()

func _choose_slot(i: int) -> void:
	_pick_slot(C.SLOTS[i])

func _pick_slot(value: String) -> void:
	if value not in C.SLOTS: return
	slot = value
	note = ""
	slot_filter.select(C.SLOTS.find(slot))
	preview.select_slot(slot)
	_catalog()
	_update_inspector()

func _reason(p: Dictionary, stock: bool) -> String:
	if not C.fits(_active_family(),p): return "Несовместимое семейство или интерфейс узла."
	if p.level > Armory.level: return "Требуется уровень мастерской %d." % p.level
	if not stock and not Armory.allowed(p.key): return "Чертёж не изучен или технология не открыта."
	if page==0 and not stock: return "Не на складе: изготовьте деталь во вкладке «Производство»."
	return ""

func _catalog() -> void:
	if not is_instance_valid(catalog_list): return
	catalog_list.clear()
	catalog_entries.clear()
	var active := _active_family()
	for p in Armory.spares.values(): _catalog_item(p,true,active)
	for p in Armory.catalog.values(): _catalog_item(p,false,active)
	if catalog_entries.is_empty(): catalog_list.add_item("Нет подходящих записей")

func _catalog_item(p: Dictionary, stock: bool, active: String) -> void:
	if p.slot!=slot or (maker_filter>0 and p.maker!=maker_filter-1): return
	var fit := C.fits(active,p)
	if (fit_filter==1 and not fit) or (fit_filter==2 and fit): return
	var allowed := Armory.allowed(p.key)
	if stock_filter==1 and not stock: return
	if stock_filter==2 and (stock or not allowed): return
	if stock_filter==3 and (stock or allowed): return
	var reason := _reason(p,stock)
	var prefix := "№%d · %d%%" % [p.id,p.hp] if stock else ("чертёж" if allowed else "закрыто")
	var i := catalog_list.add_item("%s  %s\n%s" % [prefix,p.title,C.MAKERS[p.maker]])
	catalog_entries.append({"part":p,"stock":stock})
	catalog_list.set_item_tooltip(i,_part(p)+"\n"+(reason if not reason.is_empty() else "Предварительная примерка"))
	catalog_list.set_item_custom_fg_color(i,MUTED if not reason.is_empty() else INK)

func _preview_part(i: int) -> void:
	if i<0 or i>=catalog_entries.size(): return
	var entry: Dictionary = catalog_entries[i]
	var p: Dictionary = entry.part
	note = _reason(p,entry.stock)
	if page==0 and not note.is_empty(): pending_spare=0
	if note.is_empty():
		if page==0: pending_spare = int(p.id)
		else: plan[slot] = p.id if entry.stock else p.key
		note = "Примерка: "+p.title
	_update_inspector()

func _draft_gun() -> Dictionary:
	if page==0:
		if not Armory.guns.has(selected): return {}
		var copy: Dictionary = Armory.guns[selected].duplicate(true)
		if Armory.spares.has(pending_spare):
			var p: Dictionary = Armory.spares[pending_spare]
			if _reason(p,true).is_empty():
				copy.parts[p.slot] = p.duplicate(true)
		copy.stats = C.stats(copy)
		return copy
	var pieces := {}
	for s in C.SLOTS:
		var key = plan.get(s,Armory.defaults(family)[s])
		var part: Dictionary = Armory.spares.get(key,{}) if key is int else Armory.catalog.get(key,{})
		if part.is_empty() or part.slot!=s or not C.fits(family,part):
			part = Armory.catalog[Armory.defaults(family)[s]]
		pieces[s] = part.duplicate(true)
		if not pieces[s].has("hp"): pieces[s].hp=100
	var workers := Armory.workers()
	var artisan := workers[0].data.resident_name if not workers.is_empty() else "Проект"
	var gun := {"id":0,"title":draft if not draft.is_empty() else C.FAMILIES[family][1],"family":family,"maker":artisan,"parts":pieces}
	gun.stats = C.stats(gun)
	return gun

func _base_stats() -> Dictionary:
	if page==0: return Armory.guns[selected].stats if Armory.guns.has(selected) else {}
	var parts := {}
	for s in C.SLOTS:
		parts[s] = Armory.catalog[Armory.defaults(family)[s]].duplicate()
		parts[s].hp = 100
	return C.stats({"family":family,"parts":parts})

func _update_inspector() -> void:
	if not is_instance_valid(inspector): return
	for child in inspector.get_children():
		inspector.remove_child(child)
		child.queue_free()
	var gun := _draft_gun()
	preview.set_gun(gun)
	preview.select_slot(slot)
	if gun.is_empty():
		_text(inspector,"Нет изделия. Перейдите к сборке.")
		footer_label.text = "АРСЕНАЛ ПУСТ"
		confirm_button.disabled = true
		return
	_text(inspector,("№%d  " % selected if page==0 else "ПРОЕКТ  ")+str(gun.title),true,20)
	_text(inspector,str(gun.maker)+" / "+C.FAMILIES[gun.family][0])
	var stat: Dictionary = gun.stats
	var old := _base_stats()
	_text(inspector,"Состояние: %d%% · %s" % [stat.min_hp,Armory.ammo_name(stat.ammo)],true)
	var specs := [["damage","Урон"],["reach","Дальность"],["delay","Интервал"],["capacity","Ёмкость"],["mass","Масса"],["heat","Нагрев"],["spread","Разброс"],["recoil","Отдача"],["cool","Охлаждение"]]
	for row in specs:
		var key: String = row[0]
		var v := float(stat[key])
		var delta := v-float(old.get(key,v))
		_text(inspector,"%s   %.2f%s" % [row[1],v,("  (%+.2f)" % delta) if absf(delta)>0.001 else ""],absf(delta)>0.001,14)
	var part: Dictionary = gun.parts[slot]
	_text(inspector,C.LABELS[C.SLOTS.find(slot)].to_upper()+" / "+str(part.title),true)
	_text(inspector,"%s · ур. %d · %d%%" % [C.MAKERS[part.maker],part.level,part.hp])
	_text(inspector,note if not note.is_empty() else "Выберите запись в картотеке или узел на модели.",true,14)
	if page==0:
		var real: Dictionary = Armory.guns[selected]
		_text(inspector,"ИСТОРИЯ · день %d" % real.day,true)
		_text(inspector,"Вылазок %d · выстрелов %d · побед %d\nВладельцы: %s" % [real.raids,real.shots,real.kills,", ".join(real.owners)],false,13)
		var actual: Dictionary = real.parts[slot]
		if actual.hp<100: _order("Ремонт узла","repair",slot,selected,inspector)
		var people: Array = ["На склад"]+owners
		var holder = Armory.equipped.find_key(selected)
		var assign_select := OptionButton.new()
		assign_select.fit_to_longest_item = false
		for p in people: assign_select.add_item(p)
		assign_select.select(maxi(0,people.find(holder)))
		inspector.add_child(assign_select)
		_button(inspector,"Передать",func(): Armory.assign(selected,"" if assign_select.selected==0 else people[assign_select.selected]); _refresh())
		_button(inspector,"Подтвердить разборку" if confirming else "Разобрать",_strip)
		footer_label.text = "Замена · 1 деталь" if pending_spare else "Характеристики"
		confirm_button.text = "УСТАНОВИТЬ"
		confirm_button.disabled = pending_spare==0
	else:
		var q := Armory.quote("assemble",family,0,plan)
		var price := EconomyManager.format_bundle(q.cost)+(" + трос" if "bp_coil" in plan.values() else "")
		footer_label.text = "ЗАКАЗ   |   %s / %d дн." % [price,q.days]
		_text(inspector,"Смета: %s / %d дн." % [price,q.days],true)
		confirm_button.text = "ЗАКАЗАТЬ СБОРКУ"
		confirm_button.disabled = not Armory.unlocked(family)
		if confirm_button.disabled: _text(inspector,"Технология закрыта. Требуется мастерская ур. %d и соответствующие чертежи." % C.FAMILIES[family][2],true)
	if not Armory.notice.is_empty(): _text(inspector,Armory.notice,true,13)

func _cancel_preview() -> void:
	pending_spare = 0
	plan = Armory.defaults(family)
	note = "Примерка отменена."
	_catalog()
	_update_inspector()

func _confirm_preview() -> void:
	if page==0:
		if pending_spare and Armory.swap(selected,pending_spare): pending_spare = 0
		note = Armory.notice
		_refresh()
	else:
		_submit("assemble",family,0)

func _strip() -> void:
	if confirming:
		Armory.dismantle(selected)
		pending_spare = 0
	confirming = not confirming
	_refresh()
