extends CanvasLayer

var post
var body: VBoxContainer
var header:=VBoxContainer.new()
var deck:=HBoxContainer.new()
var sheet:VBoxContainer
var list_scroll:ScrollContainer
var details_scroll:ScrollContainer
var primary:Button
var frame: VBoxContainer
var radio_view
var radio_mode := "journal"
var radio_preview := ""
var radio_seen: Dictionary = {}
var radio_message := ""
var radio_busy := false
var radio_epoch := 0
var tabs:Dictionary={}
var heading:=Label.new()
var description: Label
var supplies:=Label.new()
var notice:=Label.new()
var notice_page := ""
var last_page:=""
var show_log:=false
var show_help:=false
var main: ColorRect
var status := Label.new()
var page := "radio"
var last_width := 0.0
var selected: Array[ResidentController] = []
var selected_person: ResidentController
const PAGE_TITLES := {"radio":"Наряды","lift":"Отряд","clean":"Уборка","store":"Снабжение","people":"Состав поста","block":"Жилые блоки"}
const PAGE_DESCRIPTIONS := {
	"radio": "Выберите наряд или передайте рапорт.",
	"lift": "Соберите отряд и выберите этаж.",
	"clean": "Убирайте слизь, чтобы сохранить подвоз. Выберите бойцов.",
	"store": "Обменяйте талоны на припасы.",
	"people": "Назначайте бойцов поста в отряд или на уборку.",
	"block": "Обмен с жильцами соседних блоков и переселение."
}
var feedback := ""
var fade := 0.0

func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(status)
	status.position = Vector2(18,42)
	status.add_theme_color_override("font_color",Color("ffdc9b"))
	var strip:=StyleBoxFlat.new()
	strip.bg_color=Color("0b110fd9")
	strip.set_content_margin_all(5)
	status.add_theme_stylebox_override("normal",strip)
	status.mouse_filter=Control.MOUSE_FILTER_IGNORE
	status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	EconomyManager.status_message.connect(_message)
	main = ColorRect.new()
	main.color = Color("0d1716f9")
	add_child(main)
	main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main.anchor_left = 0.08
	main.anchor_right = 0.92
	main.anchor_top = 0.08
	main.anchor_bottom = 0.92
	frame = VBoxContainer.new()
	main.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,24)
	frame.add_theme_constant_override("separation",14)
	frame.add_child(header)
	var row:=HBoxContainer.new()
	header.add_child(row)
	heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	heading.add_theme_font_size_override("font_size",21)
	row.add_child(heading)
	button(row,"Закрыть  [Esc]",close)
	description = Label.new()
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.modulate = Color("d2d9c9")
	header.add_child(description)
	supplies.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	supplies.modulate=Color("d2d9c9")
	header.add_child(supplies)
	supplies.hide()
	notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	notice.modulate=Color("ffd08a")
	header.add_child(notice)
	frame.add_child(HSeparator.new())
	deck.size_flags_vertical=Control.SIZE_EXPAND_FILL
	deck.add_theme_constant_override("separation",20)
	frame.add_child(deck)
	list_scroll=_column(0.95)
	details_scroll=_column(1.35)
	body=list_scroll.get_child(0)
	sheet=details_scroll.get_child(0)
	radio_view = preload("res://scripts/ui/radio_journal.gd").new()
	main.add_child(radio_view)
	radio_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	radio_view.preview_requested.connect(_radio_preview)
	radio_view.primary_requested.connect(_radio_primary)
	radio_view.journal_requested.connect(_radio_journal)
	radio_view.repeat_requested.connect(_radio_repeat)
	radio_view.aux_requested.connect(_radio_aux)
	radio_view.back_requested.connect(_radio_back)
	radio_view.close_requested.connect(close)
	main.hide()

func _column(ratio:float) -> ScrollContainer:
	var pane:=ScrollContainer.new()
	pane.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	pane.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	pane.size_flags_stretch_ratio=ratio
	deck.add_child(pane)
	var contents:=VBoxContainer.new()
	contents.add_theme_constant_override("separation",10)
	contents.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	pane.add_child(contents)
	return pane

func _message(value: String) -> void:
	feedback = value
	fade = 5

func _process(dt: float) -> void:
	if not is_instance_valid(post): return
	if ExpeditionManager.is_expedition_active: post.check_patrol()
	fade -= dt
	status.visible = not main.visible and not GameManager.is_game_over and (ExpeditionManager.is_expedition_active or post.orders.grade > 0 or GameManager.current_phase != GameManager.Phase.DAY or fade > 0)
	var alert := GameManager.current_phase!=GameManager.Phase.DAY
	var summary:="Пост %s"%GameManager.current_floor_id
	if alert:
		summary="%s   %d с   ·   %s"%[GameManager.get_phase_name(),ceili(GameManager.seconds_left),"Укрытие ГЗ-01 у лифта" if ExpeditionManager.is_expedition_active else "За гермодверь поста"]
	elif ExpeditionManager.is_expedition_active:
		summary="Свободная вылазка"
		if post.orders.field!=null:
			summary="Вернитесь к лифту" if post.surveyed or post.inspected else post.orders.field.hint
	elif post.orders.grade>0:
		summary="Рация поста · передать рапорт"
	if fade>0: summary += "\n"+feedback.left(100)
	var width:=get_viewport().get_visible_rect().size.x
	if status.text!=summary or width!=last_width:
		last_width=width
		status.text=summary
		var font:=status.get_theme_font("font")
		var measured:=font.get_multiline_string_size(summary,HORIZONTAL_ALIGNMENT_LEFT,-1,status.get_theme_font_size("font_size"))
		status.size=Vector2(minf(width-36,measured.x+18),0)

func _input(e: InputEvent) -> void:
	if not e is InputEventKey or not e.pressed or e.echo or not is_instance_valid(post): return
	if main.visible and e.physical_keycode in [KEY_ESCAPE, KEY_J]:
		if e.physical_keycode == KEY_ESCAPE and page == "radio" and radio_view.close_aux():
			get_viewport().set_input_as_handled()
			return
		close()
	elif main.visible and page == "radio" and e.physical_keycode in [KEY_UP, KEY_DOWN]:
		radio_view.move_preview(-1 if e.physical_keycode == KEY_UP else 1)
	elif e.physical_keycode == KEY_J and not get_tree().paused and not DialogueManager.is_dialogue_active and not GameManager.is_game_over:
		if not post.open_nearby_menu(): return
	else: return
	get_viewport().set_input_as_handled()

func open(tab := "radio", person: ResidentController = null, incoming := false) -> void:
	if GameManager.current_phase != GameManager.Phase.DAY or GameManager.is_game_over or ExpeditionManager.is_expedition_active: return
	if not main.visible and (get_tree().paused or DialogueManager.is_dialogue_active): return
	if tab == "lift" and post.orders.grade > 0: tab = "radio"
	if tab == "radio": post.orders.refresh(post)
	if tab == "lift":
		post.dispatch = post.dispatch.filter(func(r): return is_instance_valid(r) and r.can_join_expedition())
	radio_epoch += 1
	radio_busy = false
	radio_message = ""
	page = tab
	notice_page = ""
	selected_person = person if is_instance_valid(person) else null
	show_log = false
	show_help = false
	selected.clear()
	if tab == "radio":
		_prune_seen()
		radio_mode = "receipt" if post.orders.grade > 0 else "journal"
		var unread := unread_id()
		if incoming and radio_mode == "journal" and not unread.is_empty():
			radio_mode = "incoming"
			radio_preview = unread
			radio_seen[unread] = true
			post.sync_radio(false)
		else:
			radio_preview = str(post.orders.active.get("id", ""))
			if _offer(radio_preview).is_empty() and not post.orders.offers.is_empty():
				radio_preview = post.orders.offers[0].id
	main.show()
	get_tree().paused = true
	refresh()

func close() -> void:
	radio_epoch += 1
	radio_busy = false
	if is_instance_valid(radio_view): radio_view.deactivate()
	main.hide()
	get_tree().paused = false

func _prune_seen() -> void:
	if post.orders.grade > 0: return
	var ids := {}
	for task in post.orders.offers: ids[task.id] = true
	for id in radio_seen.keys():
		if not ids.has(id): radio_seen.erase(id)

func unread_id() -> String:
	for task in post.orders.offers:
		if not radio_seen.has(task.id): return str(task.id)
	return ""

func _offer(id: String) -> Dictionary:
	for task in post.orders.offers:
		if task.id == id: return task
	return {}

func _radio_render() -> void:
	var jobs = post.orders
	if radio_mode == "receipt" and jobs.grade > 0:
		radio_view.show_journal(jobs.offers, str(jobs.active.get("id", "")), jobs.active, jobs.TITLES, jobs.GUIDE, post.sludge > 0)
		radio_view.show_receipt(jobs.active, jobs.outcome)
	elif radio_mode == "incoming" and not _offer(radio_preview).is_empty():
		radio_view.show_incoming(_offer(radio_preview), jobs.active, jobs.GUIDE, radio_view.mode != "incoming")
	else:
		radio_mode = "journal"
		radio_view.show_journal(jobs.offers, radio_preview, jobs.active, jobs.TITLES, jobs.GUIDE, post.sludge > 0, radio_message, radio_view.mode == "incoming")
		if post.sludge > 0:
			radio_view.set_clean_status("Подвоз сорван" if post.deadline <= 0 else "До срыва поставок: %d цикл." % post.deadline)
	primary = radio_view.current_primary()

func _radio_preview(id: String) -> void:
	if page != "radio" or radio_mode != "journal" or radio_busy or id == radio_preview: return
	var task := _offer(id)
	if task.is_empty(): return
	radio_preview = id
	radio_message = ""
	radio_view.show_detail(task, post.orders.active)

func _radio_journal() -> void:
	if radio_busy: return
	radio_mode = "journal"
	refresh()

func _radio_repeat() -> void:
	if not radio_busy: radio_view.repeat_phrase()

func _radio_primary(id: String) -> void:
	if radio_busy or page != "radio": return
	var jobs = post.orders
	if jobs.grade > 0:
		_report()
		return
	if radio_mode == "journal" and (id.is_empty() or id == str(jobs.active.get("id", ""))):
		open("lift")
		return
	# Resolve the stable id again; never accept a stale preview or change the target on hover.
	jobs.refresh(post)
	var task := _offer(id)
	radio_mode = "journal"
	if task.is_empty():
		radio_message = "Вызов снят"
		refresh()
		return
	radio_preview = id
	radio_seen[id] = true
	if not _select(task):
		radio_message = "Вызов снят"
		refresh()
	else:
		radio_view.play("switch")
	post.sync_radio(false)

func _radio_aux(kind: String) -> void:
	if radio_busy: return
	match kind:
		"clean": open("clean")
		"lift": open("lift")
		"history": radio_view.show_aux("history", "\n\n".join(post.orders.history) if not post.orders.history.is_empty() else "Рапортов пока нет.")
		"help": radio_view.show_aux("help", "За наряд — талон и 2–6 патронов. За разведданные — 2 патрона один раз. Подвоз даёт топливо и детали или химию за задания, кроме обследования.\n\nЦикл длится 3 минуты или до возвращения. При сирене укройтесь за гермодверью поста или в ГЗ-01 у лифта.")

func _radio_back() -> void:
	radio_mode = "journal"
	refresh()

func line(value: String,accent := false,where:Control=null) -> Label:
	var label:=Label.new()
	label.text=value
	label.modulate=Color("ffcf85" if accent else "d6dfd3")
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	if accent: label.add_theme_font_size_override("font_size",18)
	var host:=body if where==null else where
	host.add_child(label)
	return label

func button(parent: Control,title: String,fn: Callable,disabled := false) -> Button:
	var b:=Button.new()
	b.text=title
	b.disabled=disabled
	b.pressed.connect(fn)
	b.custom_minimum_size.y=39
	if parent is VBoxContainer:
		b.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		b.alignment=HORIZONTAL_ALIGNMENT_LEFT
	parent.add_child(b)
	return b

func action(title:String,fn:Callable,disabled:=false) -> void:
	primary=button(sheet,title,fn,disabled)
	primary.theme_type_variation="PrimaryAction"
	primary.alignment=HORIZONTAL_ALIGNMENT_CENTER
	primary.custom_minimum_size.y=50

func bar() -> HFlowContainer:
	var row:=HFlowContainer.new()
	body.add_child(row)
	return row

func _brief(job:Dictionary) -> void:
	if job.is_empty():
		line("Свободная вылазка",true,sheet)
		return
	line(post.orders.TITLES[job.kind],true,sheet).add_theme_font_size_override("font_size",25)
	line("Этаж "+job.number+"   /   "+job.title.get_slice(" · ",2),false,sheet)
	var detail:=str(job.title).split(" · ",false,3)
	if detail.size()>3: line(detail[3],false,sheet)
	line(post.orders.GUIDE[job.kind],false,sheet)
	if job.has("route_plan") and job.route_plan.count>0:
		line(job.route_plan.label,true,sheet)

func _help() -> void:
	show_help=not show_help
	refresh()

func _history() -> void:
	show_log=not show_log
	refresh()

func refresh() -> void:
	main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if page != "radio":
		main.anchor_left = 0.08
		main.anchor_right = 0.92
		main.anchor_top = 0.08
		main.anchor_bottom = 0.92
	frame.visible = page != "radio"
	radio_view.visible = page == "radio"
	if page == "radio":
		_radio_render()
		return
	radio_view.deactivate()
	primary=null
	for container in [body,sheet]:
		for child in container.get_children():
			if child is CanvasItem: child.hide()
			child.queue_free()
	if last_page!=page: list_scroll.scroll_vertical=0
	details_scroll.scroll_vertical=0
	last_page=page
	var team:Array=post.crew()
	var jobs=post.orders
	heading.text = PAGE_TITLES.get(page, "Пост")
	description.text = PAGE_DESCRIPTIONS.get(page, "")
	supplies.text = ""
	notice.text = post.notice
	notice.visible = page != "clean" and notice_page == page and not notice.text.is_empty() and jobs.grade == 0
	details_scroll.visible=page!="block"
	match page:
		"radio":
			if jobs.grade>0:
				line("ИТОГ ВЫЛАЗКИ",true)
				line(jobs.outcome)
				line(jobs.active.title,true,sheet)
				action("Передать рапорт",_report)
			else:
				for task in jobs.offers:
					var title:String=jobs.TITLES[task.kind]
					var row:=button(body,("!   " if task.priority>=80 else "")+title+"   ·   "+task.number+"\n"+task.title.get_slice(" · ",2),_select.bind(task))
					row.tooltip_text=task.title
					if task.id==jobs.active.get("id",""): row.theme_type_variation="ActiveChoice"
				_brief(jobs.active)
				action("Собрать отряд  →",open.bind("lift"))
				if post.sludge>0:
					var delay: String="Подвоз сорван" if post.deadline<=0 else "До срыва поставок · %d цикл."%post.deadline
					button(sheet,delay+"   /   Уборка",open.bind("clean"))
			button(sheet,"Скрыть условия" if show_help else "Оплата и правила службы",_help)
			if show_help:
				line("За наряд — талон и 2–6 патронов. За разведданные — 2 патрона один раз. Подвоз даёт топливо и детали или химию за задания, кроме обследования.",false,sheet)
				line("Цикл длится 3 минуты или до возвращения. При сирене укройтесь за гермодверью поста или в ГЗ-01 у лифта.",false,sheet)
			if not jobs.history.is_empty():
				button(sheet,"Скрыть историю" if show_log else "История рапортов",_history)
				if show_log:
					for record in jobs.history: line(record,false,sheet)
		"lift":
			line("Командир и до двух бойцов", true)
			for r in team:
				var busy: String = "уборка" if r in post.cleaning else ("верстак" if r.has_meta("armory_shift") else ("отдых" if not r.can_join_expedition() else ""))
				var entry := button(body, ("✓  " if r in post.dispatch else "") + r.data.resident_name + (" · " + busy if busy else ""), _toggle.bind(post.dispatch, r), not r.can_join_expedition() or (post.dispatch.size() >= 2 and r not in post.dispatch))
				if r in post.dispatch: entry.theme_type_variation = "ActiveChoice"
			if jobs.grade > 0:
				line("Сначала сдайте рапорт", true, sheet)
				action("К рапорту", open.bind("radio"))
				return
			_brief(jobs.active)
			if not jobs.active.is_empty():
				for dest in ExpeditionManager.get_floor_destinations():
					if dest.id != jobs.active.number: continue
					var shortfall := not EconomyManager.has_resources(dest.cost)
					var cost := EconomyManager.format_bundle(dest.cost)
					action("Выйти на этаж %s  ·  %s" % [dest.id, cost], _depart.bind(dest.id), shortfall)
					if shortfall: line("Не хватает топлива", true, sheet)
					break
			button(sheet, "Выбрать другой этаж" if primary else "Выбрать этаж", _launch)
		"clean":
			if post.sludge <= 0:
				line("Уборка не требуется", false, sheet)
			elif not post.cleaning.is_empty():
				for r in post.cleaning:
					if is_instance_valid(r): line(r.data.resident_name, false, body)
				var days := ceili(float(post.sludge) / float(post.cleaning.size()))
				line("До возвращения: %d дн." % days, true, sheet)
			else:
				for r in team:
					if not r.can_join_expedition(): continue
					var entry := button(body, ("✓  " if r in selected else "") + r.data.resident_name, _toggle.bind(selected, r))
					if r in selected: entry.theme_type_variation = "ActiveChoice"
				if not selected.is_empty():
					var days := ceili(float(post.sludge) / float(selected.size()))
					line("Отсутствие: %d дн." % days, true, sheet)
				else:
					line("Выберите людей", false, sheet)
				action("Отправить на уборку", _send, selected.is_empty())
		"people":
			for r in team:
				var entry := button(body,r.data.resident_name+" · "+_person_status(r),_person.bind(r))
				if r == selected_person: entry.theme_type_variation="ActiveChoice"
			if is_instance_valid(selected_person) and selected_person in team:
				line(selected_person.data.resident_name,true,sheet)
				line(selected_person.data.role_title+" · "+_person_status(selected_person),false,sheet)
				line("Усталость %d%%"%selected_person.fatigue,false,sheet)
				button(sheet,"В отряд",_prepare_person.bind(selected_person,"lift"),not selected_person.can_join_expedition() or selected_person in post.dispatch or post.dispatch.size()>=2)
				button(sheet,"На уборку",_prepare_person.bind(selected_person,"clean"),not selected_person.can_join_expedition() or post.sludge<=0 or not post.cleaning.is_empty())
			button(sheet,"Призвать бойца · 1 талон",_draft,post.credit<1 or team.size()+1>=post.beds)
			if post.beds<8: button(sheet,"Добавить 2 койки · 8 деталей",_expand)
			button(sheet,"Отдых на посту · 1 цикл",_rest)
			line("Восстанавливает силы. Минимальный запас — 2 топлива и 4 патрона.",false,sheet)
		"store":
			line("СНАБЖЕНИЕ",true)
			var available:bool=post.supply_open()
			line("Поставки открыты" if available else "Нужен чистый проход к жилому блоку")
			button(body,"8 патронов   ·   1 талон",_supply.bind("ammo"),post.credit<1 or not available)
			button(body,"3 топлива   ·   1 талон",_supply.bind("fuel"),post.credit<1 or not available)
		"block":
			line("ЖИЛЫЕ БЛОКИ" if post.guests.is_empty() else "Ждут заселения · %d"%post.guests.size(),true)
			for d in post.sites:
				for c in ExpeditionManager.get_floor_communities(d.floor_number):
					if c.attitude=="hostile" or c.status in ["ruined","abandoned","quarantine"]: continue
					body.add_child(HSeparator.new())
					line("%s · %s · доверие %d"%[d.floor_number,c.title,c.trust],true)
					line("Системы %d%% · пайки %d · детали %d · %s"%[c.systems,c.stock.food,c.stock.parts,"нет питания" if c.get("blackout",false) else c.last_report])
					if not c.route_open:
						line("Маршрут закрыт. Обмен и переселение приостановлены.")
						continue
					var row := bar()
					button(row,"Передать 2 пайка за 1 химию",_trade.bind(c))
					for guest in post.guests:
						button(row,"Поселить · "+guest.resident_name,_settle.bind(c,guest))

func _person_status(r: ResidentController) -> String:
	if r in post.cleaning: return "На уборке"
	if r in post.dispatch: return "В составе отряда"
	if not r.can_join_expedition(): return "Отдыхает"
	return "Свободен"

func _person(r: ResidentController) -> void:
	selected_person = r
	refresh()

func _prepare_person(r: ResidentController, destination: String) -> void:
	if not is_instance_valid(r) or not r.can_join_expedition(): return
	open(destination)
	if destination == "lift" and post.dispatch.size() < 2 and r not in post.dispatch:
		post.dispatch.append(r)
	elif destination == "clean" and r not in selected:
		selected.append(r)
	refresh()

func _toggle(list: Array,r: ResidentController) -> void:
	if r in list: list.erase(r)
	else: list.append(r)
	refresh()

func _depart(number:String) -> void:
	var roster:Array[ResidentData]=[]
	for r in post.dispatch:
		if not is_instance_valid(r) or not r.can_join_expedition():
			open("lift")
			return
		roster.append(r.data)
	close()
	if not ExpeditionManager.start_destination(number,roster,true,false):
		post.notice=feedback if fade>0 else "Выход недоступен"
		open("lift")

func _launch() -> void:
	var roster: Array[ResidentData] = []
	for r in post.dispatch:
		if is_instance_valid(r) and r.can_join_expedition(): roster.append(r.data)
	close()
	get_tree().get_first_node_in_group("expedition_overlay").open_elevator(roster,true,false,open.bind("lift"))

func _report() -> void:
	if radio_busy or post.orders.grade <= 0: return
	radio_busy = true
	var epoch := radio_epoch
	post.report()
	if post.orders.grade > 0:
		radio_busy = false
		refresh()
		return
	radio_view.transmit_stamp()
	await get_tree().create_timer(0.62, true).timeout
	if not is_instance_valid(main) or not main.visible or page != "radio" or epoch != radio_epoch: return
	radio_busy = false
	radio_mode = "journal"
	radio_message = post.notice
	radio_preview = ""
	_prune_seen()
	post.sync_radio(false)
	refresh()

func _send() -> void:
	post.send_cleaners(selected)
	selected.clear()
	refresh()

func _supply(key: String) -> void:
	post.requisition(key)
	notice_page = page
	refresh()

func _draft() -> void:
	post.credit -= 1
	post.recruit()
	notice_page = page
	refresh()

func _expand() -> void:
	if post.beds<8 and EconomyManager.try_spend({"parts":8}):
		post._bunk(3)
		post.beds+=2
		post.notice = "Вместимость поста увеличена."
	else: post.notice = "Не хватает деталей."
	notice_page = page
	refresh()

func _rest() -> void:
	close()
	post.cycle()

func _trade(c: Dictionary) -> void:
	if c.stock.meds<1: post.notice = "У соседей закончилась химия."
	elif EconomyManager.try_spend({"food":2}):
		c.stock.meds-=1
		c.stock.food+=2
		EconomyManager.add_resource("meds",1)
		ExpeditionManager.adjust_community_trust(c.id,1)
		post.notice = "Получена химия."
	else: post.notice = "Нужно два пайка."
	notice_page = page
	refresh()

func _settle(c: Dictionary,guest: ResidentData) -> void:
	post.settle(c,guest)
	notice_page = page
	refresh()

func _select(task: Dictionary) -> bool:
	post.orders.choose(post, task)
	if str(post.orders.active.get("id", "")) != str(task.id): return false
	post.notice = ""
	radio_message = ""
	show_help = false
	show_log = false
	refresh()
	return true
