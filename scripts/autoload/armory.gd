extends Node

const C := preload("res://scripts/combat/armory_catalog.gd")
var WARDEN: String:
	get: return "Командир" if GameManager.liquidator else "Управдом"
var catalog := C.catalog()
var guns := {}
var spares := {}
var issued := {}
var equipped := {}
var ammo := {}
var known := {}
var recovered := {}
var job := {}
var level := 1
var serial := 0
var notice := ""
var ui: CanvasLayer
var revision := 0

func _ready() -> void:
	GameManager.day_started.connect(advance)
	ExpeditionManager.expedition_started.connect(_enter)
	ensure(WARDEN)

func reset() -> void:
	if is_instance_valid(ui):
		if ui.visible: ui.close()
		ui.queue_free()
		ui = null
	if is_instance_valid(job.get("artisan")): job.artisan.remove_meta("armory_shift")
	notice = ""
	for data in [guns,spares,issued,equipped,ammo,known,recovered,job]: data.clear()
	level = 1
	serial = 0
	ensure(WARDEN)

func _id() -> int:
	serial += 1
	return serial

func make_part(key: String, artisan: String = "") -> Dictionary:
	var p: Dictionary = catalog[key].duplicate()
	p.id = _id()
	p.hp = 100
	if not artisan.is_empty():
		p.artisan = artisan
	return p

func defaults(family: String) -> Dictionary:
	var parts := {}
	for slot in C.SLOTS: parts[slot] = family+"_"+slot+"_0"
	return parts

func _assemble(family: String, pieces: Dictionary, title: String, maker: String) -> Dictionary:
	var gun := {"id":_id(),"title":title,"family":family,"parts":pieces,"maker":maker,"day":GameManager.current_day,"owners":[],"raids":0,"kills":0,"shots":0,"lost":"","heat":0.0,"jam":false,"hot":false,"wait":0.0,"used":0,"last_warning":"","starter":maker=="ЖЭК · выдача"}
	gun.stats = C.stats(gun)
	guns[gun.id] = gun
	revision += 1
	return gun

func ensure(owner: String) -> void:
	if issued.has(owner): return
	issued[owner] = true
	var pieces := {}
	for slot in C.SLOTS: pieces[slot] = make_part("powder_"+slot+"_0")
	var gun := _assemble("powder",pieces,"Самопал","ЖЭК · выдача")
	assign(gun.id,owner)

func owner_name(actor: PlayerController) -> String:
	return WARDEN if not actor.resident_data or actor.resident_data.is_warden else actor.resident_data.resident_name

func weapon(actor: PlayerController) -> Dictionary:
	return guns.get(equipped.get(owner_name(actor),0),{})

func assign(id: int, owner: String) -> bool:
	if not guns.has(id) or not guns[id].lost.is_empty() or job.get("gun")==id: return false
	var old = equipped.find_key(id)
	if old!=null: equipped.erase(old)
	if not owner.is_empty():
		issued[owner] = true
		equipped[owner] = id
		if owner not in guns[id].owners: guns[id].owners.append(owner)
	revision += 1
	return true

func station() -> ApartmentSlot:
	for slot: ApartmentSlot in get_tree().get_nodes_in_group("convertible_rooms"):
		if slot.built_type=="armory" and slot.room_is_safe(): return slot
	return null

func powered() -> bool:
	var slot := station()
	return slot!=null and slot.get_floor()!=null and slot.get_floor().get_system_value("power")>=50

func workers() -> Array[ResidentController]:
	var result: Array[ResidentController] = []
	for r in BaseEventManager.residents():
		if r.data and (r.data.field_skill in ["mechanic","electric"] or r.data.work_specialty=="workshop") and r.can_join_expedition():
			result.append(r)
	return result

func unlocked(family: String) -> bool:
	if level<int(C.FAMILIES[family][2]): return false
	match family:
		"gauss": return known.has("bp_coil") or known.has("bp_winch")
		"lab": return known.has("bp_file") or known.has("bp_lab")
		"anomaly": return known.size()>=3
	return true

func allowed(key: String) -> bool:
	if not catalog.has(key) or catalog[key].level>level: return false
	if C.SPECIAL.has(key): return known.has(key)
	var f: String = catalog[key].family
	return unlocked(f) or (level==1 and catalog[key].level==1)

func _fail(message: String) -> bool:
	notice = message
	return false

func quote(action: String, param: String="", gun_id := 0, plan: Dictionary={}) -> Dictionary:
	var price := 0
	var days := 1
	match action:
		"upgrade":
			price = 6+level*4
			days = 2 if level>2 else 1
		"research": price = 3
		"part": price = catalog[param].cost
		"repair": price = maxi(1,ceili((100-guns[gun_id].parts[param].hp)/17.0))
		"ammo": price = 2+int(C.FAMILIES[param][2])
		"assemble":
			price = 4
			for selection in plan.values():
				if selection is String: price += catalog[selection].cost
			days = int(C.FAMILIES[param][2])
	var cost := {"parts":mini(26,price),"fuel":maxi(1,ceili(price/6.0))}
	if price>26: cost.meds = ceili((price-26)/3.0)
	if action=="assemble" and param=="gauss": cost.ammo = 4
	return {"cost":cost,"days":days}

func order(action: String, param := "", gun_id := 0, plan: Dictionary={}, title := "") -> bool:
	if not job.is_empty(): return _fail("Верстак занят.")
	if gun_id and action!="repair": return _fail("Неверный заказ.")
	if ExpeditionManager.is_expedition_active or not powered(): return _fail("Нужны безопасная оружейная и питание не ниже 50%.")
	var team := workers()
	if team.is_empty(): return _fail("Нужен свободный механик, электрик или мастер.")
	if gun_id and (not guns.has(gun_id) or guns[gun_id].lost!=""): return _fail("Оружие недоступно.")
	var stock := BaseEventManager.request_stock
	var required := ""
	match action:
		"upgrade":
			if level>=5: return _fail("Достигнут предел.")
		"research":
			if not C.SPECIAL.has(param) or known.has(param) or stock.get(param,0)<1: return _fail("Нужен неизученный чертёж со склада.")
			required = param
		"part":
			if not allowed(param): return _fail("Нужны чертёж или уровень верстака.")
			if param=="bp_coil": required = "lift_cable"
		"repair":
			if not gun_id or not guns[gun_id].parts.has(param) or guns[gun_id].parts[param].hp>=100: return _fail("Ремонт не требуется.")
		"ammo":
			if not C.FAMILIES.has(param) or (param!="powder" and not unlocked(param)): return _fail("Недоступный тип.")
		"assemble":
			if not C.FAMILIES.has(param) or not unlocked(param): return _fail("Не освоена технология.")
			if plan.size()!=C.SLOTS.size(): return _fail("Не хватает узлов.")
			for slot in C.SLOTS:
				var choice = plan.get(slot)
				var p: Dictionary = spares.get(choice,{}) if choice is int else catalog.get(choice,{})
				if p.is_empty() or p.slot!=slot or not C.fits(param,p): return _fail("Несовместимый узел.")
				if choice is String:
					if not allowed(choice): return _fail("Нет допуска к производству узла.")
					if choice=="bp_coil": required = "lift_cable"
		_: return _fail("Неизвестный заказ.")
	if required!="" and stock.get(required,0)<1: return _fail("Требуется "+str(BaseEventManager.CATALOG.ITEMS[required]))
	var q := quote(action,param,gun_id,plan)
	if not EconomyManager.try_spend(q.cost): return _fail("Не хватает ресурсов. Нужно "+EconomyManager.format_bundle(q.cost))
	if required!="": stock[required] -= 1
	var artisan := team[0]
	job = {"action":action,"param":param,"gun":gun_id,"left":q.days,"artisan":artisan,"plan":plan.duplicate(),"title":title.strip_edges().left(30)}
	artisan.set_meta("armory_shift",true)
	notice = "Заказ принят. Мастер — "+artisan.data.resident_name
	if gun_id: assign_off(gun_id)
	return true

func assign_off(id: int) -> void:
	var user = equipped.find_key(id)
	if user!=null: equipped.erase(user)
	revision += 1

func advance(_day: int) -> void:
	if job.is_empty(): return
	if not powered():
		notice = "Работа остановлена. Проверьте электросеть."
		return
	if is_instance_valid(job.artisan) and (job.artisan.on_expedition or job.artisan.rest_requested or job.artisan.is_queued_for_deletion()):
		job.artisan.remove_meta("armory_shift")
		job.artisan = null
	if not is_instance_valid(job.artisan):
		var available := workers()
		if available.is_empty(): return
		job.artisan = available[0]
		job.artisan.set_meta("armory_shift",true)
	job.left -= 1
	if job.left>0: return
	var param: String = job.param
	match job.action:
		"upgrade": level += 1
		"research": known[param] = true
		"part":
			var part := make_part(param, job.artisan.data.resident_name)
			spares[part.id] = part
		"repair":
			var gun: Dictionary = guns[job.gun]
			gun.parts[param].hp = 100
			gun.parts[param].erase("field_repaired")
			gun.jam = false
			gun.stats = C.stats(gun)
		"ammo":
			var key: String = C.FAMILIES[param][10]
			if key=="ammo": EconomyManager.add_resource("ammo",8)
			else: ammo[key] = ammo.get(key,0)+12
			var alt := "heavy" if key=="ammo" else key+"_2"
			ammo[alt] = ammo.get(alt,0)+8
		"assemble":
			var pieces := {}
			for slot in C.SLOTS:
				var choice = job.plan[slot]
				if choice is int:
					pieces[slot] = spares[choice]
					spares.erase(choice)
				else: pieces[slot] = make_part(choice, job.artisan.data.resident_name)
			var title: String = job.title if job.title!="" else C.FAMILIES[param][1]
			var gun := _assemble(param,pieces,title,job.artisan.data.resident_name)
			var key: String = gun.stats.ammo
			if key!="ammo": ammo[key] = ammo.get(key,0)+gun.stats.capacity
	job.artisan.remove_meta("armory_shift")
	job = {}
	notice = "Оружейная завершила заказ."
	EconomyManager.status_message.emit(notice)
	revision += 1

func swap(id: int, part_id: int) -> bool:
	if not powered() or ExpeditionManager.is_expedition_active or not job.is_empty() or not guns.has(id) or not spares.has(part_id): return _fail("Нужен свободный верстак.")
	var gun: Dictionary = guns[id]
	var p: Dictionary = spares[part_id]
	if gun.lost!="" or p.level>level or not C.fits(gun.family,p): return _fail("Деталь не подходит.")
	if not EconomyManager.try_spend({"parts":1}): return _fail("Монтаж стоит одну деталь.")
	var old: Dictionary = gun.parts[p.slot]
	spares.erase(part_id)
	spares[old.id] = old
	gun.parts[p.slot] = p
	gun.stats = C.stats(gun)
	gun.starter = false
	gun.used = 0
	notice = "Установлена деталь №%d. Предыдущая возвращена на склад." % part_id
	revision += 1
	return true

func dismantle(id: int) -> bool:
	if not powered() or level<2 or not job.is_empty() or not guns.has(id) or guns[id].lost!="" or ExpeditionManager.is_expedition_active: return _fail("Разборка доступна со второго уровня.")
	assign_off(id)
	for p in guns[id].parts.values(): spares[p.id] = p
	guns.erase(id)
	notice = "Узлы с сохранённым износом на складе."
	return true


func ammo_name(key: String) -> String:
	return str(C.AMMO.get(key.trim_suffix("_2"),key))+(" М" if key.ends_with("_2") else "")

func reserve(key: String) -> int:
	return EconomyManager.get_amount("ammo") if key=="ammo" else int(ammo.get(key,0))

func ready_rounds(actor: PlayerController) -> int:
	var gun := weapon(actor)
	return 0 if gun.is_empty() else reserve(gun.stats.ammo)

func mobility(actor: PlayerController) -> float:
	var gun := weapon(actor)
	if gun.is_empty(): return 1.0
	return clampf(1.0-(gun.stats.mass-4.27)*0.09,0.76,1.0)

func tick(actor: PlayerController, dt: float) -> void:
	var gun := weapon(actor)
	if gun.is_empty(): return
	gun.wait = maxf(0,gun.wait-dt)
	gun.heat = maxf(0,gun.heat-gun.stats.cool*dt)
	if gun.heat<32: gun.hot = false

func warn(actor: PlayerController, gun: Dictionary, text: String) -> void:
	if gun.last_warning==text: return
	gun.last_warning = text
	EconomyManager.status_message.emit(owner_name(actor)+" · "+text)

func service(actor: PlayerController, patch: bool) -> void:
	var gun := weapon(actor)
	if gun.is_empty() or gun.wait>0: return
	if patch:
		var damaged: Dictionary = gun.parts.frame
		for part in gun.parts.values():
			if part.hp<damaged.hp: damaged = part
		if damaged.hp>=55:
			warn(actor,gun,"Полевой ремонт до 55% не нужен.")
			return
		if not ExpeditionManager.spend_field_resources({"parts":2}):
			warn(actor,gun,"Для полевого ремонта нужны две детали в рюкзаке.")
			return
		damaged.hp = mini(55,damaged.hp+30)
		damaged.field_repaired = true
		revision += 1
		gun.stats = C.stats(gun)
		gun.wait = 3.0
		gun.jam = false
		warn(actor,gun,"Полевой ремонт · "+damaged.title)
	elif gun.jam or gun.used>0:
		gun.wait = gun.stats.reload
		var ai:=actor.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai and not ai.is_leader: gun.wait*=1.28-ai.awareness.handling*0.4
		gun.jam = false
		gun.used = 0
		warn(actor,gun,"Перезаряжаю.")
	AudioManager.play_at("repair",actor.global_position,-10,9)

enum PrepareResult { ACCEPTED, NO_EQUIPMENT, SERVICE, HOT, ARCHIVE, BROKEN, JAMMED, EMPTY, RESOURCE }

func prepare(actor: PlayerController, ai: bool) -> bool:
	return prepare_result(actor,ai)==PrepareResult.ACCEPTED

func prepare_result(actor: PlayerController, ai: bool) -> PrepareResult:
	var gun := weapon(actor)
	if gun.is_empty(): return PrepareResult.NO_EQUIPMENT
	if gun.wait>0: return PrepareResult.SERVICE
	if gun.hot: return PrepareResult.HOT
	if actor.has_meta("archive_unarmed"): return PrepareResult.ARCHIVE
	var stats: Dictionary = gun.stats
	if stats.min_hp<=0:
		warn(actor,gun,"Поломка! [P] Полевой ремонт")
		if ai and ExpeditionManager.field_has_resources({"parts":2}): service(actor,true)
		return PrepareResult.BROKEN
	if gun.jam or gun.used>=stats.capacity:
		var jammed: bool = gun.jam
		if not jammed or ai: service(actor,false)
		return PrepareResult.JAMMED if jammed else PrepareResult.SERVICE
	if reserve(stats.ammo)<1:
		warn(actor,gun,"Закончились боеприпасы.")
		return PrepareResult.EMPTY
	if stats.min_hp<45 and GameManager.combat_rng.randf()<(45-stats.min_hp)*0.004:
		gun.jam = true
		warn(actor,gun,"Заклинило! [R] Устранить")
		return PrepareResult.JAMMED
	if stats.ammo=="ammo":
		if not EconomyManager.try_spend({"ammo":1}): return PrepareResult.RESOURCE
	else:
		ammo[stats.ammo] -= 1
	gun.shots += 1
	gun.used += 1
	gun.last_warning = ""
	if "bp_special" in stats.effects and gun.shots%4==0:
		if stats.ammo=="ammo": EconomyManager.add_resource("ammo",1)
		else: ammo[stats.ammo] += 1
	gun.heat = minf(100,gun.heat+stats.heat)
	if gun.heat>=100:
		gun.hot = true
		warn(actor,gun,"Перегрев!")
	var slot: String = C.SLOTS[(gun.shots*7)%C.SLOTS.size()]
	var part: Dictionary = gun.parts[slot]
	part.hp = maxi(0,part.hp-roundi((4-part.grade)*stats.wear))
	gun.stats = C.stats(gun)
	if gun.stats.min_hp<25: warn(actor,gun,"Сильный износ · "+part.title)
	actor.weapon_config.shot_damage = stats.damage
	actor.weapon_config.fire_range = stats.reach
	actor.weapon_config.fire_cooldown = stats.delay
	return PrepareResult.ACCEPTED

func _enter(_label: String) -> void:
	var sector := ExpeditionManager.active_sector
	if not is_instance_valid(sector): return
	var floor_id := ExpeditionManager.current_destination
	if floor_id=="": floor_id = sector.floor_display_name
	var memory := sector.floor_memory
	for key in memory.get("plans",{}):
		if not known.has(key) and BaseEventManager.request_stock.get(key,0)==0:
			_spawn(sector,sector.to_global(memory.plans[key]),{"kind":"request","id":key,"label":BaseEventManager.CATALOG.ITEMS[key]})
	for gun in guns.values():
		if gun.lost!="" and gun.lost==floor_id:
			_spawn(sector,sector.to_global(gun.location),gun_entry(gun))

func deploy(actor: PlayerController) -> void:
	ensure(owner_name(actor))
	var gun := weapon(actor)
	if not gun.is_empty(): gun.raids += 1

func _spawn(sector: ExpeditionSector, at: Vector3, data: Dictionary) -> void:
	var drop = load("res://scripts/interactables/backpack_drop.gd").new()
	drop.item = data
	sector.add_child(drop)
	drop.global_position = at+Vector3.UP*0.08
	if data.kind=="request":
		preload("res://scripts/expedition/interior_parts.gd").label(drop,Vector3.UP*0.65,"Чертёж",9)

func reward(boss: String, at: Vector3, alternate := false) -> String:
	var sector := ExpeditionManager.active_sector
	if not sector or not C.PLANS.has(boss): return ""
	var memory := sector.floor_memory
	var won: Dictionary = memory.get_or_add("armory_victories",{})
	if won.has(boss): return ""
	var choices: Array = C.PLANS[boss].duplicate()
	if alternate: choices.reverse()
	for key in choices:
		if known.has(key) or BaseEventManager.request_stock.get(key,0)>0 or BaseEventManager.carried_items.get(key,0)>0: continue
		won[boss] = key
		memory.get_or_add("plans",{})[key] = sector.to_local(at)
		_spawn(sector,at,{"kind":"request","id":key,"label":BaseEventManager.CATALOG.ITEMS[key]})
		EconomyManager.status_message.emit("На полу чертёж «"+C.SPECIAL[key][0]+"». Заберите его в блок.")
		return key
	return ""

func gun_entry(gun: Dictionary) -> Dictionary:
	return {"kind":"weapon","id":str(gun.id),"label":"№%d · %s"%[gun.id,gun.title],"cells":ceili(gun.stats.mass),"short":"ОРУЖ"}

func lose(actor: PlayerController) -> void:
	var sector := ExpeditionManager.active_sector
	var gun := weapon(actor)
	if not sector or gun.is_empty(): return
	gun.lost = ExpeditionManager.current_destination
	if gun.lost=="": gun.lost = sector.floor_display_name
	gun.location = sector.to_local(actor.global_position)
	assign_off(gun.id)
	_spawn(sector,actor.global_position,gun_entry(gun))

func recover(id: int) -> bool:
	if not guns.has(id) or recovered.has(id) or guns[id].lost=="": return false
	var entry := gun_entry(guns[id])
	if not ExpeditionManager.can_take_cargo({},"","",entry.cells): return false
	recovered[id] = entry
	ExpeditionManager.cargo_changed.emit()
	return true

func recovery_weight() -> int:
	var n := 0
	for entry in recovered.values(): n += entry.cells
	return n

func finish(deliver: bool) -> void:
	if deliver:
		for id in recovered: guns[id].lost = ""
		var sector := ExpeditionManager.active_sector
		if sector:
			var plans: Dictionary = sector.floor_memory.get("plans",{})
			for key in BaseEventManager.carried_items: plans.erase(key)
	recovered.clear()

func open_bench() -> void:
	if ExpeditionManager.is_expedition_active or not station(): return
	if not is_instance_valid(ui):
		ui = load("res://scripts/ui/armory_overlay.gd").new()
		add_child(ui)
	ui.open()

