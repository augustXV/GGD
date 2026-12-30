extends Node3D

const P := preload("res://scripts/expedition/interior_parts.gd")
const POST := preload("res://scripts/expedition/archive_post.gd")
const Fighter := preload("res://scripts/expedition/bath_fighter.gd")
const Art := preload("res://scripts/expedition/bath_art.gd")
const DEMID := "demid_intro"
var sector: ExpeditionSector
var memory: Dictionary
var fighters: Array[Fighter] = []
var vasek: Fighter
var tolik: Fighter
var panic: Fighter
var feud := false
var hostile := false
var inside := false
var distrust := Vector2i.ZERO
var provocations := 0
var next_taunt := 0.0
var posts := {}
var return_point: Vector3
var said := false
var mercy := false
var surrendered := false
var speech: Label3D
var speech_time := 0.0

func install(site: ExpeditionSector, entry: ModularRoom) -> void:
	sector = site
	memory = site.floor_memory
	name = "BetonBath"
	var east := 0.0
	for room in site.room_bounds:
		east = maxf(east,site.room_bounds[room].end.x-site.nav_region.global_position.x)
	position = Vector3(east+54,0,0)
	site.nav_region.add_child(self)
	Art.build(self)
	post(entry,"enter",Vector3(-12,0,-5.5),"Вход · [SPACE]","custom_console")
	return_point = entry.to_global(Vector3(-9,0.1,-5.5))
	var sign := P.label(entry,Vector3(-12,2.9,-5.5),"МАРОЧНЫЕ · КУПАЛЬНЯ",27)
	sign.modulate = Color("ffd470")
	sign.pixel_size = 0.014
	var start := Vector3(-4.9,0.035,-0.62)
	var end := Vector3(-11.3,0.035,-5.0)
	var along := (end-start).normalized()
	for i in 6:
		var p := start.lerp(end,i/6.0)
		var stripe := P.part(entry,p,Vector3(0.32,0.018,0.92),Color("d99838"))
		stripe.rotation.y = atan2(along.x,along.z)
	post(self,"exit",Vector3(0,0,40),"К лифту","custom_console")
	post(self,"pay",Vector3(-2,0,24),"Проход · 2 пайка","bunker_crate")
	post(self,"fight",Vector3(2,0,24),"Отказать Марочным","bunker_pipe")
	post(self,"cage",Vector3(-20,0,17),"Загон · замок","bunker_ammo_can")
	post(self,"cache",Vector3(17,0,-11),"Тайник Толика","bunker_toolbox")
	post(self,"loot",Vector3(0,0,-15),"Награбленное","bunker_crate")
	speech = P.label(self,Vector3.UP*4,"",45)
	speech.pixel_size = 0.013
	speech.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	speech.width = 580
	if memory.get("bath_free",false):
		open_cage()
	if not memory.get("bath_end",false):
		vasek = spawn("vasek",Vector3(-5,0,8))
		tolik = spawn("tolik",Vector3(-3,0,6.7))
		for x in [-5,0,6]:
			spawn("grunt",Vector3(x,0,10 if x==-5 else 13))

func spawn(role: String, at: Vector3) -> Fighter:
	var f := Fighter.new()
	f.setup(self,role,at)
	fighters.append(f)
	return f

func post(parent: Node3D, code: String, at: Vector3, title: String, model: String) -> void:
	var obj := POST.new()
	obj.hall = self
	obj.code = code
	obj.name = "Bath_"+code
	obj.position = at
	parent.add_child(obj)
	P.collision(obj,Vector3(1.2,1.1,0.9)).position.y = 0.55
	Art.PROP.mount(obj,model,Vector3.UP*0.6,Vector3(1.15,1.2,0.85))
	P.label(obj,Vector3.UP*1.85,title,14)
	posts[code] = obj

func say(line: String) -> void:
	speech.text = line
	speech_time = 4
	EconomyManager.status_message.emit(line)

func prompt(code: String) -> String:
	match code:
		"enter": return "[Space] Войти в Купальню Бетонворота"
		"exit": return "[Space] Вернуться на этаж"
		"cage": return "Загон пуст" if memory.get("bath_free",false) else "[Space] Выпустить пленных"
		"cache": return "Пусто" if memory.get("bath_cache",false) else "[Space] Осмотреть тайник Толика"
		"loot":
			if not memory.get("bath_end",false): return "Марочные сторожат добычу"
			return "Пусто" if memory.get("bath_loot",false) else "[Space] Забрать пайки, патроны, сигареты и отвес"
	if memory.get("bath_end",false): return "Марочных здесь больше нет"
	if mercy: return "[Space] Принять сдачу выжившего"
	if hostile: return "Марочные нападают"
	if code=="pay": return "Проход оплачен" if memory.get("bath_paid",false) else "[Space] Отдать 2 пайка за проход"
	return "[Space] Отказать и вступить в бой"

func transfer(entering: bool) -> void:
	var team := ExpeditionManager.squad_manager
	var leader := team.get_active_leader()
	var party: Array[Node3D] = []
	party.append_array(team.members)
	for child in sector.get_children():
		if child is ResidentController and child.get_meta("recruit_accepted",false):
			party.append(child)
	for actor in party:
		if actor.global_position.distance_to(leader.global_position)>7:
			say("Соберите отряд и сопровождаемых у прохода.")
			return
	inside = entering
	var dest := to_global(Vector3(0,0.1,36)) if inside else return_point
	for i in party.size():
		var actor: Node3D = party[i]
		actor.global_position = dest+Vector3.RIGHT*(i%3)*1.3+Vector3.BACK*floori(i/3.0)*1.5
		actor.set("velocity",Vector3.ZERO)
		var ai := actor.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai and not ai.is_downed:
			ai.set_command(SquadMateAI.Command.FOLLOW)
	team.evac_point = to_global(Vector3(0,0,38)) if inside else sector.get_exit_position()
	sector.current_room_title = "Купальня Бетонворота" if inside else "Бетонворот · лифт"
	ExpeditionManager.cargo_changed.emit()
	AudioManager.play_sfx("lift_arrival",-7)
	if entering:
		say("Слева за решёткой люди. За чашей скрипит арматура.")
	else:
		speech.text = ""

func operate(code: String, actor: Node3D) -> void:
	if ExpeditionManager.active_sector!=sector:
		return
	if code=="enter" and not inside:
		transfer(true)
		return
	if not inside:
		return
	match code:
		"exit": transfer(false)
		"pay","fight":
			if mercy:
				surrender()
			elif not hostile and not memory.get("bath_end",false):
				if code=="fight":
					start_fight()
				elif not memory.get("bath_paid",false):
					if EconomyManager.try_spend({"food":2}):
						memory.bath_paid = true
						say("Васёк: «Проходи. К клетке только не лезь».")
					else:
						say("Не хватает двух пайков.")
		"cage":
			if not memory.get("bath_free",false):
				memory.bath_free = true
				open_cage()
				start_fight()
				say("Замок сорван. Пленные уходят через технический проход.")
		"cache":
			if not memory.get("bath_cache",false):
				memory.bath_cache = true
				ExpeditionManager.collect_supplies({"ammo":3})
				say("Три патрона и клочок бумаги. «Техпроход. Не показывать Ваське».")
		"loot":
			if memory.get("bath_end",false) and not memory.get("bath_loot",false):
				if not ExpeditionManager.can_take_cargo({"food":2},"","",2):
					say("Освободите четыре места в рюкзаке.")
					return
				ExpeditionManager.collect_supplies({"food":2,"ammo":6})
				BaseEventManager.collect_item("betonvorot_plumb")
				BaseEventManager.collect_item("bath_smokes")
				memory.bath_loot = true
				say("Отвес Демида, два пайка, сигареты и шесть патронов.")
	if posts.has(code):
		posts[code]._notify_prompt_updated()

func open_cage() -> void:
	posts.cage.hide()
	posts.cage.collision_layer = 0
	for child in get_children():
		if child.is_in_group("bath_captives"):
			child.queue_free()

func is_downed(actor: Node3D) -> bool:
	var ai := actor.get_node_or_null("SquadMateAI") as SquadMateAI
	return ai!=null and ai.is_downed

func has_guards() -> bool:
	for f in fighters:
		if f.role=="grunt" and f.hp>0:
			return true
	return false

func demid_present() -> bool:
	for member in ExpeditionManager.squad_manager.members:
		if member.resident_data and member.resident_data.default_dialogue_id==DEMID and not is_downed(member) and member.global_position.distance_to(global_position)<44:
			return true
	for child in sector.get_children():
		if child is ResidentController and child.get_meta("recruit_accepted",false) and child.data.default_dialogue_id==DEMID and child.global_position.distance_to(global_position)<44:
			return true
	return false

func start_fight() -> void:
	if hostile or memory.get("bath_end",false):
		return
	hostile = true
	for f in fighters:
		f.engage()
	say("Васёк: «А ну, вперёд, замесники! Толян, прикрой!»")

func provoke() -> void:
	if not demid_present() or next_taunt>0 or provocations>=4 or feud or panic or not hostile:
		return
	var lines := [
		"Демид: «Сырьё некондиционное». Толик: «Вась, ты ж сказал, его замуровали!»",
		"Демид: «Ты ему про техпроход-то рассказал, Толян?»",
		"Демид: «Он меня тогда выпустил. Думаешь, тебя спасать побежит?»",
		"Демид: «Толян, ты сказал, что Васёк сам велел меня выпустить».",
	]
	say(lines[provocations])
	distrust += [Vector2i(15,25),Vector2i(30,10),Vector2i(30,10),Vector2i(25,15)][provocations]
	provocations += 1
	next_taunt = 8
	check_feud()

func hit(source: Fighter, victim: Object, amount: int) -> void:
	if victim is PlayerController:
		if not is_downed(victim):
			victim.take_damage(amount)
	elif victim is Fighter and victim.hp>0 and source!=victim:
		if not feud and not panic and ((source==tolik and victim==vasek) or (source==vasek and victim==tolik)):
			if victim==vasek:
				distrust += Vector2i(25,5)
				say("Васёк: «Ты в кого палишь, гнида?!»")
			else:
				distrust += Vector2i(5,35)
				say("Толик: «Вась, ты меня прибить решил?!»")
			check_feud()
		victim.receive(amount,source)

func check_feud() -> void:
	if maxi(distrust.x,distrust.y)<100 or feud or panic:
		return
	feud = true
	for boss in [vasek,tolik]:
		boss.windup = 0
		boss.executing = null
		boss.path_delay = 0
		boss.rig.impact = 0
	var first := vasek if distrust.x>=100 else tolik
	first.delay = 0
	if first==tolik:
		tolik.shells = 2
		vasek.delay = 1.7
	else:
		tolik.delay = 1.7
	say("Васёк: «Так это ты меня сдал, Толян?!»" if first==vasek else "Толик: «Я тебе в спину раньше успею, Вась!»")

func fallen(f: Fighter) -> void:
	if f.role=="grunt":
		return
	if vasek.hp<=0 and tolik.hp<=0:
		finish()
		return
	panic = tolik if f==vasek else vasek
	panic.windup = 0
	panic.rig.impact = 0
	panic.shield = false
	panic.path_delay = 0
	mercy = feud
	if mercy:
		for fighter in fighters:
			if fighter.is_in_group("enemies"):
				fighter.remove_from_group("enemies")
		for code in ["pay","fight"]:
			posts[code]._notify_prompt_updated()
		say("«Не бей! Всё отдам!» Примите сдачу у входной стойки или добейте выжившего.")
	else:
		say("Толик: «Васька завалили! Это всё он придумал!»" if panic==tolik else "Васёк: «Толян?! Я один не буду!»")

func surrender() -> void:
	if not mercy or not panic:
		return
	surrendered = true
	panic.hide()
	panic.collision_layer = 0
	finish()

func finish() -> void:
	mercy = false
	Armory.reward("vasek",posts.loot.global_position+Vector3(-1,0,1),feud or surrendered)
	Armory.reward("tolik",posts.loot.global_position+Vector3(1,0,1),feud or surrendered)
	memory.bath_end = "surrender" if surrendered else ("feud" if feud else "combat")
	for f in fighters:
		if f.is_in_group("enemies"):
			f.remove_from_group("enemies")
		if f.hp>0:
			f.hide()
			f.collision_layer = 0
	posts.loot._notify_prompt_updated()
	say("Демид: «Даже пропорции, суки, не соблюдали»." if demid_present() else "В Купальне тихо. За чашей остался награбленный скарб.")

func choose(f: Fighter) -> Node3D:
	if feud and not panic and f.role!="grunt":
		return tolik if f==vasek else vasek
	var best := INF
	var choice: PlayerController
	for actor in ExpeditionManager.squad_manager.members:
		var ai := actor.get_node("SquadMateAI") as SquadMateAI
		if ai.is_downed and (f!=vasek or ai.being_carried_by):
			continue
		var score := actor.global_position.distance_to(f.global_position)
		if ai.is_downed:
			score -= 40
		if f==tolik and (actor.is_carrying_heavy or ai.current_command==SquadMateAI.Command.INTERACT):
			score -= 8
		if score<best:
			choice = actor
			best = score
	return choice

func _physics_process(dt: float) -> void:
	if not inside or GameManager.is_game_over or DialogueManager.is_dialogue_active:
		return
	var team := ExpeditionManager.squad_manager
	if not team or not is_instance_valid(team.get_active_leader()):
		return
	var player := team.get_active_leader()
	speech.global_position = player.global_position+Vector3.UP*3.6
	speech_time -= dt
	if speech_time<=0:
		speech.text = ""
	if memory.get("bath_end",false):
		return
	if not said and to_local(player.global_position).z<31:
		said = true
		say("Толик: «Чистенькие припёрлись! Два пайка за проход. Вон, на ящик!»")
	if not hostile and not memory.get("bath_paid",false):
		for member in team.members:
			if to_local(member.global_position).z<19:
				start_fight()
	if not hostile or mercy:
		return
	next_taunt = maxf(0,next_taunt-dt)
	provoke()
	for f in fighters:
		if f.hp>0:
			f.step(dt,choose(f))
			if mercy or memory.get("bath_end",false):
				break

