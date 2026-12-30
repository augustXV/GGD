extends CanvasLayer

var post
var body: VBoxContainer
var main: ColorRect
var status := Label.new()
var page := "radio"
var selected: Array[ResidentController] = []
var feedback := ""
var fade := 0.0

func _ready() -> void:
	layer = 12
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(status)
	status.position = Vector2(18,42)
	status.modulate = Color("ffdc9b")
	EconomyManager.status_message.connect(_message)
	main = ColorRect.new()
	main.color = Color("0d1716f9")
	add_child(main)
	main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var scroll := ScrollContainer.new()
	main.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE,26)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	main.hide()

func _message(value: String) -> void:
	feedback = value
	fade = 5

func _process(dt: float) -> void:
	if not is_instance_valid(post): return
	if ExpeditionManager.is_expedition_active: post.check_patrol()
	fade -= dt
	status.visible = not main.visible and not GameManager.is_game_over
	var alert := GameManager.current_phase!=GameManager.Phase.DAY
	status.text = "ЗВЕНО  /  %s   ·   цикл %d   ·   %s"%[GameManager.current_floor_id,GameManager.current_day,GameManager.get_phase_name()]
	if alert:
		status.text += "  %d с   ·   %s"%[ceili(GameManager.seconds_left),"В укрытие ГЗ-01 у лифта!" if ExpeditionManager.is_expedition_active else "За гермодверь поста!"]
	elif not ExpeditionManager.is_expedition_active: status.text += "   [J] Журнал"
	elif post.orders.field!=null:
		status.text += "   "+post.orders.TITLES[post.orders.active.kind]+" · "+("к лифту" if post.surveyed or post.inspected else post.orders.field.hint)
	if fade>0: status.text += "\n"+feedback.left(85)

func _input(e: InputEvent) -> void:
	if not e is InputEventKey or not e.pressed or e.echo: return
	if main.visible and e.physical_keycode in [KEY_ESCAPE,KEY_J]:
		close()
	elif e.physical_keycode==KEY_J and not get_tree().paused and not ExpeditionManager.is_expedition_active and not DialogueManager.is_dialogue_active and not GameManager.is_game_over:
		open()
	else: return
	get_viewport().set_input_as_handled()

func open(tab := "radio") -> void:
	if GameManager.current_phase!=GameManager.Phase.DAY: return
	if tab=="radio": post.orders.refresh(post)
	page = tab
	selected.clear()
	main.show()
	get_tree().paused = true
	refresh()

func close() -> void:
	main.hide()
	get_tree().paused = false

func line(value: String,accent := false) -> void:
	var label := Label.new()
	label.text = value
	label.modulate = Color("e8c58c" if accent else "c7d1c6")
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(label)

func button(parent: Control,title: String,fn: Callable,disabled := false) -> void:
	var b := Button.new()
	b.text = title
	b.disabled = disabled
	b.pressed.connect(fn)
	parent.add_child(b)

func bar() -> HFlowContainer:
	var row := HFlowContainer.new()
	body.add_child(row)
	return row

func refresh() -> void:
	for c in body.get_children():
		body.remove_child(c)
		c.queue_free()
	var team: Array = post.crew()
	line("ЛИКВИДАЦИЯ   /   ПОСТ №%s     ·     ЦИКЛ %d     ·     МЕСТА %d/%d     ·     ТАЛОНЫ %d"%[GameManager.current_floor_id,GameManager.current_day,team.size()+1,post.beds,post.credit],true)
	line(EconomyManager.format_bundle(EconomyManager.get_all()))
	var nav := bar()
	for tab in [["radio","Наряды"],["lift","Выход"],["clean","Уборка"],["store","Пост"],["block","Соседи"]]:
		button(nav,("• " if page==tab[0] else "")+tab[1],open.bind(tab[0]))
	button(nav,"Закрыть  [Esc]",close)
	line(post.notice,true)
	match page:
		"radio":
			var jobs=post.orders
			if not jobs.active.is_empty():
				line("В РАБОТЕ  /  "+jobs.active.title,true)
				line(jobs.GUIDE[jobs.active.kind])
				if jobs.grade>0:
					line(jobs.outcome+" · "+["","Разведданные","Выполнено","С поощрением"][jobs.grade])
					button(body,"Передать рапорт",_report)
				else:
					button(body,"Подготовить выход",open.bind("lift"))
			line("Разведданные · 3 патрона один раз. Выполнение · талон, 3 детали, топливо, химия и 3–6 патронов.")
			line("СЛИЗЬ  /  Этаж %s   ·   осталось %d   ·   до срыва снабжения %d цикл."%[post.dirty_floor,post.sludge,maxi(0,post.deadline)],true)
			button(body,"Распределить призывников",open.bind("clean"))
			line("Цикл проходит за 3 минуты или после выхода. Сирена возможна и на вылазке. Укрытие на посту — за гермодверью. В секторе ищите ГЗ-01.")
			line("Закройте журнал, чтобы осмотреть пост. У выхода откройте гермодверь пробелом. Клавиша J возвращает к журналу.")
			if jobs.grade==0:
				line("СВОДКА УЧАСТКА  /  Выберите наряд",true)
				for task in jobs.offers:
					if task.id!=jobs.active.get("id",""):
						button(body,("• " if task.priority>=80 else "")+task.title,_select.bind(task))
			for record in jobs.history: line(record)
		"lift","clean":
			var raid := page=="lift"
			var list: Array = post.dispatch if raid else selected
			line("Командир выходит с 0–2 бойцами. Отмеченные идут с вами." if raid else "Один боец убирает один участок за цикл. Выбывает из состава до завершения. Просрочка лишает пост поставок и снижает доверие соседей.",true)
			if not raid: line("Этаж %s · осталось %d   /   занято %d чел."%[post.dirty_floor,post.sludge,post.cleaning.size()])
			for r in team:
				var busy: String = "уборка" if r in post.cleaning else ("верстак" if r.has_meta("armory_shift") else ("отдых" if not r.can_join_expedition() else "доступен"))
				button(body,"%s %s   /   %s   ·   усталость %d%%   ·   %s"%["[✓]" if r in list else "[  ]",r.data.resident_name,r.data.role_title,r.fatigue,busy],_toggle.bind(list,r),not r.can_join_expedition() or (raid and list.size()>=2 and r not in list))
			if raid:
				line("Наряд · "+post.orders.active.get("title","Свободная вылазка"))
				button(body,"Выбрать этаж и выйти",_launch)
			else:
				button(body,"Отправить на уборку",_send,selected.is_empty() or not post.cleaning.is_empty() or post.sludge<=0)
		"store":
			line("Три двухъярусные койки. Четвёртую можно поставить у дальней стены. Пополнение приходит из казармы. Служба пожизненная.",true)
			button(body,"Запросить призывника · 1 талон",_draft,post.credit<1 or team.size()+1>=post.beds)
			button(body,"Добавить две койки · 8 деталей",_expand,post.beds>=8)
			button(body,"Переждать цикл на посту",_rest)
			line("На посту бойцы восстанавливают силы. За цикл поступает топливо и 3 патрона, если подвоз открыт. При сирене оставайтесь внутри.")
			for r in team: line("%s · %s · вылазок %d"%[r.data.resident_name,r.data.role_title,Armory.guns.get(Armory.equipped.get(r.data.resident_name,0),{}).get("raids",0)])
		"block":
			line("Связь с жилыми блоками. Эвакуированные ждут размещения — %d"%post.guests.size(),true)
			for d in post.sites:
				for c in ExpeditionManager.get_floor_communities(d.floor_number):
					if c.attitude=="hostile" or c.status in ["ruined","abandoned","quarantine"]: continue
					line("%s · %s · доверие %d"%[d.floor_number,c.title,c.trust])
					line("Системы %d%% · пайки %d · детали %d · %s"%[c.systems,c.stock.food,c.stock.parts,"нет питания" if c.get("blackout",false) else c.last_report])
					if not c.route_open:
						line("Маршрут закрыт. Обмен и переселение приостановлены.")
						continue
					var row := bar()
					button(row,"Передать 2 пайка за 1 химию",_trade.bind(c))
					for guest in post.guests:
						button(row,"Поселить · "+guest.resident_name,_settle.bind(c,guest))

func _toggle(list: Array,r: ResidentController) -> void:
	if r in list: list.erase(r)
	else: list.append(r)
	refresh()

func _launch() -> void:
	var roster: Array[ResidentData] = []
	for r in post.dispatch:
		if is_instance_valid(r) and r.can_join_expedition(): roster.append(r.data)
	close()
	get_tree().get_first_node_in_group("expedition_overlay").open_elevator(roster,true,false)

func _report() -> void:
	post.report()
	refresh()

func _send() -> void:
	post.send_cleaners(selected)
	selected.clear()
	refresh()

func _draft() -> void:
	post.credit -= 1
	post.recruit()
	refresh()

func _expand() -> void:
	if post.beds<8 and EconomyManager.try_spend({"parts":8}):
		post._bunk(3)
		post.beds+=2
		post.notice = "Вместимость поста увеличена."
	else: post.notice = "Не хватает деталей."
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
	refresh()

func _settle(c: Dictionary,guest: ResidentData) -> void:
	post.settle(c,guest)
	refresh()

func _select(task: Dictionary) -> void:
	post.orders.choose(post,task)
	post.notice="Назначен наряд · "+task.title
	refresh()
