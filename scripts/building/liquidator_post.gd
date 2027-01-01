extends BuildingFloor

const P := preload("res://scripts/expedition/interior_parts.gd")
const PROP := preload("res://scripts/visual/prop_visual.gd")
const UNIFORM := "wall_base_hallway_teal_1"
const NAMES := ["Кирилл","Юра","Федя","Рустам","Игорь","Антон","Денис","Слава","Гена","Вадим","Егор","Володя"]
const TRADES := ["электрик","слесарь","кладовщик","сварщик"]
var orders := preload("res://scripts/expedition/service_orders.gd").new()
var pending_cleanup: Array[String] = []
var beds := 6
var drafted := 0
var dispatch: Array[ResidentController] = []
var cleaning: Array[ResidentController] = []
var sludge := 3
var deadline := 2
var target := ""
var inspected := false
var surveyed := false
var credit := 0
var sites: Array[Dictionary] = []
var route := 0
var dispatch_floor := ""
var alarm_in := 0
var cycle_left := 180.0
var rng := RandomNumberGenerator.new()
var notice := ""
var board
var door: StaticBody3D
var player: PlayerController
const SURFACE := preload("res://scripts/building/base_surface.gd")
var guests: Array[ResidentData] = []
var dirty_floor := ""
var radio_device
var known_radio: Dictionary = {}
var radio_check := 0.0

func settle(c: Dictionary, guest: ResidentData) -> void:
	if guest not in guests or c.status!="active" or c.attitude=="hostile": return
	c.people.append({"id":str(c.id)+":guest"+str(c.people.size()), "name":guest.resident_name, "profession":guest.work_specialty, "alive":true, "sick":false, "away":false})
	guests.erase(guest)
	ExpeditionManager.adjust_community_trust(c.id,3)
	notice = guest.resident_name+" принят в "+c.title


class Point extends InteractableBase:
	var post
	var action: String
	func get_prompt_text() -> String:
		return "[SPACE] "+display_name
	func interact(_actor: Node3D) -> void:
		post.use(action)

func _ready() -> void:
	systems_enabled = false
	super._ready()
	add_to_group("building_floors")
	GameManager.service_post = self
	rng.seed = int(GameManager.current_floor_id)
	alarm_in = rng.randi_range(3,5)
	player = get_parent().get_parent().get_node("Player")
	sites = ExpeditionManager.get_floor_destinations()
	for site in sites:
		if ExpeditionManager.get_floor_communities(site.floor_number).any(func(c): return c.known and c.attitude=="friendly"):
			sites.erase(site)
			sites.push_front(site)
			break
	target = sites[0].floor_number
	dirty_floor = target
	_build_post()
	for i in 2: recruit()
	GameManager.phase_changed.connect(_phase)
	ExpeditionManager.expedition_started.connect(_depart)
	ExpeditionManager.expedition_ended.connect(_returned)
	board = load("res://scripts/ui/service_board.gd").new()
	board.post = self
	get_parent().get_parent().add_child.call_deferred(board)
	call_deferred("_start")

func _start() -> void:
	EconomyManager.quota_active = false
	orders.refresh(self)
	sync_radio(true)

func sync_radio(announce := false) -> void:
	if not is_instance_valid(board) or not is_instance_valid(radio_device): return
	var next := {}
	var fresh := false
	for task in orders.offers:
		next[task.id] = true
		if not known_radio.has(task.id) and not board.radio_seen.has(task.id): fresh = true
	known_radio = next
	if orders.grade == 0: board._prune_seen()
	var waiting: bool = orders.grade > 0 or not board.unread_id().is_empty()
	radio_device.set_pending(waiting, announce and fresh and waiting)

func _slab(at: Vector3, size: Vector3, kind: String) -> void:
	P.solid(self,at,size)
	var tile := P.part(self,at,size,P.STEEL)
	tile.material_override = SURFACE.floor_material(kind)

func _wall(x: float,z: float,w: float,d: float,cutaway := true) -> void:
	P.wall(self,Vector3(x,1.45,z),Vector3(w,2.9,d),UNIFORM,cutaway)

func _point(action: String,title: String,at: Vector3,size: Vector3,model: String) -> Point:
	var obj := Point.new()
	obj.name = action
	obj.action = action
	obj.post = self
	obj.display_name = title
	obj.position = at
	add_child(obj)
	P.collision(obj,size).position.y = size.y/2
	if action == "radio":
		var desk := preload("res://scripts/ui/menu_prototype/geometry.gd")
		var metal := desk.material(Color("465246"), preload("res://assets/ui/menu_prototype/metal.png"))
		desk.bevel_box(obj, Vector3(0,0.53,0), Vector3(size.x,0.12,size.z), metal, 0.025)
		for x in [-0.78, 0.78]:
			desk.box(obj, Vector3(x,0.25,0), Vector3(0.09,0.50,0.72), metal)
		radio_device = preload("res://scripts/visual/post_radio.gd").new()
		radio_device.position = Vector3(-0.10,0.59,-0.09)
		obj.add_child(radio_device)
	elif not PROP.mount(obj,model,Vector3.UP*size.y/2,size):
		P.part(obj,Vector3.UP*size.y/2,size,P.STEEL)
	P.label(obj,Vector3.UP*(size.y+0.22),title,4)
	return obj

func _bunk(index: int) -> void:
	var pos := Vector3(3.75,0,-2.6+index*1.45)
	P.solid(self,pos+Vector3.UP,Vector3(2.05,2,0.85))
	for x in [-0.98,0.98]:
		for z in [-0.4,0.4]:
			P.part(self,pos+Vector3(x,1,z),Vector3(0.05,2,0.05),P.STEEL)
	for h in [0.38,1.53]:
		P.part(self,pos+Vector3.UP*h,Vector3(2.04,0.08,0.88),P.STEEL)
		P.part(self,pos+Vector3.UP*(h+0.11),Vector3(1.98,0.14,0.82),Color("737358"))
		P.part(self,pos+Vector3(0.7,h+0.23,0),Vector3(0.46,0.1,0.74),P.IVORY)

func _build_post() -> void:
	_slab(Vector3(0,-0.2,0),Vector3(10,0.4,7),"living")
	_slab(Vector3(0,-0.2,5.5),Vector3(10,0.4,4),"hall")
	for x in [-5,5]: _wall(x,2,0.2,11,true)
	for z in [-3.5,7.5]: _wall(0,z,10,0.2,true)
	_wall(-4.1,3.5,1.8,0.2)
	_wall(1.9,3.5,6.2,0.2)
	_wall(0,-2.05,0.16,2.9)
	_wall(0,2.05,0.16,2.9)
	for i in 3: _bunk(i)
	_point("hatch","Гермодверь",Vector3(-3.45,0,3.5),Vector3(0.36,1.3,0.44),"bunker_fusebox")
	door = P.solid(self,Vector3(-2.2,1.3,3.5),Vector3(2,2.6,0.16))
	P.part(door,Vector3.ZERO,Vector3(2,2.6,0.16),P.STEEL)
	_point("radio","Рация · принять вызов",Vector3(-3.7,0,-2.8),Vector3(1.9,1.15,0.92),"custom_console")
	_point("store","Полка снабжения",Vector3(1.3,0,2.55),Vector3(0.92,1.65,1.05),"bunker_shelf")
	_point("people","Доска смены · бойцы",Vector3(1.0,0,-0.1),Vector3(1.05,1.65,0.35),"bunker_shelf")
	_point("clean","Хозшкаф · уборка",Vector3(-4.45,0,-0.55),Vector3(0.68,1.65,0.70),"bunker_shelf")
	_point("locker","Оружейный шкаф",Vector3(-4.45,0,1.5),Vector3(0.85,1.97,1.25),"bunker_locker")
	_point("bench","Верстак · снаряжение",Vector3(1.45,0,-2.85),Vector3(2.1,1,1),"custom_workbench")
	var bench := ApartmentSlot.new()
	bench.built_type = "armory"
	add_child(bench)
	_point("lift","Лифт · вылазка",Vector3(-2.2,0,6.95),Vector3(2.6,2.7,0.8),"bunker_locker")
	_point("block","Домофон · жилые блоки",Vector3(4.5,0,5.3),Vector3(0.65,1.3,1.25),"custom_console")
	for x in [-2.5,2.5,0]:
		var light := OmniLight3D.new()
		light.position = Vector3(x,2.55,5.4 if x==0 else 0)
		light.omni_range = 6
		light.light_color = Color("e8cd99" if x!=0 else "acc8c3")
		light.light_energy = 1.3
		add_child(light)

func _process(_delta: float) -> void:
	radio_check -= _delta
	if radio_check <= 0.0:
		radio_check = 0.5
		sync_radio(true)
	if not is_instance_valid(player) or ExpeditionManager.is_expedition_active: return
	var cam := get_viewport().get_camera_3d()
	if not cam: return
	var local := to_local(player.global_position)
	var bounds := Rect2(-5,3.5,10,4) if local.z>=3.5 else Rect2(-5 if local.x<0 else 0,-3.5,5,7)
	SURFACE.update_wall_fade(player.global_position,cam.global_basis.z,Rect2(bounds.position+Vector2(global_position.x,global_position.z),bounds.size))

func use(action: String) -> void:
	if GameManager.is_game_over or ExpeditionManager.is_expedition_active: return
	if action=="hatch":
		if GameManager.is_samosbor_active(): return
		var shape := door.get_child(0) as CollisionShape3D
		shape.set_deferred("disabled",not shape.disabled)
		door.get_child(1).visible = shape.disabled
		get_node("hatch").display_name = "Открыть гермодверь" if shape.disabled else "Закрыть гермодверь"
		get_node("hatch")._notify_prompt_updated()
	elif action == "radio":
		if not get_tree().paused and not DialogueManager.is_dialogue_active: board.open("radio", null, true)
	elif action in ["bench","locker"]:
		Armory.open_bench()
	else:
		board.open(action)

# Keyboard shortcut is local to the same physical terminals as interaction.
func open_nearby_menu() -> bool:
	if not is_instance_valid(player) or ExpeditionManager.is_expedition_active:
		return false
	var nearest: Point
	var distance := 2.25
	for child in get_children():
		if child is Point and child.action in ["radio","people","store","clean","block","lift"]:
			var d: float = child.global_position.distance_to(player.global_position)
			if d < distance:
				nearest = child
				distance = d
	if nearest == null:
		return false
	if nearest.action == "radio":
		board.open("radio")
	else:
		use(nearest.action)
	return true

func open_person(person: ResidentController) -> void:
	if is_instance_valid(board) and not ExpeditionManager.is_expedition_active and not GameManager.is_game_over:
		board.open("people",person)

func crew() -> Array[ResidentController]:
	var result: Array[ResidentController] = []
	for child in get_children():
		if child is ResidentController and child.has_meta("conscript") and not child.is_queued_for_deletion(): result.append(child)
	return result

func recruit(person: Dictionary={}) -> void:
	if crew().size()+1>=beds:
		notice = "Нет свободных коек."
		return
	var r := preload("res://scenes/resident.tscn").instantiate() as ResidentController
	var data := ResidentData.new()
	data.resident_name = NAMES[drafted%NAMES.size()]+(" №%d"%drafted if drafted>=NAMES.size() else "")
	data.default_dialogue_id = "post_conscript"
	data.role_title = TRADES[drafted%4]+(" · по призыву" if drafted%2 else " · доброволец")
	data.field_skill = ["electric","mechanic","none","mechanic"][drafted%4]
	if not person.is_empty():
		data.resident_name = person.name
		data.role_title = "Призван · "+str(person.name)
		data.work_specialty = person.profession
		data.field_skill = "mechanic" if person.profession=="workshop" else "none"
	r.data = data
	r.set_meta("conscript",true)
	var used := []
	for other in crew(): used.append(other.get_meta("place"))
	var i := 0
	while i in used: i+=1
	r.set_meta("place",i)
	r.position = [Vector3(-1.4,0.1,-1.9),Vector3(1.8,0.1,1),Vector3(2,0.1,-1),Vector3(-3.8,0.1,-0.3),Vector3(1,0.1,2.6),Vector3(-0.8,0.1,1.2),Vector3(-3.7,0.1,2.8)][i]
	add_child(r)
	r.collision_layer = 0
	r.set_home(r.global_position)
	Armory.ensure(data.resident_name)
	P.label(r,Vector3.UP*2.05,data.resident_name,6)
	drafted+=1
	notice = "На пост прибыл "+data.resident_name

func send_cleaners(team: Array) -> void:
	if not cleaning.is_empty() or team.is_empty() or sludge<=0: return
	for r in team:
		if not crew().has(r) or not r.can_join_expedition() or team.count(r)!=1: return
	for r in team:
		dispatch.erase(r)
		cleaning.append(r)
		r.set_meta("cleaning",r.interactable.collision_layer)
		r.interactable.collision_layer = 0
		r.set_on_expedition(true)
	notice = "Уборка началась. За цикл каждый уберёт один участок."

func _depart(_title: String) -> void:
	dispatch_floor = ExpeditionManager.current_destination
	surveyed = false
	orders.start(self)

func check_patrol() -> void:
	if orders.field==null: return
	var sector := ExpeditionManager.active_sector
	var squad := ExpeditionManager.squad_manager
	if not is_instance_valid(sector) or not is_instance_valid(squad): return
	var leader := squad.get_active_leader()
	if not is_instance_valid(leader): return
	orders.field.update(leader)
	if surveyed or orders.active.kind!="survey": return
	var room := sector._room_at(leader.global_position)
	if room and room != sector._entry_room:
		surveyed = true
		EconomyManager.status_message.emit("Отсек осмотрен. Вернитесь на пост для рапорта.")

func _returned() -> void:
	orders.field=null
	dispatch_floor = ""
	cycle()
	dispatch=dispatch.filter(func(r): return is_instance_valid(r) and r.can_join_expedition())
	if not orders.return_message.is_empty():
		notice=orders.return_message+(" · "+notice if notice!=orders.return_message else "")
		orders.return_message=""

func cycle() -> void:
	if GameManager.current_phase!=GameManager.Phase.DAY or GameManager.is_game_over: return
	cycle_left = 180
	alarm_in -= 1
	if alarm_in<=0:
		alarm_in = rng.randi_range(3,5)
		GameManager._advance_phase()
	else:
		GameManager._start_new_day()

func _phase(phase: int,_day: int) -> void:
	if phase==GameManager.Phase.SAMOSBOR:
		orders.shock(self)
		if not ExpeditionManager.is_expedition_active:
			var p := to_local(player.global_position)
			if p.z>3.5:
				GameManager.trigger_game_over("Самосбор застал командира за гермодверью.")
				return
		door.get_child(0).set_deferred("disabled",false)
		door.get_child(1).show()
		get_node("hatch").display_name = "Открыть гермодверь"
		return
	if phase!=GameManager.Phase.DAY: return
	for r in crew():
		if not r.on_expedition and not r.has_meta("armory_shift"):
			r.fatigue = maxi(0,r.fatigue-20)
	if not ExpeditionManager.is_expedition_active:
		player.heal(12)
	if sludge>0:
		sludge = maxi(0,sludge-cleaning.size())
		deadline-=1
		if sludge==0:
			for r in cleaning:
				r.interactable.collision_layer = r.get_meta("cleaning")
				r.remove_meta("cleaning")
				r.set_on_expedition(false)
			cleaning.clear()
			notice = "Проход очищен. Бригада вернулась."
			credit+=1
			if not pending_cleanup.is_empty(): add_cleanup(pending_cleanup.pop_front())
		elif deadline<=0:
			notice = "Слизь перекрыла подвоз. Снабжение задержано."
			for c in ExpeditionManager.get_floor_communities(dirty_floor):
				ExpeditionManager.adjust_community_trust(c.id,-2)
	# Emergency stock cannot accumulate by waiting.
	var reserve:={}
	var minimum:={"fuel":2,"ammo":4}
	for key in minimum:
		var deficit:int=minimum[key]-EconomyManager.get_amount(key)
		if deficit>0: reserve[key]=deficit
	if not reserve.is_empty(): EconomyManager.add_bundle(reserve)


	orders.tick(self)

func supply_open() -> bool:
	if sludge>0 and deadline<=0: return false
	for c in ExpeditionManager.communities.values():
		if c.known and c.route_open and c.status=="active" and c.attitude!="hostile" and not c.get("breach",false):
			return true
	return false

const SHIPMENT:={"ammo":8,"fuel":3}

func requisition(key: String) -> void:
	if credit<1 or not SHIPMENT.has(key) or not supply_open(): return
	if EconomyManager.get_amount(key)+SHIPMENT[key]>EconomyManager.get_storage_cap():
		notice="Не хватает места под всю партию"
		return
	credit-=1
	EconomyManager.add_bundle({key:SHIPMENT[key]})
	notice="Доставлено · "+EconomyManager.format_bundle({key:SHIPMENT[key]})

func add_cleanup(number: String) -> void:
	if sludge>0:
		if number==dirty_floor: sludge+=2
		elif number not in pending_cleanup: pending_cleanup.append(number)
		return
	dirty_floor=number
	sludge=rng.randi_range(2,4)
	deadline=2

func report() -> void:
	orders.report(self)
