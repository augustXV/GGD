extends Node3D

const ART := preload("res://scripts/expedition/archive_art.gd")
const P := preload("res://scripts/expedition/interior_parts.gd")
const POST := preload("res://scripts/expedition/archive_post.gd")
const TITLE := "ВрИО пом.зам.зав.спец. нематериального поощрения и бумажного довольствия ЖЭК-0 Поверьев В.В."
const CASES := preload("res://data/poveryev_cases.json")
const REWARD := ["archive_sun","archive_books","archive_parcel"]
enum Phase { IDLE, READING, WARNING, DEFEATED }
var phase := Phase.IDLE
var sector: ExpeditionSector
var memory: Dictionary
var posts := {}
const Worker := preload("res://scripts/expedition/zavhoznik.gd")
var workers: Array[Worker] = []
const Supplies := preload("res://scripts/expedition/field_supplies.gd")
var stored: Array[PhysicsBody3D] = []
var stacked := 0
var reporter: Worker
var offender: PlayerController
var alarm_time := 0.0
var rallied := false
var attacked := false
var rally_delay := 0.0
var escape_delay := 0.0
var escape_dir := Vector3.ZERO
var furniture: HeavyCargo
var lift_time := 0.0
var job_delay := 0.0
var torso: Node3D
var speech: Label3D
var warning: MeshInstance3D
var clock := 0.0
var line := 0
var reading := PackedStringArray()
var voice := ""
var next_line := 0.0
var fall: Node3D
var pacified := 0.0
var inside := false
var opened := false
var has_file := false
var forms := 0
var offering := false
var deposited: Array[PlayerController] = []
var bait: Node3D
var prepared := false
var target := Vector3.ZERO
var start_point: Vector3
var stamp: Node3D

func install(site: ExpeditionSector, entry: ModularRoom) -> void:
	sector = site
	memory = site.floor_memory
	name = "Archive"
	var west := 0.0
	for room in site.room_bounds:
		west = minf(west,site.room_bounds[room].position.x-site.nav_region.global_position.x)
	position = Vector3(west-51,0,0)
	site.nav_region.add_child(self)
	var gate := _post(entry,"enter",Vector3(-18.8,0,11),"АРХИВ ЖЭК-0 · Поверьев В.В.","custom_console")
	P.label(entry,Vector3(-14,2.3,4.5),"ЖЭК-0 · Архив ↙",11)
	start_point = gate.global_position + Vector3(2,0.15,0)
	ART.hall(self)
	torso = ART.office(self)
	stamp = torso.get_node("StampArm")
	speech = P.label(self,Vector3(0,4,0),"…Дело № 418-Б…",24)
	speech.pixel_size = 0.012
	speech.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	speech.width = 580
	preload("res://scripts/visual/enemy_nameplate.gd").mount(self, "Поверьев", 4.8)
	if DisplayServer.get_name() != "headless" and OS.get_name() == "Windows":
		var voices := DisplayServer.tts_get_voices_for_language("ru")
		if not voices.is_empty():
			voice = voices[0]
	for sentence: String in CASES.data:
		var chunk := ""
		for word in sentence.split(" "):
			if chunk.length()+word.length()>58:
				reading.append(chunk.strip_edges())
				chunk = ""
			chunk += word+" "
		reading.append(chunk.strip_edges())
	reading.append("Этаж минус четвёртый… за недоимку…")
	_post(self,"back",Vector3(0,0,40),"К подъёмнику","custom_console")
	_post(self,"escape",Vector3(0,0,-40),"АВАРИЙНЫЙ ШЛЮЗ","custom_console")
	_post(self,"safe",Vector3(0,0,-5),"Стальная плита","bunker_locker")
	_post(self,"file",Vector3(-6,0,15),"Кадры · П–Р","bunker_cabinet")
	_post(self,"forms",Vector3(6,0,21),"Почётные грамоты","bunker_carton")
	_post(self,"nest",Vector3(5,0,5),"Учётная куча","bunker_crate")
	_post(self,"note",Vector3(-3,0,32),"Журнал дежурного","bunker_papers")
	_post(self,"boss",Vector3.ZERO,"Поверьев В.В.","",Vector3(3.8,2.7,3.2),105)
	for i in 3:
		var at: Vector3 = [Vector3(0,0,2.8),Vector3(3.45,0,0.5),Vector3(-3.45,0,0.5)][i]
		var shield := _post(self,"shield"+str(i),at,"Картотека","bunker_locker",Vector3(3.8,1.85,0.85),60)
		if i:
			shield.rotation.y = PI/2
	for i in 2:
		var worker := Worker.new()
		add_child(worker)
		worker.position = Vector3(5-i*1.3,0,7+i*2)
		workers.append(worker)
		Supplies.place(self,Vector3(-3+i*6,0,17+i*4),["parts","food"][i],"archive_floor_"+str(i),memory)
	preload("res://scripts/expedition/household_item.gd").make(self,"desk",Vector3(0,0,16),"archive/desk",memory,2)
	warning = P.part(self,Vector3.ZERO,Vector3(4.8,0.035,4.8),Color("be5223"))
	warning.hide()
	fall = Node3D.new()
	add_child(fall)
	for i in 6:
		P.part(fall,Vector3(0,i*0.22,0),Vector3(2.9,0.2,2.1),P.IVORY if i%2 else P.WOOD).rotation.y = 0.16*i
	for side in [-1,1]:
		P.part(fall,Vector3(side,3,0),Vector3(0.055,6,0.055),P.DARK)
	fall.hide()
	P.label(self,Vector3(0,2,-33),"ШЛЮЗ ↑",15)
	if memory.has("archive_end"):
		phase = Phase.DEFEATED
		_retire(false)

func _post(parent: Node3D, code: String, at: Vector3, title: String, model: String, size := Vector3(1.5,1.45,1.1), hp := 0) -> POST:
	var post := POST.new()
	post.hall = self
	post.code = code
	post.hp = hp
	post.display_name = title
	post.name = "Archive_" + code
	post.position = at
	parent.add_child(post)
	posts[code] = post
	P.collision(post,size).position.y = size.y*0.5
	if not model.is_empty():
		var visual_size := size if code != "note" else Vector3(1.25,0.12,0.8)
		ART.PROP.mount(post,model,Vector3.UP*visual_size.y/2,visual_size)
		P.label(post,Vector3.UP*(size.y+0.28),title,16)
	return post

func prompt(code: String) -> String:
	if phase == Phase.DEFEATED and code not in ["enter","escape","back","safe"]:
		return "Дело закрыто"
	match code:
		"enter": return "[Space] Архив ЖЭК-0 · войти всем отрядом"
		"back": return "[Space] Отступить к лифту"
		"escape": return "[Space] Вывести отряд" if prepared else "[Space] Сорвать пломбу шлюза"
		"safe": return "Глухая стальная плита" if phase != Phase.DEFEATED else ("Сейф пуст" if memory.has("archive_safe") else "[Space] Взять содержимое сейфа · вес 7")
		"forms": return "[Space] Взять почётную грамоту · в руках %d" % forms
		"file": return "Ячейка пуста" if has_file or offering else "[Space] Просмотреть личное дело В.В. Поверьева"
		"nest":
			if not deposited.is_empty(): return "[Space] Забрать отнятые вещи"
			if offering: return "Дело лежит под грамотой"
			if forms > 0 and has_file: return "[Space] Обернуть дело грамотой и оставить в куче"
			return "[Space] Оставить грамоту" if forms else "[Space] Осмотреть кучу"
		"note": return "[Space] Прочесть журнал дежурного"
		"boss": return "[Space] Сломать печать" if posts.boss.hp == 0 else "[Space] Ударить по руке с печатью"
	return "[Space] Расшатать картотеку · %d" % posts[code].hp

func _say(text: String) -> void:
	EconomyManager.status_message.emit(text)
	for point in posts.values():
		if is_instance_valid(point):
			point._notify_prompt_updated()

func _transfer(going_in: bool) -> void:
	var team := ExpeditionManager.squad_manager
	var leader := team.get_active_leader()
	for person in team.members:
		if person.global_position.distance_to(leader.global_position) > 7:
			_say("У шлюза нужен весь отряд. Подзовите отставших или несите раненых.")
			return
	inside = going_in
	var destination := to_global(Vector3(0,0.1,36)) if inside else start_point
	for i in team.members.size():
		var person := team.members[i]
		person.global_position = destination + Vector3.RIGHT * i * 1.25
		person.velocity = Vector3.ZERO
		var ai := person.get_node("SquadMateAI") as SquadMateAI
		if not ai.is_downed:
			ai.set_command(SquadMateAI.Command.FOLLOW)
	team.evac_point = to_global(Vector3(0,0,38)) if inside else sector.get_exit_position()
	AudioManager.play_sfx("lift_arrival",-7)
	if inside:
		sector.current_room_title = "Архив · ЖЭК-0"
		ExpeditionManager.cargo_changed.emit()
		_say("Дежурный выход за креслом. Пломбу можно снять заранее.")
	else:
		_release()
		_stop_voice()
		if phase != Phase.DEFEATED:
			phase = Phase.IDLE
			warning.hide()
			fall.hide()

func operate(code: String, actor: Node3D) -> void:
	if ExpeditionManager.active_sector != sector:
		return
	if code == "enter" and not inside:
		_transfer(true)
		return
	if not inside:
		return
	if code == "back":
		_transfer(false)
		return
	if code == "escape":
		if not prepared:
			prepared = true
			AudioManager.play_at("metal_prop",actor.global_position)
			_say("Пломба сорвана. Шлюз готов к открытию.")
		else:
			_transfer(false)
		return
	if phase == Phase.DEFEATED:
		if code == "safe" and not memory.has("archive_safe"):
			if not ExpeditionManager.can_take_cargo({"parts":4},"","",3):
				_say("Для сейфа нужно 7 свободных единиц груза.")
				return
			ExpeditionManager.collect_supplies({"parts":4})
			for item in REWARD:
				BaseEventManager.collect_item(item)
			memory.archive_safe = true
			posts.safe.get_node("Unlocked").queue_free()
			_say("Сейф · Солнечный свет, книги, квотный груз, 4 детали.")
		return
	match code:
		"note": _say("«К грамотам больше ничего не подшивать. Съедают с обложкой. Без личного дела сотрудник считается выбывшим».")
		"forms":
			forms = mini(3,forms+1)
			_say("[J] Бросить грамоту перед собой или отнести её в учётную кучу.")
		"file":
			if not offering and not has_file:
				has_file = true
				_say("Личное дело № 0. " + TITLE)
		"nest":
			if not deposited.is_empty():
				_release(false)
				_say("Вещи возвращены.")
				_report_theft(actor)
			elif forms and not offering and not is_instance_valid(bait):
				forms -= 1
				offering = has_file
				has_file = false
				bait = P.part(self,Vector3(5,1.53,5),Vector3(1.1,0.11,0.75),P.IVORY)
				_say("Завхозник услышал шелест бумаги.")
			else:
				_say("Края грамот обгрызены. Остальное сложено по описи.")
		"boss":
			if posts.boss.hp == 0:
				_finish("stamp")
			else:
				strike(posts.boss,20)
		_:
			if code.begins_with("shield"):
				strike(posts[code],20)
func strike(post: POST, damage: int) -> void:
	if not inside or phase >= Phase.DEFEATED or post.hp <= 0:
		return
	if phase == Phase.IDLE:
		phase = Phase.READING
		clock = 2.6
	if post.code == "boss" and not opened:
		_say("Сталь гасит удар. Картотеки держат стол.")
		return
	post.hp = maxi(0,post.hp-damage)
	AudioManager.play_at("metal_prop",post.global_position,-4)
	if post.code == "boss":
		if post.hp == 0:
			_say("Рука повисла. Печать всё ещё у него. Подойдите к столу.")
		else:
			_say("Поверьев тянется за печатью · %d/105" % post.hp)
	elif post.hp == 0:
		opened = true
		post.collision_layer = 0
		post.hide()
		_say("Картотека рухнула. Теперь можно бить по руке.")
	else:
		_say("Погнутый ящик · %d/60" % post.hp)

func _unhandled_input(event: InputEvent) -> void:
	if not inside or phase == Phase.DEFEATED or forms<=0 or is_instance_valid(bait) or DialogueManager.is_dialogue_active or GameManager.is_game_over:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_J:
		var leader := ExpeditionManager.squad_manager.get_active_leader()
		if not is_instance_valid(leader):
			return
		var start := leader.global_position + Vector3.UP*0.55
		var end := start - leader.visual_pivot.global_basis.z*2.5
		var ray := PhysicsRayQueryParameters3D.create(start,end,1,[leader.get_rid()])
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			_say("Перед бойцом преграда. Повернитесь к проходу.")
			return
		forms -= 1
		end.y = global_position.y+0.035
		bait = P.part(self,to_local(end),Vector3(0.55,0.04,0.4),P.IVORY)
		AudioManager.play_at("drop",end,-12)
		get_viewport().set_input_as_handled()

func _restore(actor: PlayerController) -> void:
	if actor.has_meta("archive_lamp"):
		actor.remove_meta("archive_lamp")
		actor.set_flashlight_enabled(true)
	actor.remove_meta("archive_unarmed")

func _release(all := true) -> void:
	for actor in deposited:
		if is_instance_valid(actor):
			_restore(actor)
	if not deposited.is_empty():
		pacified = 5
	deposited.clear()
	if all:
		_calm()
		furniture = null
		for bug in workers:
			if not is_instance_valid(bug):
				continue
			if is_inside_tree() and bug.is_inside_tree():
				bug.put_down(bug.global_position,false)
			if (bug.gun.visible or bug.lamp.visible) and is_instance_valid(bug.target):
				_restore(bug.target)
			bug.gun.hide()
			bug.lamp.hide()
			bug.target = null
			bug.reach = 0

func _stop_voice() -> void:
	if not voice.is_empty() and DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()

func _dictate(delta: float, leader: PlayerController) -> void:
	if global_position.distance_to(leader.global_position)>24:
		_stop_voice()
		return
	next_line -= delta
	if next_line > 0 or (not voice.is_empty() and DisplayServer.tts_is_speaking()):
		return
	var text := reading[line%reading.size()]
	line += 1
	speech.text = text
	next_line = maxf(2.4,text.length()/12.0)
	if not voice.is_empty():
		DisplayServer.tts_speak(text,voice,48,0.78,0.92)

func _physics_process(delta: float) -> void:
	if not inside or GameManager.is_game_over or DialogueManager.is_dialogue_active:
		return
	var team := ExpeditionManager.squad_manager
	if not is_instance_valid(team) or not is_instance_valid(team.get_active_leader()):
		return
	if phase == Phase.DEFEATED:
		return
	var leader := team.get_active_leader()
	_dictate(delta,leader)
	_cycle_workers(delta,team.members)
	if phase == Phase.DEFEATED:
		return
	clock -= delta
	if phase == Phase.WARNING:
		fall.position.y = 0.12 + 4.6 * clampf(clock/0.6,0,1)
	if phase == Phase.IDLE and leader.global_position.distance_to(global_position) < 10:
		phase = Phase.READING
		clock = 3.0
		_say("Поднял печать. Смотрите, куда указывают тросы.")
	if clock > 0:
		return
	if phase == Phase.WARNING:
		_stamp()
		AudioManager.play_at("door_hit",to_global(target),-1,40)
		for person in team.members:
			var d := to_local(person.global_position)-target
			if absf(d.x)<2.4 and absf(d.z)<2.4:
				person.take_damage(28)
		warning.hide()
		fall.hide()
		phase = Phase.READING
		clock = 3.6
		return
	if phase == Phase.IDLE:
		_stamp()
		clock = 6
		return
	ExpeditionManager.adjust_raid_sanity(-2)
	phase = Phase.WARNING
	clock = 2.3
	target = to_local(leader.global_position)
	target.y = 0.04
	warning.position = target
	warning.show()
	fall.position = target + Vector3.UP*4.72
	fall.show()
	stamp.rotation.x = -0.8
	AudioManager.play_at("metal_prop",leader.global_position,-5)
	_say("Натянулся трос · выйдите из отмеченного квадрата!")

func _stamp() -> void:
	var motion := create_tween()
	motion.tween_property(stamp,"rotation:x",-0.55,0.14)
	motion.tween_property(stamp,"rotation:x",0.0,0.13)
	AudioManager.play_at("door_hit",global_position,-8,22)

func _nearest_holder(bug: Worker, members: Array[PlayerController]) -> PlayerController:
	if pacified>0:
		return null
	var nearest: PlayerController
	var best := 49.0
	for actor in members:
		if not is_instance_valid(actor) or actor.current_hp<=0:
			continue
		if actor.is_carrying_heavy:
			if not Worker.solo_load(actor):
				continue
		elif actor.has_meta("archive_unarmed") or actor.has_meta("archive_lamp") or (Armory.ready_rounds(actor)<=0 and not actor.flashlight.visible):
			continue
		var ai := actor.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai and ai.is_downed:
			continue
		var distance := bug.global_position.distance_squared_to(actor.global_position)
		if distance<best and bug.sees(actor):
			nearest = actor
			best = distance
	return nearest

func _storage_point(bug: Worker) -> Vector3:
	var slot := stored.find(bug.cargo)
	if slot<0:
		slot = _reserve_slot(bug.cargo)
	var offset := Vector3(1.55+floori(slot/5.0)*1.3,0,[0,1,-1,2,-2][slot%5]*1.25)
	return to_global(Vector3(5,0,5)+offset)

func _reserve_slot(item: PhysicsBody3D) -> int:
	var slot := 0
	while slot<stored.size():
		var existing := stored[slot]
		if not is_instance_valid(existing) or (not existing.has_meta("archive_carried") and existing.global_position.distance_to(posts.nest.global_position)>6):
			break
		slot += 1
	if slot==stored.size():
		stored.append(item)
	else:
		stored[slot] = item
	return slot

func reclaimed(item: PhysicsBody3D, actor: Node3D) -> void:
	item.remove_meta("archive_stored")
	var index := stored.find(item)
	if index>=0:
		stored[index] = null
	_report_theft(actor)

func _report_theft(actor: Node3D) -> void:
	if not actor is PlayerController or phase==Phase.DEFEATED or not inside:
		return
	for bug in workers:
		if bug.dazed<=0 and bug.global_position.distance_to(actor.global_position)<12 and bug.sees(actor):
			complain(bug,actor,false)
			return

func _calm() -> void:
	reporter = null
	offender = null
	rallied = false
	attacked = false
	alarm_time = 0
	for worker in workers:
		if is_instance_valid(worker):
			if worker.is_in_group("attacking_workers"):
				worker.remove_from_group("attacking_workers")
			worker.reach = 0
			worker.refresh = 0

func complain(bug: Worker, actor: PlayerController, hurt: bool) -> void:
	if not inside or phase==Phase.DEFEATED:
		return
	if rallied and bug.dazed<=0:
		offender = actor
		attacked = attacked or hurt
		alarm_time = 14
		return
	if not is_instance_valid(offender) or offender!=actor:
		_calm()
		reporter = bug
		offender = actor
		rally_delay = 0.75
		escape_delay = 0
		_say("Завхозник зовёт подмогу. Шелест грамоты может их отвлечь.")
	attacked = attacked or hurt
	alarm_time = 14
	pacified = 0
	furniture = null
	for worker in workers:
		if worker.gun.visible or worker.lamp.visible:
			if is_instance_valid(worker.target):
				_restore(worker.target)
			worker.lamp.hide()
			worker.gun.hide()
		if worker.parcel.visible:
			worker.parcel.hide()
			var parcel := Node3D.new()
			add_child(parcel)
			Worker.make_bundle(parcel)
			parcel.scale = worker.rig.scale
			parcel.position = worker.position + Vector3.UP*0.13
		worker.put_down(worker.global_position,false)
		worker.target = null
		worker.reach = 0
		worker.refresh = 0

func _dispute(dt: float) -> bool:
	if not reporter:
		return false
	alarm_time -= dt
	if not is_instance_valid(offender) or offender.current_hp<=0 or alarm_time<=0 or is_instance_valid(bait):
		_calm()
		return false
	var peer := workers[1] if reporter==workers[0] else workers[0]
	if reporter.dazed>0:
		if peer.dazed>0:
			_calm()
			return false
		reporter = peer
		peer = workers[1] if reporter==workers[0] else workers[0]
		attacked = false
	if peer.dazed>0:
		rallied = false
		for worker in workers:
			if worker.is_in_group("attacking_workers"):
				worker.remove_from_group("attacking_workers")
		escape_delay -= dt
		if escape_delay<=0:
			escape_dir = reporter.escape_from(offender)
			escape_delay = 0.3
		if attacked and escape_dir==Vector3.ZERO and reporter.global_position.distance_to(offender.global_position)<1.55:
			reporter.bite(offender,dt)
		elif reporter.global_position.distance_to(offender.global_position)<7:
			reporter.approach(reporter.global_position+escape_dir*3,4.4,dt,0.3)
		return true
	var gap := peer.global_position.distance_to(reporter.global_position)
	if not rallied:
		reporter.approach(peer.global_position,4.6,dt,1.25)
		if gap<=1.65 and reporter.sees(peer):
			rally_delay -= dt
			if rally_delay<=0:
				rallied = true
				for worker in workers:
					worker.add_to_group("attacking_workers")
				AudioManager.play_at("enemy_presence",peer.global_position,-5,16)
				_say("Завхозники сговорились и бросились на обидчика!")
		return true
	if gap>3.8 or not reporter.sees(peer):
		rallied = false
		for worker in workers:
			worker.remove_from_group("attacking_workers")
		rally_delay = 0.25
		return true
	for bug in workers:
		bug.bite(offender,dt)
	return true

func _move_furniture(dt: float, members: Array[PlayerController]) -> bool:
	job_delay -= dt
	var a := workers[0]
	var b := workers[1]
	if not is_instance_valid(furniture):
		if job_delay>0 or is_instance_valid(bait) or a.dazed>0 or b.dazed>0 or a.carrying() or b.carrying():
			return false
		job_delay = 0.6
		if _nearest_holder(a,members) or _nearest_holder(b,members):
			return false
		for item: HeavyCargo in get_tree().get_nodes_in_group("heavy_cargo"):
			if item.carry_type!=HeavyCargo.CarryType.DUO or item.carrier_front or item.has_meta("archive_stored") or not item.is_visible_in_tree():
				continue
			var nearest := minf(a.global_position.distance_to(item.global_position),b.global_position.distance_to(item.global_position))
			if nearest<8 and (a.sees(item) or b.sees(item)):
				for worker in workers:
					var loose := worker.search_floor(0,posts.nest.global_position)
					if loose and worker.global_position.distance_to(loose.global_position)<nearest:
						return false
				furniture = item
				lift_time = 0
				a.refresh = 0
				b.refresh = 0
				break
		if not furniture:
			return false
	lift_time += dt
	if furniture.carrier_front or lift_time>24 or is_instance_valid(bait):
		if a.cargo==furniture:
			a.put_down(furniture.global_position-Vector3.UP*0.45,false)
		furniture = null
		job_delay = 4
		return false
	var carrying := a.cargo==furniture
	if not carrying:
		for worker in workers:
			var loose := worker.search_floor(dt,posts.nest.global_position)
			if loose and worker.global_position.distance_to(loose.global_position)<minf(3,worker.global_position.distance_to(furniture.global_position)):
				furniture = null
				job_delay = 2
				return false
	var center := to_global(Vector3(2.6,0,6.9)) if carrying else furniture.global_position
	var side := Vector3.RIGHT*1.06
	var speed := 1.85 if carrying else 3.5
	var at_left := a.approach(center-side,speed,dt,0.35)
	var at_right := b.approach(center+side,speed,dt,0.35)
	if carrying:
		furniture.global_position = (a.global_position+b.global_position)*0.5+Vector3.UP*0.68
		if a.global_position.distance_to(b.global_position)>3.1:
			a.put_down(furniture.global_position-Vector3.UP*0.45,false)
			furniture = null
			job_delay = 4
			return true
	if at_left and at_right:
		if carrying:
			a.put_down(center,true)
			furniture = null
			_say("Два Завхозника поставили мебель у учётной кучи.")
		else:
			a.take_item(furniture)
			a.refresh = 0
			b.refresh = 0
			AudioManager.play_at("step_wood",center,-5,14)
	return true

func _cycle_workers(delta: float, members: Array[PlayerController]) -> void:
	pacified = maxf(0,pacified-delta)
	for worker in workers:
		worker.recover(delta)
	if _dispute(delta) or _move_furniture(delta,members):
		return
	for i in workers.size():
		var bug := workers[i]
		if bug.dazed>0:
			continue
		var nest := to_global(Vector3(5,0,6.35))
		var loaded := bug.carrying()
		var hungry := not loaded and is_instance_valid(bait)
		if not loaded:
			var holder := _nearest_holder(bug,members) if not hungry else null
			var loose := bug.search_floor(delta,posts.nest.global_position) if not hungry else null
			if loose and (not holder or (bug.reach==0 and bug.global_position.distance_squared_to(loose.global_position)<bug.global_position.distance_squared_to(holder.global_position))):
				bug.target = null
				bug.fetch(delta)
				continue
			if holder != bug.target:
				bug.reach = 0
				bug.refresh = 0
				bug.target = holder
			if holder:
				if not bug.approach(holder.global_position,4.8,delta,1.12):
					bug.reach = 0
					continue
				if bug.reach == 0:
					AudioManager.play_at("step_metal",bug.global_position,-4,12)
					_say("Завхозник тянется к рукам! Отойдите!")
				bug.reach += delta*2
				if bug.reach>=1:
					bug.reach = 0
					var load_item := Worker.solo_load(holder)
					if load_item:
						bug.take_item(load_item)
					elif Armory.ready_rounds(holder)>0:
						holder.set_meta("archive_unarmed",true)
						bug.gun.show()
					else:
						holder.set_meta("archive_lamp",true)
						holder.set_flashlight_enabled(false)
						bug.lamp.show()
					_say("Завхозник тащит добычу в учётную кучу.")
				continue
		if loaded or hungry:
			if is_instance_valid(bug.cargo):
				nest = _storage_point(bug)
			elif hungry and bait.position.y<1:
				nest = bait.global_position
			if not bug.approach(nest,4.8 if hungry else 2.65,delta,0.85):
				continue
			if hungry:
				bait.queue_free()
				bait = null
				pacified = 12
				bug.chew = 1
				AudioManager.play_at("pickup",bug.global_position)
				if offering:
					_finish("file")
					return
				_say("Завхозник с хрустом съел грамоту.")
			elif is_instance_valid(bug.cargo):
				bug.put_down(nest,true)
				_say("Завхозник оставил добычу справа от учётной кучи.")
			elif bug.gun.visible or bug.lamp.visible:
				bug.gun.hide()
				bug.lamp.hide()
				if is_instance_valid(bug.target):
					deposited.append(bug.target)
				bug.target = null
				_say("Сдано под опись. Заберите вещи из кучи.")
			else:
				bug.parcel.hide()
				var box := Node3D.new()
				add_child(box)
				Worker.make_bundle(box)
				box.scale = bug.rig.scale
				box.position = Vector3(3.8,0.13+floori(stacked/2.0)*0.26,5+0.4*(stacked%2))
				stacked += 1
				AudioManager.play_at("step_wood",bug.global_position,-12,9)
			continue
		var waypoint := _waypoint(i,bug.patrol)
		if bug.approach(to_global(waypoint),2.6,delta,0.7):
			bug.patrol = not bug.patrol

func _waypoint(i: int, returning: bool) -> Vector3:
	return Vector3(-3+i*6,0,17+i*4) if returning else Vector3(-8+i*4,0,4+i*2)

func _finish(method: String) -> void:
	if phase >= Phase.DEFEATED:
		return
	phase = Phase.DEFEATED
	memory.archive_end = method
	Armory.reward("archive",to_global(Vector3(0,0,3.6)),method=="file")
	_retire(true)
	GameManager.register_kill()
	_say("Дело закрыто. Щёлкнул замок за креслом.")

func _retire(animate: bool) -> void:
	$EnemyName.hide()
	_release()
	_stop_voice()
	warning.hide()
	fall.hide()
	speech.text = "…По причине отсутствия в штате…" if memory.archive_end == "file" else "…Печать… недействительна…"
	if animate:
		create_tween().tween_property(torso,"rotation:x",-0.62,1.2)
		AudioManager.play_at("door_open",posts.safe.global_position)
	else:
		torso.rotation.x = -0.62
		speech.hide()
	for bug in workers:
		bug.collision_layer = 0
		bug.hide()
	if not memory.has("archive_safe"):
		P.label(posts.safe,Vector3(0,2.4,0),"Замок открыт",14).name = "Unlocked"

func _exit_tree() -> void:
	_stop_voice()
	_release()
