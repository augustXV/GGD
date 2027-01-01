extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
var order: Dictionary
var route:=preload("res://scripts/expedition/service_route.gd").new()
var sector: ExpeditionSector
var block: Dictionary
var memory: Dictionary
var found := false
var action := ""
var hint := ""
var cargo: HeavyCargo
var escort: ResidentController
var threats: Array[Node] = []
var controls: Array[Node3D] = []
var evacuated := 0
var evacuees: Array[ResidentController]=[]
var gate: StaticBody3D

class OrderPanel extends InteractableBase:
	var job
	var code: String
	func get_prompt_text() -> String:
		return "[SPACE] "+display_name
	func interact(actor: Node3D) -> void:
		job.use(code,actor)

func panel(code: String,title: String,at: Vector3) -> void:
	var node := OrderPanel.new()
	node.job=self
	node.code=code
	node.display_name=title
	node.collision_layer=PhysicsManager.TRIGGER_LAYER
	node.collision_mask=0
	sector.add_child(node)
	node.global_position=at
	P.collision(node,Vector3(0.55,1.2,0.45)).position.y=0.6
	P.part(node,Vector3.UP*0.55,Vector3(0.48,1.1,0.35),P.STEEL)
	P.part(node,Vector3.UP,Vector3(0.51,0.12,0.37),Color("e19b40"))
	P.label(node,Vector3.UP*1.7,title,16)
	controls.append(node)

func install(data: Dictionary,site: ExpeditionSector) -> void:
	order=data
	sector=site
	block=ExpeditionManager.get_community(data.block)
	memory=site.floor_memory
	var rooms:=site._get_non_entry_rooms()
	rooms.sort_custom(func(a,b): return a.get_meta("route_depth",0)<b.get_meta("route_depth",0))
	if rooms.is_empty(): return
	var room: ModularRoom=rooms[0]
	for candidate in rooms:
		if data.block!="" and candidate.get_meta("community_id","")==data.block:
			room=candidate
			break
	var goal:=anchor(room)
	if data.block!="" and room.get_meta("community_id","")==data.block:
		goal=room.to_global(Vector3(-14.4,0.05,-3.1))
		gate=room.find_child("HermeticGate",true,false) as StaticBody3D
	var far:=anchor(rooms.back() if room!=rooms.back() else rooms[0])
	route.target=far if order.kind in ["team","search"] else goal
	var start:=anchor(site._entry_room)
	hint=str(room.get_meta("route_label","Отсек"))
	match order.kind:
		"survey": hint="Покиньте зал лифта"
		"network": hint="Пульт районного узла"
		"boss": hint="Найдите источник угрозы"
		"route":
			panel("repair","Восстановить питание",goal)
			panel("bypass","Открыть обход",far)
		"clear":
			panel("trace","Проверить следы",goal)
			for i in 2:
				var enemy=load("res://scenes/enemy_possessed.tscn").instantiate()
				sector._add_field_enemy(enemy)
				enemy.global_position=goal+Vector3(0.8+i,0.25,0.6)
				P.label(enemy,Vector3.UP*2.1,"Очаг",16)
				threats.append(enemy)
		"search":
			panel("trace","Осмотреть инструменты",goal)
			if block.get("wounded",false):
				cargo=HeavyCargo.new()
				sector.add_child(cargo)
				cargo.global_position=far+Vector3.UP*0.48
				P.collision(cargo,Vector3(0.68,0.25,1.85))
				P.part(cargo,Vector3.ZERO,Vector3(0.7,0.1,1.9),P.STEEL)
				var body:=Node3D.new()
				cargo.add_child(body)
				body.position=Vector3(0,0.23,0.82)
				body.rotation.x=-PI/2
				preload("res://scripts/visual/actor_visual.gd").mount(body,body,["worker",Color("797961"),1.7],false)
				P.label(cargo,Vector3.UP,block.missing.name+" · носилки [C]",16)
			else:
				person(block.missing.name,far)
		"escort":
			person("Ремонтник",site.get_exit_position()+site._entry_room.global_basis.x*2.5)
			panel("master","Запустить станцию",goal)
		"isolate":
			panel("cut","Закрыть общую ветку",start)
			panel("valve","Отсечь местный очаг",goal)
		"cargo","team":
			panel("replace" if order.kind=="cargo" else "trace","Подключить резерв · 4 детали" if order.kind=="cargo" else "Забрать журнал",goal)
			cargo=load("res://scenes/interactables/heavy_cargo_solo.tscn").instantiate()
			sector.add_child(cargo)
			cargo.global_position=(goal if order.kind=="cargo" else far)+Vector3(0,0.65,1.1)
			P.label(cargo,Vector3.UP,"Генератор" if order.kind=="cargo" else "Вещи звена",16)
		"draft":
			for p in block.people:
				if p.id==order.site: person(p.name,goal)
		"seal":
			panel("evac","Вызвать выживших",goal)
			panel("seal","Опечатать блок",goal+Vector3(1.3,0,0))
		"signal": panel("signal","Проверить передатчик",goal)

func anchor(room: ModularRoom) -> Vector3:
	for socket in room.get_sockets():
		if socket.connected_to!=null:
			var at: Vector3=socket.global_position-socket.get_outward_direction()*2.3+socket.global_basis.x*0.95
			at.y=room.global_position.y+0.05
			return at
	return sector._get_room_spawn_point(room)

func person(title: String,at: Vector3) -> void:
	escort=load("res://scenes/resident.tscn").instantiate()
	escort.data=ResidentData.new()
	escort.data.resident_name=title
	escort.set_meta("recruitable",true)
	escort.set_meta("service_follower",true)
	sector.add_child(escort)
	escort.global_position=at+Vector3.UP*0.2
	escort.set_home(escort.global_position)
	P.label(escort,Vector3.UP*2.1,title,18)

func say(text: String) -> void:
	EconomyManager.status_message.emit(text)

func use(code: String,actor: Node3D) -> void:
	if action!="": return
	found=true
	match code:
		"trace":
			for node in controls:
				if node.code=="trace":
					node.hide()
					node.collision_layer=0
			say("Следы ведут дальше. Проверьте соседние отсеки.")
			return
		"repair","replace":
			var cost:=4 if code=="replace" else 2
			if code=="repair" and actor is PlayerController and actor.resident_data and actor.resident_data.field_skill=="electric": cost=1
			if not ExpeditionManager.spend_field_resources({"parts":cost}) and not EconomyManager.try_spend({"parts":cost}):
				say("Нужно деталей: %d"%cost)
				return
		"master":
			if not is_instance_valid(escort):
				say("Ремонтник потерян. Возвращайтесь к лифту")
				return
			if not escort.get_meta("recruit_accepted",false) or escort.global_position.distance_to(actor.global_position)>5:
				say("Подведите мастера к щиту")
				return
			# The technician stays to operate the station, not to evacuate with the squad.
			escort.set_meta("recruit_accepted",false)
			escort.interactable.collision_layer=0
			escort.interactable.set_deferred("monitorable",false)
		"evac":
			if not evacuees.is_empty(): return
			if gate:
				gate.collision_layer=0
				gate.hide()
				gate.get_node("GateRoute").enabled=true
			for npc in sector.get_children():
				if npc is ResidentController and npc.get_meta("community_id","")==block.id:
					npc.set_meta("recruit_accepted",true)
					evacuees.append(npc)
					if gate:
						npc.set_meta("exit_gate",gate)
			say("Выжившие идут за звеном. Верните их к лифту.")
			return
	if code=="seal" and gate:
		if waiting_inside()>0:
			say("Не закрывайте гермодверь. Ещё выходят: %d"%waiting_inside())
			return
		gate.collision_layer=PhysicsManager.WORLD_LAYER
		gate.show()
		gate.get_node("GateRoute").enabled=false
	action=code
	if code in ["master","repair"] and is_instance_valid(route.breaker): route.breaker.set_power(true)
	for node in controls:
		node.hide()
		node.collision_layer=0
	if code=="master": say("Мастер остаётся на станции. Возвращайтесь к лифту.")
	elif code=="replace": say("Резерв подключён. Заберите генератор [C].")
	else: say("Действие выполнено. Возвращайтесь к лифту.")

func waiting_inside() -> int:
	var count:=0
	for npc in evacuees:
		if is_instance_valid(npc) and npc.has_meta("exit_gate"): count+=1
	return count

func bearing(leader: PlayerController, at: Vector3) -> String:
	var camera:=leader.get_viewport().get_camera_3d()
	if not camera: return ""
	at.y=leader.global_position.y
	var v:=camera.unproject_position(at)-camera.unproject_position(leader.global_position)
	return ["→","↘","↓","↙","←","↖","↑","↗"][posmod(roundi(v.angle()*4/PI),8)]+" "

func update(leader: PlayerController) -> void:
	route.tick(self,leader)
	if order.kind=="escort" and action=="" and not is_instance_valid(escort):
		for control in controls:
			if is_instance_valid(control) and control.visible:
				control.hide()
				control.collision_layer=0
		hint=bearing(leader,sector.get_exit_position())+"Ремонтник потерян · к лифту"
		return
	if not evacuees.is_empty():
		var waiting:=waiting_inside()
		if waiting>0: hint="Выходят из блока: %d"%waiting
		elif action=="": hint="Опечатайте блок у проходной"
		else:
			var near:=0
			for npc in evacuees:
				if is_instance_valid(npc) and npc.global_position.distance_to(sector.get_exit_position())<7: near+=1
			hint="У лифта %d из %d"%[near,evacuees.size()]
		return
	if action=="":
		if is_instance_valid(escort) and escort.get_meta("recruit_accepted",false): found=true
		if order.kind=="clear" and cleared(): found=true
		if order.kind=="boss" and (memory.get("archive_end",false) or memory.get("bath_end",false)): found=true
		if order.kind=="network" and GameManager.district.site_live(order.site): found=true
	if is_instance_valid(cargo) and (cargo.carrier_front or cargo.global_position.distance_to(sector.get_exit_position())<7):
		hint=bearing(leader,sector.get_exit_position())+"Груз к лифту"+(" · нужен журнал" if order.kind=="team" and not found else "")
		if order.kind!="team" or found: return
	if is_instance_valid(cargo) and not cargo.carrier_front and action!="":
		hint="Заберите груз · %d м"%ceili(leader.global_position.distance_to(cargo.global_position))
		return
	if is_instance_valid(escort) and escort.get_meta("recruit_accepted",false) and order.kind!="escort":
		hint="Доведите до лифта · спутник в %d м"%ceili(leader.global_position.distance_to(escort.global_position))
		return
	if action!="" or (found and order.kind in ["boss","network"]) or (order.kind=="clear" and cleared()):
		hint=bearing(leader,sector.get_exit_position())+"Возвращайтесь к лифту"
		return
	if is_instance_valid(escort) and not escort.get_meta("recruit_accepted",false):
		hint=direction_to(leader,escort,escort.data.resident_name)
		if leader._current_target==escort.interactable: hint+="  [Пробел] За мной"
		elif leader.global_position.distance_to(escort.global_position)<2.2: hint+="  · Повернитесь к нему"
		return
	if is_instance_valid(cargo) and not cargo.carrier_front and (found or order.kind=="cargo"):
		var what: String={"cargo":"Генератор","team":"Ящик звена","search":"Носилки"}[order.kind]
		hint=direction_to(leader,cargo,what)
		var distance:=leader.global_position.distance_to(cargo.global_position)
		if distance<2.2: hint+="  [C] Поднять"
		if order.kind=="cargo" and distance<4.5 and action=="": hint+="  ·  Резерв у щита за 4 детали"
		return
	if order.kind=="clear":
		if found: hint="Зачистите очаг"
		else: hint=direction_to(leader,controls[0],"Проверить следы")
		return
	var nearest: Node3D
	for node in controls:
		if not node.visible: continue
		if not nearest or leader.global_position.distance_squared_to(node.global_position)<leader.global_position.distance_squared_to(nearest.global_position):
			nearest=node
	if nearest:
		hint=direction_to(leader,nearest,nearest.get("display_name"))
		if order.kind=="escort":
			var gap:=leader.global_position.distance_to(escort.global_position)
			hint+=" · мастер в %d м"%ceili(gap)
			if gap>5 and leader.global_position.distance_to(nearest.global_position)<3: hint+=" · подождите"

func direction_to(leader: PlayerController,node: Node3D,title: String) -> String:
	return bearing(leader,node.global_position)+title+" · %d м"%ceili(leader.global_position.distance_to(node.global_position))

func cleared() -> bool:
	for enemy in threats:
		if is_instance_valid(enemy) and enemy.current_hp>0: return false
	return not threats.is_empty()

func result(text: String,grade:=2) -> Dictionary:
	return {"text":text,"grade":grade}

func resolve(post) -> Dictionary:
	var exit:=sector.get_exit_position()
	var accompanied: bool=is_instance_valid(escort) and escort.get_meta("recruit_accepted",false) and escort.global_position.distance_to(exit)<7
	var delivered:=is_instance_valid(cargo) and cargo.global_position.distance_to(exit)<7
	if is_instance_valid(cargo) and cargo.carrier_front:
		delivered=cargo.carrier_front.global_position.distance_to(exit)<7
		cargo.drop_cargo()
	match order.kind:
		"survey":
			if post.surveyed:
				memory.surveyed=true
				for c in ExpeditionManager.get_floor_communities(order.number): c.known=true
				return result("Отсек обследован")
		"network":
			if GameManager.district.site_live(order.site): return result("Снабжение по стояку восстановлено",3)
		"boss":
			if memory.get("archive_end",false) or memory.get("bath_end",false):
				for c in ExpeditionManager.get_floor_communities(order.number): post.orders.restore_route(c)
				return result("Особая угроза устранена",3)
		"route":
			if action in ["repair","bypass"]:
				post.orders.restore_route(block)
				block.blackout=false
				return result("Снова идут поставки · "+("обход" if action=="bypass" else "основной путь"))
		"clear":
			if cleared():
				block.breach=false
				post.add_cleanup(order.number)
				return result("Очаг зачищен. Назначьте уборку")
		"search":
			if (accompanied or delivered) and block.has("missing"):
				block.missing.away=false
				block.erase("missing")
				return result("Специалист вернулся в блок",3)
		"escort":
			if action=="" and not is_instance_valid(escort): return result("Ремонтник потерян. Станция не запущена",0)
			if action=="master":
				block.systems=95
				block.stock.parts+=5
				block.blackout=false
				return result("Мастер восстановил оборудование",3)
		"isolate":
			if action in ["cut","valve"]:
				block.status="active"
				block.breach=false
				block.systems=70
				if action=="cut":
					GameManager.district.trigger_fault("vent",ExpeditionManager.communities)
					return result("Очаг изолирован. Отключена общая вентиляция")
				return result("Очаг изолирован без отключения соседей",3)
		"cargo":
			if delivered:
				block.requisition=true
				block.blackout=action!="replace"
				if block.blackout:
					ExpeditionManager.adjust_community_trust(block.id,-12)
					return result("Генератор изъят. Производство остановлено")
				return result("Генератор сдан. Блок работает на резерве",3)
		"team":
			if delivered and found:
				memory.lost_team=""
				return result("Журнал и имущество сданы",3)
		"draft":
			if accompanied and post.crew().size()+1<post.beds:
				for p in block.people:
					if p.id==order.site and p.alive and not p.away:
						p.away=true
						post.recruit(p)
						ExpeditionManager.adjust_community_trust(block.id,-10)
						return result(p.name+" зачислен в звено")
		"seal":
			if action=="seal":
				block.former_residents=[]
				for p in block.people:
					if p.alive and not p.away:
						block.former_residents.append(p.name)
						p.away=true
				block.erase("missing")
				block.status="abandoned"
				block.route_open=false
				block.sealed_day=GameManager.current_day
				if not block.former_residents.is_empty(): ExpeditionManager.adjust_community_trust(block.id,-20)
				return result("Блок опечатан. Эвакуировано: %d"%evacuated,3 if evacuated>0 and block.former_residents.is_empty() else 2)
		"signal":
			if action=="signal":
				block.route_open=true
				block.signal_live=false
				block.checked=true
				for p in block.people:
					if p.alive and p.name in block.get("former_residents",[]) and not p.get("resettled",false):
						p.away=false
						block.status="active"
						block.systems=45
						block.leader=p.name
						block.rescued=false
						return result("В блок вернулся "+p.name+". Нужен ремонт",3)
				return result("Аварийный передатчик. Проход открыт для заселения")
	return result("Установлены обстоятельства" if found else "Нет подтверждения",1 if found else 0)
