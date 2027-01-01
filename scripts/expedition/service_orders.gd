extends RefCounted

# Orders are projections of district state. Only evidence survives a change of assignment.
const TITLES := {
	"survey":"Обследование", "route":"Восстановление сообщения", "clear":"Зачистка",
	"search":"Пропавший специалист", "escort":"Проводка ремонтника", "isolate":"Локализация заражения",
	"cargo":"Изъятие генератора", "boss":"Особо опасный объект", "seal":"Консервация",
	"team":"Поиск звена", "draft":"Принудительный призыв", "signal":"Повторное заселение",
	"network":"Авария районной сети"
}
const GUIDE := {
	"survey":"Выйдите за пределы зала лифта и вернитесь с разведданными.",
	"route":"Осмотрите щит. Ремонт стоит 2 детали, с электриком — 1. Можно найти обход.",
	"clear":"Осмотрите следы и уничтожьте отмеченных одержимых. Затем потребуется уборка.",
	"search":"Проверьте следы. Доведите человека до лифта. Раненого несите на носилках [C].",
	"escort":"Вызовите мастера у лифта. Доведите до щита и запустите оборудование.",
	"isolate":"Перекройте общую ветку у входа либо найдите местный клапан в глубине этажа.",
	"cargo":"Доставьте генератор к лифту [C]. Замена стоит 4 детали. Без неё блок останется без света.",
	"boss":"Установите источник потерь. Устраните угрозу в Купальне или Архиве.",
	"seal":"Подайте сигнал эвакуации у блока, выведите людей к лифту и опечатайте отсек.",
	"team":"Найдите журнал погибших и вынесите служебный ящик к лифту [C].",
	"draft":"Вручите повестку у проходной и сопроводите призывника к лифту. Нужна койка.",
	"signal":"Проверьте сигнал у старой проходной. Осмотрите источник.",
	"network":"Используйте штатный пульт районного узла. Устраните аварию и включите ветку."
}
var offers: Array[Dictionary] = []
var active: Dictionary = {}
var history: Array[String] = []
var evidence := {}
var field
var grade := 0
var outcome := ""
var return_message := ""
var epoch := 0

func log_event(text: String) -> void:
	history.push_front("Цикл %d · "%GameManager.current_day+text)
	if history.size()>10: history.pop_back()

func first_present(c: Dictionary) -> Dictionary:
	for person in c.people:
		if person.alive and not person.away and not person.sick and person.name!=c.leader:
			return person
	return {}

func shock(post) -> void:
	var eligible := []
	for c in ExpeditionManager.communities.values():
		if c.status=="active" and c.attitude!="hostile" and c.route_open and not c.get("breach",false):
			eligible.append(c)
	if eligible.is_empty(): return
	var c: Dictionary = eligible[post.rng.randi_range(0,eligible.size()-1)]
	c.route_open=false
	c.systems=maxi(0,c.systems-25)
	c.cut_since=GameManager.current_day
	c.breach=post.rng.randf()<0.55
	log_event(c.title+" · после Самосбора нет сообщения")

func tick(post) -> void:
	var day := GameManager.current_day
	if day<=epoch: return
	epoch=day
	for c in ExpeditionManager.communities.values():
		if c.attitude=="hostile": continue
		if c.status=="abandoned" and day>=int(c.get_or_add("sealed_day",day))+4 and not c.get("checked",false):
			c.signal_live=true
		if c.status not in ["active","quarantine"]: continue
		if c.get("breach",false):
			c.systems=maxi(0,c.systems-8)
			if c.systems<38: c.status="quarantine"
		if not c.route_open:
			var age := day-int(c.get("cut_since",day))
			if age>=2 and not c.has("missing") and not c.get("sent_worker",false):
				var worker := first_present(c)
				if not worker.is_empty():
					worker.away=true
					c.missing=worker
					c.wounded=bool(c.get("breach",false))
					c.sent_worker=true
					log_event(c.title+" · не вернулся "+worker.name)
			if age>=3 and c.status=="active" and not c.get("breach",false) and c.stock.parts>=3 and c.systems>=55 and not in_field(c):
				c.stock.parts-=3
				restore_route(c)
				log_event(c.title+" · жильцы сами восстановили проход")
		elif c.stock.food<=1 and c.systems<65:
			c.route_open=false
			c.cut_since=day
		if c.has("missing") and day-int(c.cut_since)>=7 and not in_field(c):
			c.missing.alive=false
			c.losses+=1
			log_event(c.title+" · погиб "+c.missing.name)
			c.erase("missing")
	if not ExpeditionManager.is_expedition_active and grade==0: refresh(post)

func in_field(c: Dictionary) -> bool:
	return field!=null and c.id==active.get("block","")

func restore_route(c: Dictionary) -> void:
	c.route_open=true
	c.sent_worker=false
	c.passage=true
	c.systems=mini(100,c.systems+18)

func offer(kind: String,number: String,c: Dictionary={},detail: String="",priority: int=0,site: String="") -> void:
	var source := str(c.get("title","Управление"))
	if kind in ["seal","draft","cargo"]: source="Управление → "+source
	if kind=="survey": source="Разведка"
	var key := kind+"/"+number+"/"+str(c.get("id",""))+"/"+site
	offers.append({"kind":kind,"number":number,"block":c.get("id",""),"id":key,"site":site,
		"route_plan":preload("res://scripts/expedition/service_route.gd").plan(kind,c),
		"title":TITLES[kind]+" · "+number+" · "+source+(" · "+detail if detail else ""),"priority":priority})

func refresh(post) -> void:
	offers.clear()
	var network=GameManager.district
	network.ensure(ExpeditionManager.communities)
	for site in network.sites:
		var node: Dictionary=network.sites[site]
		if node.fault or node.isolated:
			var number: String=network.discover(site)
			if number: offer("network",number,{},network.site_title(site),90,site)
	var destinations := ExpeditionManager.get_floor_destinations()
	for d in destinations:
		if not post.sites.any(func(old): return old.floor_number==d.floor_number): post.sites.append(d)
	for d in post.sites:
		var n: String=d.floor_number
		var mem := ExpeditionManager.get_floor_state(n)
		if mem.get("lost_team","")!="": offer("team",n,{},mem.lost_team,85)
		var bath: bool=d.get("biome_id","")=="BETONVOROT_BIOME"
		if (bath or d.get("has_archive",false)) and (mem.visits>0 or GameManager.current_day>=4) and not mem.get("bath_end",false) and not mem.get("archive_end",false):
			offer("boss",n,{},"Купальня" if bath else "Архив",45 if mem.visits>0 else 8)
		if not mem.get("surveyed",false) and not mem.has("network_site"):
			offer("survey",n,{},"",12 if n==post.sites[0].floor_number else 2)
		for c in ExpeditionManager.get_floor_communities(n):
			if c.attitude=="hostile" or (not c.known and mem.visits==0): continue
			if c.get("signal_live",false): offer("signal",n,c,"",72)
			if c.status=="abandoned": continue
			if c.has("missing"): offer("search",n,c,c.missing.name+(" · ранен" if c.get("wounded",false) else ""),100)
			if c.status=="ruined" or c.systems<20:
				offer("seal",n,c,"",61)
				continue
			if c.get("breach",false): offer("clear",n,c,"",95)
			if c.status=="quarantine": offer("isolate",n,c,"",80)
			if not c.route_open and not c.get("breach",false): offer("route",n,c,"",75)
			if c.systems<65 or c.get("blackout",false) or c.stock.parts<2: offer("escort",n,c,"",57)
			if c.profile=="workshop" and not c.get("requisition",false) and c.stock.parts>=6 and not c.get("blackout",false):
				offer("cargo",n,c,"",15)
			var candidate := first_present(c)
			if post.crew().size()<2 and not candidate.is_empty() and c.status=="active":
				offer("draft",n,c,candidate.name,66,candidate.id)
	for key in evidence.keys():
		if not offers.any(func(o): return o.id==key): evidence.erase(key)
	offers.sort_custom(func(a,b): return a.priority>b.priority)
	if grade>0: return
	if not active.is_empty():
		for order in offers:
			if order.id==active.id:
				active=order
				return
	active={}

func choose(post,order: Dictionary) -> void:
	if grade>0 or ExpeditionManager.is_expedition_active or order not in offers: return
	active=order
	post.target=order.number
	for i in post.sites.size():
		if post.sites[i].floor_number==post.target: post.route=i

func start(post) -> void:
	field=null
	if active.is_empty() or grade>0 or post.dispatch_floor!=active.number: return
	field=preload("res://scripts/expedition/service_field.gd").new()
	field.install(active,ExpeditionManager.active_sector)

func finish(post) -> void:
	if field==null: return
	var result: Dictionary=field.resolve(post)
	if result.grade>=2 and is_instance_valid(ExpeditionManager.squad_manager):
		for member in ExpeditionManager.squad_manager.members:
			if is_instance_valid(member) and member.current_hp>0 and member.resident_data:
				var data:ResidentData=member.resident_data
				data.set_meta("combat_runs",int(data.get_meta("combat_runs",0))+1)
	field=null
	grade=result.grade
	outcome=result.text
	if grade==1 and evidence.has(active.id):
		grade=0
		outcome="Эти сведения уже переданы."
	if grade>0:
		post.notice=outcome+" · передайте рапорт"
		post.inspected=true
	else:
		post.notice="Наряд остаётся открытым. "+outcome
	return_message=post.notice

func report(post) -> void:
	if grade==0: return
	var c := ExpeditionManager.get_community(active.block)
	var reward := {"ammo":2}
	if grade==1:
		evidence[active.id]=true
	else:
		evidence.erase(active.id)
		ExpeditionManager.get_floor_state(active.number).get("service_routes",{}).erase(active.id)
		post.credit+=1
		reward={"ammo":2}
		if active.kind!="survey":
			reward.ammo=4 if active.kind in ["clear","team","boss"] else 2
			if grade==3: reward.ammo+=2
			if post.supply_open():
				reward.fuel=1
				if active.kind in ["search","seal","isolate"]: reward.meds=1
				else: reward.parts=2
		if not c.is_empty() and active.kind!="draft" and not (active.kind=="cargo" and grade==2):
			ExpeditionManager.adjust_community_trust(c.id,5 if grade==3 else 2)
	var before:=EconomyManager.get_all()
	EconomyManager.add_bundle(reward)
	var received:={}
	var full:=false
	for key in reward:
		var count:int=EconomyManager.get_amount(key)-before[key]
		if count>0: received[key]=count
		if count<reward[key]: full=true
	post.notice=["","Разведданные","Выполнено","С поощрением"][grade]+" · "+outcome
	if grade>=2: post.notice+=" · +1 талон"
	if not received.is_empty(): post.notice+=" · "+EconomyManager.format_bundle(received)
	if full: post.notice+=" · Лимит склада"
	log_event(active.title+" — "+post.notice)
	if grade>=2: active={}
	grade=0
	post.inspected=false
	refresh(post)
