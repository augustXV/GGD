extends RefCounted

const PROGRAM := preload("res://scripts/expedition/worksite_plan.gd")
const P := preload("res://scripts/expedition/interior_parts.gd")
const PROP := preload("res://scripts/visual/prop_visual.gd")
const D := preload("res://scripts/building/room_dressing.gd")
const LOG := preload("res://scripts/expedition/shift_log.gd")
const FIND := preload("res://scripts/expedition/field_supplies.gd")
const STORIES := {
	"canteen":["Тетрадь буфетчицы","«С вечера накрыла на шестерых. Утром убрала пять приборов. Шестой оставлю».","food"],
	"dispatch":["Журнал вызовов","«Квартира 86 третий раз просит открыть дверь. На этом участке нет восемьдесят шестой».","parts"],
	"clinic":["Карта осмотра","«Бинтов хватило на двоих. Остальным велела рвать простыни и ждать у стены».","meds"],
	"beds":["Лист переселения","«Детские койки перенести подальше от решёток. Ночью оттуда зовут по именам».","food"],
	"sort":["Накладная № 71","«Возвращённые посылки не вскрывать. Если стучат изнутри, отнести на грузовой».","parts"],
	"repair":["Наряд слесаря","«Собрали один мотор из трёх. Лишние номера с корпусов спилить до проверки».","parts"],
	"valves":["Журнал давления","«Красный вентиль заварили вчера. Ночью кто-то открыл его вместе со швом».","fuel"],
	"sew":["Ведомость артели","«На рукавах больше не вышивать фамилии. Опять пришли за чужими робами».","parts"],
	"guard":["Постовая книга","«После второй сирены никому не открывать. Даже если за дверью стою я».","ammo"],
	"filter":["Акт выбраковки","«Сняли с фильтра три слоя нароста. К концу смены он снова упёрся в крышку».","meds"],
	"seed":["Бирка рассады","«Крайний лоток растёт без света. Землю из него в жилой блок не выдавать».","food"],
	"cast":["Акт приёмки","«В плите слышно дыхание. Мастер написал, что это воздух в замесе».","parts"],
	"freeze":["Лист оттайки","«Дежурного не будить. Одеяло примёрзло к полу, под ним ещё тепло».","fuel"],
}
const OTHER_SHIFT := {
	"canteen":"«Суп выдать в бидоны. После вчерашнего в зале никто не садится спиной к раздаче».",
	"dispatch":"«Связь с нижними восстановили. Они всё ещё принимают заявки за март».",
	"clinic":"«В процедурной теперь спят. Перевязки до отбоя у второго умывальника».",
	"beds":"«Койку у прохода оставить пустой. Петров ходит в третью смену, его опять выписали по ошибке».",
	"sort":"«В мешке с бельём нашли ключи от всего крыла. Передал старшей под расписку».",
	"repair":"«Дрель вернуть в бытовку. Кто опять сверлил со стороны шахты, у того вычту за свёрла».",
	"valves":"«На время обхода воду перекрыл. Стук в трубах перешёл на обратку».",
	"sew":"«Выдали сорок левых рукавиц. Правые обещают следующим подъёмником».",
	"guard":"«Сменщик пришёл без пропуска. Сидим по разные стороны двери, играем в города».",
	"filter":"«Запасные кассеты ушли наверх. До пятницы дышать через старые».",
	"seed":"«Первую зелень отдали в ясли. Вторую смена съела прямо с грядки».",
	"cast":"«На торце опять отпечатки пальцев. Форму до утра взял под охрану мастер».",
	"freeze":"«Ключ от сушилки отогреть в ладонях. Кипятком не лить, замок уже один раз меняли».",
}
const THEMES := {
	"gallery":["dispatch","canteen","beds"],
	"workshop":["repair","sew","repair"],
	"storage":["sort"],
	"service":["valves","repair","dispatch"],
	"ruins":["beds","clinic","guard"],
	"mold":["filter","clinic","filter"],
	"cold":["freeze","clinic","valves"],
	"atrium":["dispatch","canteen","guard"],
}
const BIOMES := {
	"BETONVOROT_BIOME":["cast","guard","repair","sort"],
	"FROST_CONDENSER_BIOME":["freeze","valves","repair","clinic"],
	"SANTEKH_BIOME":["valves","repair","dispatch","sew"],
	"GREENHOUSE":["seed","filter","sort","clinic"],
	"LIFT_SHAFT_BIOME":["repair","guard","sort","dispatch"],
	"CONTAMINATED":["filter","clinic","guard","beds"],
	"QUIET_DEN":["beds","canteen","sew","dispatch"],
}

var rng: RandomNumberGenerator
var partitions: Array[Rect2] = []
var panels: Array[Rect2] = []
var reserved: Array[Rect2] = []
var site: Node3D
var history: Dictionary
var address: String
var areas: Array[Dictionary] = []

# A full work bay costs two places. Rows and wall units share the rest of the room.
func _add_area(side: Vector2, start: Vector2, end: Vector2, notch: Vector2, kind: String, profile: Dictionary, annex := false) -> void:
	var space := Rect2(start,end-start).get_area()-notch.x*notch.y
	areas.append({"side":side,"start":start,"end":end,"notch":start+notch,"kind":kind,
		"incident":profile.get("incident","shift"),"pattern":profile.annex_pattern if annex else profile.pattern,
		"equipment":[kind] if annex else profile.equipment,
		"left":maxi(2,ceili(space/float(profile.spacing))), "bays":0})

func _area_at(pos: Vector2) -> Dictionary:
	for area in areas:
		var p: Vector2 = pos*area.side
		if p.x<area.start.x or p.y<area.start.y or p.x>area.end.x or p.y>area.end.y:
			continue
		if p.x>=area.notch.x or p.y>=area.notch.y:
			return area
	return {}

func _reserve(center: Vector2, size: Vector2) -> void:
	reserved.append(Rect2(center-size/2,size))

func _obstacles(room: ModularRoom, interior: Node3D, landmark: bool) -> void:
	# The same map is used for every seed, independent of when physics/navmesh syncs.
	for node in interior.find_children("*","CollisionShape3D",true,false):
		var shape := node as CollisionShape3D
		if not shape.shape is BoxShape3D:
			continue
		var local := room.global_transform.affine_inverse()*shape.global_transform
		var size := (shape.shape as BoxShape3D).size
		var bounds := local*AABB(-size/2,size)
		var rect := Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z)
		reserved.append(rect)
		if size.y >= 2 and minf(rect.size.x,rect.size.y)<0.65:
			if maxf(rect.size.x,rect.size.y)>=5.8:
				partitions.append(rect)
			if maxf(rect.size.x,rect.size.y)>=1.4:
				panels.append(rect)
	for stall: Node3D in interior.get_children():
		if stall.is_in_group("hall_stalls"):
			_reserve(Vector2(stall.position.x,stall.position.z),Vector2(12.5,11))
	_reserve(Vector2(-9.5,9.5),Vector2(2.8,2.8))
	if room.has_meta("changed_after_samosbor"):
		_reserve(Vector2(-8,10),Vector2(2.8,2.8))
		_reserve(Vector2(-9,12),Vector2(7,3))
	if room.get_meta("room_style") in ["service","cold","mold","storage","ruins"]:
		_reserve(Vector2(8,-7),Vector2(2.8,2.8))
	if room.has_meta("incident"):
		_reserve(Vector2(13.8,13 if room.get_meta("incident")=="Привал смены" else 10),Vector2(2.8,2.8))
	# Taking a find must not release a new furniture slot on the return visit.
	for point in [Vector2(-7,-2.8),Vector2(10.5,6.5)]:
		_reserve(point,Vector2(0.8,0.8))
	if room.grid_size.x>1:
		for x in [3,39]:
			for z in [3,39]:
				_reserve(Vector2(x,z),Vector2(3.6,3.6))
		_reserve(Vector2(21,14),Vector2(4,4))
	if landmark:
		_reserve(Vector2(room.grid_size-Vector2i.ONE)*21,Vector2(20,20))

func _fits(center: Vector2, size: Vector2, support_wall: Rect2) -> bool:
	var footprint := Rect2(center-size/2,size)
	for other in reserved:
		if other != support_wall and footprint.grow(0.67).intersects(other):
			return false
	return true

func populate(room: ModularRoom, interior: Node3D, style: String, seed_value: int, key: String, memory: Dictionary, landmark: bool) -> void:
	if room.has_meta("flat_count") or room.has_meta("community_id"):
		return
	address = key+"/shift"
	history = memory
	rng = D.rng_for(seed_value,address)
	_obstacles(room,interior,landmark)
	for corridor: Rect2 in room.get_meta("inner_corridors",[]):
		reserved.append(corridor)
	for door: Rect2 in room.get_meta("inner_doors",[]):
		reserved.append(door)
	for zone: Dictionary in room.get_meta("inner_zones",[]):
		zone.profile["incident"] = zone.get("incident","shift")
		_add_area(zone.side,zone.start,Vector2(zone.side_cut,zone.cut),zone.step,zone.activity,zone.profile)
		if zone.cut<20:
			_add_area(zone.side,Vector2(zone.start.x,15.25 if zone.corridor else zone.cut),Vector2.ONE*20.7,Vector2.ZERO,zone.profile.annex,zone.profile,true)
		if zone.side_cut<20:
			_add_area(zone.side,Vector2(zone.side_cut,zone.start.y),Vector2.ONE*20.7,Vector2.ZERO,zone.profile.annex,zone.profile,true)
	for area in areas:
		reserved.append_array(PROGRAM.aisles(area,room.get_meta("inner_targets",[])))
	var biome: String = room.get_meta("floor_biome","")
	var kinds: Array = THEMES.get(style,THEMES.gallery)
	var primary: String = kinds[0]
	if style in ["gallery","atrium","workshop","ruins"] and rng.randf()<0.4:
		primary = kinds[1]
	var support: String = kinds[mini(2,kinds.size()-1)]
	if BIOMES.has(biome) and style!="storage":
		support = BIOMES[biome][0]
		if landmark or style in ["gallery","atrium"]:
			primary = support
			support = kinds[0]
	room.set_meta("occupation",primary)
	var middle := Vector2(room.grid_size-Vector2i.ONE)*21
	# Reserve both directions of travel, even when a socket is currently sealed.
	for x in room.grid_size.x:
		_reserve(Vector2(x*42,middle.y),Vector2(5.2,room.grid_size.y*42))
	for z in room.grid_size.y:
		_reserve(Vector2(middle.x,z*42),Vector2(room.grid_size.x*42,5.2))
	var faces: Array[Rect2] = []
	var walls := room.get_node_or_null("Walls")
	if walls:
		for slab in walls.get_children():
			if slab is CSGBox3D:
				var bounds: AABB = (room.global_transform.affine_inverse()*slab.global_transform)*AABB(-slab.size/2,slab.size)
				faces.append(Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z))
	var total := 0
	var logs := 0
	var large := room.grid_size!=Vector2i.ONE
	var start := rng.randi_range(0,maxi(0,faces.size()-1))
	faces = faces.slice(start)+faces.slice(0,start)
	# A long exterior wall can serve several different rooms.
	for wall in partitions+faces:
		var horizontal := wall.size.x>wall.size.y
		var tangent := Vector2.RIGHT if horizontal else Vector2.DOWN
		var normal := Vector2.DOWN if horizontal else Vector2.RIGHT
		if (middle-wall.get_center()).dot(normal)<0:
			normal = -normal
		var internal := partitions.has(wall)
		if internal and (room.has_meta("inner_zones") or absf((middle-wall.get_center()).dot(normal))<4.0):
			normal = -normal
		var face := wall.get_center()+normal*absf(wall.size.dot(normal))*0.5
		var half := wall.size.dot(tangent)*0.5
		var depth := 2.1
		var size := tangent*5.6+normal.abs()*4.2
		var run := 0
		var activity := primary if logs==0 or internal or rng.randf()<0.68 else support
		var offset := -half+3.0
		while offset<=half-3.0:
			var pos := face+tangent*offset+normal*depth
			var area := _area_at(pos)
			if (not areas.is_empty() and (area.is_empty() or area.left<3)) or not _fits(pos,size,wall):
				offset += 0.5
				continue
			var special := logs==0 or (large and total>=12 and logs<2)
			_reserve(pos,size+Vector2.ONE*0.65)
			var secondary := run>0
			if not area.is_empty():
				secondary = area.bays>0
				area.bays += 1
				area.left -= 2
			_build(interior,pos,atan2(normal.x,normal.y),area.get("kind",activity),special,logs,secondary)
			site.set_meta("wall_anchor",face+tangent*offset)
			if special:
				logs += 1
			total += 1
			run += 1
			offset += 6.7
		# Partitioned rooms get their shallow fittings after the working rows.
		if areas.is_empty() and (internal or run==0):
			var narrow := tangent*2.35+normal.abs()*2.0
			offset = -half+1.4
			var fitted := 0
			while offset<=half-1.4 and fitted<2:
				var point := face+tangent*offset
				var pos := point+normal
				if not _fits(pos,narrow,wall):
					offset += 0.4
					continue
				_reserve(pos,narrow)
				_strip(interior,pos,atan2(normal.x,normal.y),activity,point,fitted)
				total += 1
				fitted += 1
				offset += 3.1
		if total >= (44 if large else 22) and logs>0:
			break
	room.set_meta("worksites",total)
	var fixtures := 0
	var find_placed := false
	for area in areas:
		var added := _rows(interior,area)
		area.left -= added
		fixtures += added
		if added>0 and area.kind in ["repair","clinic","dispatch","sew","canteen","valves"]:
			var light := OmniLight3D.new()
			light.position = Vector3(0,2.1,0)
			light.light_color = Color("bddacb") if area.kind in ["clinic","valves"] else Color("ffd19a")
			light.light_energy = 0.94
			light.omni_range = 6.6
			light.distance_fade_enabled = true
			light.distance_fade_begin = 22
			site.add_child(light)
			if not site.has_meta("compact") and area.kind not in ["repair","valves","clinic"]:
				_detail("bunker_lamp",Vector3(0.86,0.83,-0.35),Vector3(0.21,0.39,0.24))
		if not find_placed and added>0:
			var drop := site.position+site.basis.z*1.04
			var center := Vector2(drop.x,drop.z)
			if _fits(center,Vector2(0.7,0.7),reserved[-1]):
				_reserve(center,Vector2(0.7,0.7))
				FIND.place(interior,drop+Vector3.UP*0.04,STORIES[site.get_meta("activity")][2],address+"/row",history)
				find_placed = true
	var nests: Array[Dictionary] = []
	for zone in areas:
		# Test the actual furnished room, not a navigation mesh from the previous bake.
		var best := Vector2.ZERO
		var score := -1.0
		for x in range(int(zone.start.x)+2,int(zone.end.x)):
			for z in range(int(zone.start.y)+2,int(zone.end.y)):
				if x<zone.notch.x+1 and z<zone.notch.y+1:
					continue
				var point: Vector2 = Vector2(x,z)*zone.side
				var distance := point.distance_to(zone.start*zone.side)
				if distance>score and _fits(point,Vector2(1.05,1.05),Rect2()):
					best = point
					score = distance
		if score>0:
			nests.append({"position":Vector3(best.x,0.1,best.y),"activity":zone.kind,"incident":zone.incident})
	if not nests.is_empty():
		room.set_meta("patrol_sites",nests)
		for nest in nests:
			_reserve(Vector2(nest.position.x,nest.position.z),Vector2(2,2))
	if room.has_meta("inner_zones") or room.has_meta("gallery_axis"):
		fixtures += _line_walls(room,interior,faces)
	room.set_meta("floor_fixtures",fixtures)

# Parallel rows follow the long dimension of each room, stopping at doors and work areas.
func _rows(parent: Node3D, area: Dictionary) -> int:
	if area.left<=0: return 0
	var start: Vector2 = area.start
	var end: Vector2 = area.end
	var kind: String = area.kind
	var span := end-start
	var across := span.x>=span.y
	var along := Vector2.RIGHT if across else Vector2.DOWN
	var normal := Vector2.DOWN if across else Vector2.RIGHT
	var length := span.dot(along)
	var width := span.dot(normal)
	var limit := maxi(1,area.left-1)
	var count := 0
	var footprint := along*2.25+normal*1.36
	for station: Vector3 in PROGRAM.stations(length,width,area.pattern):
		var center := start+along*station.x+normal*station.y
		for offset: Vector2 in [Vector2.ZERO,Vector2(0.8,0),Vector2(-0.8,0),Vector2(0,0.76),Vector2(0,-0.76)]:
			var local := center+along*offset.x+normal*offset.y
			if (local-start).dot(normal)<0.83 or (end-local).dot(normal)<0.83:
				continue
			if local.dot(along)-start.dot(along)<1.35 or end.dot(along)-local.dot(along)<1.35:
				continue
			if local.x<area.notch.x+footprint.x/2 and local.y<area.notch.y+footprint.y/2:
				continue
			var pos: Vector2 = local*area.side
			if not _fits(pos,footprint,Rect2()):
				continue
			_reserve(pos,footprint+Vector2.ONE*0.55)
			var front: Vector2 = normal*area.side*station.z
			var equipment: String = area.equipment[count%area.equipment.size()]
			island(parent,Vector3(pos.x,0,pos.y),atan2(front.x,front.y),equipment,count,false)
			count += 1
			if count>=limit:
				return count
			break
	if count==0:
		# A compact unit can fit between door approaches. Wall fittings follow separately.
		for i in range(1,int(length)):
			for j in range(1,int(width)):
				var local := start+along*i+normal*j
				if local.x<area.notch.x+0.6 and local.y<area.notch.y+0.6:
					continue
				var pos: Vector2 = local*area.side
				var size := Vector2(1.1,1.1)
				if not _fits(pos,size,Rect2()):
					continue
				_reserve(pos,size)
				site = Node3D.new()
				site.name = "Compact_"+kind
				site.position = Vector3(pos.x,0,pos.y)
				site.rotation.y = atan2(-area.side.x,0) if across else (PI if area.side.y>0 else 0.0)
				parent.add_child(site)
				site.add_to_group("room_equipment")
				site.set_meta("activity",kind)
				site.set_meta("compact",true)
				var tools := {"clinic":"bunker_medkit","beds":"retro_pillow","freeze":"retro_kettle","sort":"bunker_carton",
					"guard":"bunker_ammo_crate","cast":"custom_debris","filter":"bunker_gas_mask","seed":"dining_basin",
					"valves":"bunker_valve","repair":"bunker_toolbox","dispatch":"bunker_radio","sew":"custom_sewing","canteen":"dining_teapot"}
				var desk := kind in ["dispatch","sew","canteen","repair","valves"]
				_fixture("custom_workbench" if desk else "bunker_footlocker",0,0,Vector3(1.04,0.76,0.87))
				_detail(tools[kind],Vector3(0,0.76,0),Vector3(0.64,0.35,0.45),0.08)
				return 1
	return count

# Standalone islands use the same equipment as enclosed rooms.
func island(parent: Node3D, at: Vector3, yaw: float, kind: String, index: int, wide: bool) -> void:
	site = Node3D.new()
	site.name = "Row_"+kind
	site.position = at
	site.rotation.y = yaw
	parent.add_child(site)
	site.add_to_group("room_equipment")
	site.set_meta("activity",kind)
	if wide:
		_side_bay(kind,1 if index%2 else -1,false)
	else:
		_equipment(kind,index)

func _equipment(kind: String, index: int) -> void:
	match kind:
		"sort":
			match index%3:
				0:
					_fixture("bunker_shelf",0,0,Vector3(2.12,1.91,0.84))
				1:
					_fixture("bunker_pallet",0,0,Vector3(1.86,0.16,1.12))
					P.solid(site,Vector3(0,0.45,0),Vector3(1.7,0.58,0.92))
					for side in [-1,1]:
						_detail("bunker_crate",Vector3(side*0.44,0.16,0),Vector3(0.82,0.58,0.92))
					_detail("bunker_carton",Vector3(-0.43,0.74,0),Vector3(0.74,0.42,0.65),0.05)
					_detail("bunker_rope",Vector3(0.43,0.74,0),Vector3(0.49,0.13,0.48))
				2:
					_fixture("custom_workbench",0,0,Vector3(2.06,0.91,0.97))
					_detail("bunker_carton",Vector3(-0.5,0.91,0),Vector3(0.74,0.48,0.65))
					_detail("bunker_papers",Vector3(0.42,0.91,0.14),Vector3(0.48,0.04,0.36),0.14)
			for side in [-1,1]:
				P.part(site,Vector3(side*1.1,0.014,0),Vector3(0.05,0.012,1.32),Color("b29450"))
		"guard","cast":
			_fixture("bunker_sandbags",-0.45,0,Vector3(1.28,0.83,0.84))
			_fixture("bunker_ammo_crate" if kind=="guard" else "bunker_crate",0.67,0,Vector3(0.78,0.61,0.85))
			_detail("bunker_gas_mask" if kind=="guard" else "custom_debris",Vector3(0.67,0.61,0),Vector3(0.49,0.32,0.43))
		"freeze":
			_fixture("bunker_cabinet",-0.47,0,Vector3(1.12,1.93,0.87))
			_fixture("bunker_cylinder",0.57,0,Vector3(0.55,1.41,0.55))
			P.part(site,Vector3(0,0.016,0),Vector3(2.2,0.016,1.24),Color("8da5a9"))
			for i in 4:
				var length := rng.randf_range(0.12,0.41)
				P.part(site,Vector3(-0.88+i*0.25,1.93-length/2,0.46),Vector3(0.08,length,0.06),Color("c4dcde"))
		"beds","clinic":
			if index%3==1:
				_fixture("bunker_cabinet" if kind=="clinic" else "bunker_footlocker",0,0,Vector3(1.81,1.32 if kind=="clinic" else 0.63,0.79))
				if kind=="clinic":
					_detail("bunker_medkit",Vector3(0,1.32,0),Vector3(0.56,0.3,0.35))
				else:
					_detail("retro_kettle",Vector3(-0.44,0.63,0),Vector3(0.32,0.32,0.32))
					_detail("bunker_mug",Vector3(0.05,0.63,0.1),Vector3(0.16,0.17,0.15))
				return
			_fixture("bunker_cot",0,0,Vector3(2.19,0.54,1.03))
			P.part(site,Vector3(-0.31,0.575,0),Vector3(1.44,0.07,1.01),P.IVORY if kind=="clinic" else Color("626854"))
			_detail("retro_pillow",Vector3(0.76,0.54,0),Vector3(0.47,0.13,0.72),0.13)
		"seed":
			_fixture("custom_planter",0,0,Vector3(2.2,0.72,1.17))
		"filter":
			for side in [-1,1]:
				_fixture("bunker_barrel_blue" if side==1 else "bunker_barrel_rust",side*0.55,0,Vector3(0.83,1.21,0.83))
			P.part(site,Vector3(0,1.28,0),Vector3(1.28,0.15,0.15),P.STEEL)
			_detail("bunker_valve",Vector3(0,1.35,0),Vector3(0.42,0.21,0.42))
		"valves","repair":
			if index%2==0:
				_fixture("custom_pump" if kind=="valves" else "custom_motor",0,0,Vector3(2.1,1.24,1.15))
			else:
				_wall_unit(kind,index)
			for side: int in [-1,1]:
				P.part(site,Vector3(0,0.016,side*0.65),Vector3(2.23,0.012,0.06),Color("bd964d"))
		_:
			var dining := kind=="canteen"
			if not dining: site.set_meta("reading_light",Vector3(-0.74,1.235,-0.34))
			# One walk-around volume, so the navmesh cannot climb a stool onto the desk.
			P.solid(site,Vector3(0,0.415,0.025),Vector3(2.1,0.83,1.26))
			PROP.mount(site,"dining_table_extended" if dining else "custom_desk",Vector3(0,0.415,-0.2),Vector3(2.1,0.83,0.81))
			_detail("bunker_stool",Vector3(0.38,0,0.43),Vector3(0.46,0.48,0.46))
			if dining:
				_detail("bunker_stool",Vector3(-0.58,0,0.43),Vector3(0.46,0.48,0.46))
			_detail("dining_plate" if dining else "bunker_papers",Vector3(0.41,0.83,-0.18),Vector3(0.42,0.04,0.36),0.12)
			if kind=="sew":
				_detail("custom_sewing",Vector3(-0.56,0.83,-0.2),Vector3(0.77,0.48,0.46))
			elif dining:
				_detail("dining_plate",Vector3(-0.57,0.83,-0.13),Vector3(0.38,0.04,0.34))
				_detail("dining_teapot",Vector3(-0.14,0.83,-0.34),Vector3(0.27,0.23,0.24))
			else:
				_detail("retro_radio",Vector3(-0.58,0.83,-0.16),Vector3(0.4,0.32,0.29))
			_detail("bunker_mug",Vector3(0.8,0.83,0.04),Vector3(0.15,0.18,0.16))

func _strip(parent: Node3D, pos: Vector2, yaw: float, kind: String, anchor: Vector2, index: int) -> void:
	_start_site(parent,pos,yaw,kind)
	site.set_meta("wall_anchor",anchor)
	site.set_meta("narrow",true)
	match kind:
		"canteen","dispatch","beds","sew":
			_fixture("custom_bench",0,-0.54,Vector3(2.25,0.53,0.72))
			if index==0:
				_detail("retro_pillow" if kind=="beds" else "bunker_papers",Vector3(-0.63,0.54,-0.51),Vector3(0.48,0.09,0.32))
		"repair","valves","cast","guard":
			for x in [-0.54,0.54]:
				_fixture("bunker_locker",x,-0.52,Vector3(1.03,1.94,0.79))
		"clinic","filter","freeze":
			_fixture("bunker_cabinet",0,-0.52,Vector3(1.65,1.86,0.79))
		"seed":
			_fixture("custom_planter",0,-0.52,Vector3(2.24,0.78,0.83))
		_:
			_fixture("bunker_shelf",0,-0.52,Vector3(2.22,2.1,0.81))

func _fixture(key: String, x: float, z: float, size: Vector3, yaw := 0.0) -> void:
	var body := P.solid(site,Vector3(x,size.y/2,z),size)
	body.rotation.y = yaw
	if PROP.mount(body,key,Vector3.ZERO,size) and key=="bunker_shelf":
		D.stock_shelf(body,size)

func _detail(key: String, at: Vector3, size: Vector3, yaw := 0.0) -> void:
	D.prop(site,key,at+Vector3.UP*size.y/2,size,yaw)

func _start_site(parent: Node3D, pos: Vector2, yaw: float, kind: String) -> void:
	site = Node3D.new()
	site.name = "Shift_"+kind
	site.position = Vector3(pos.x,0,pos.y)
	site.rotation.y = yaw
	parent.add_child(site)
	site.add_to_group("raid_worksites")
	site.set_meta("activity",kind)

func _build(parent: Node3D, pos: Vector2, yaw: float, kind: String, special: bool, log_index: int, continuation: bool) -> void:
	_start_site(parent,pos,yaw,kind)
	var flip := -1 if rng.randf()<0.5 else 1
	var torn := rng.randf()<0.32
	if not special and (continuation or (areas.is_empty() and rng.randf()<0.64)):
		_side_bay(kind,flip,torn)
		return
	# All templates face +Z. The front strip is reserved for player interaction.
	if special:
		site.set_meta("log_index",log_index)
	var desk := _desk(kind,flip,torn)
	var height: float = desk.height
	var scraps: String = desk.scraps
	if special:
		var entry: Array = STORIES[kind].duplicate()
		if (rng.seed + log_index) % 2 == 0:
			entry[1] = OTHER_SHIFT[kind]
		LOG.new().install(site,Vector3(-flip*0.36,height,0.02),entry,history,address+"/note"+str(log_index))
		FIND.place(site,Vector3(-flip*1.82,0.04,0.98),STORIES[kind][2],address+"/supply"+str(log_index),history)
		var light := OmniLight3D.new()
		site.add_child(light)
		light.position = Vector3(0,2.36,-0.62)
		light.light_color = Color("a4cec6") if kind in ["clinic","freeze","filter"] else Color("ffca84")
		light.light_energy = 1.28
		light.omni_range = 6.2
		light.distance_fade_enabled = true
		light.distance_fade_begin = 26
		_detail("bunker_lamp",Vector3(-flip*0.92,height,-0.42),Vector3(0.23,0.4,0.23))
	elif kind in ["beds","canteen","freeze"]:
		_detail("dining_plate",Vector3(-flip*0.48,height,-0.18),Vector3(0.32,0.048,0.32))
		_detail("dining_mug",Vector3(-flip*0.81,height,-0.36),Vector3(0.16,0.18,0.16))
	else:
		_detail("bunker_papers",Vector3(-flip*0.52,height,-0.12),Vector3(0.46,0.033,0.34),rng.randf_range(-0.35,0.35))
	if torn:
		D.litter(site,Vector3(-0.63,0.005,0.75),scraps,rng,3)
		P.scuff(site,Vector3(0.17,0.01,0.87),rng,3)
	else:
		_detail("bunker_mug" if scraps=="home" else "retro_can",Vector3(0,height,-0.51),Vector3(0.15,0.17,0.15))

func _desk(kind: String, flip: int, torn: bool) -> Dictionary:
	var desk := "custom_workbench"
	var height := 0.94
	var tool := "bunker_toolbox"
	var tool_size := Vector3(0.55,0.28,0.32)
	var scraps := "utility"
	match kind:
		"canteen":
			desk = "dining_table_extended"
			height = 0.79
			tool = "dining_samovar"
			tool_size = Vector3(0.38,0.56,0.36)
			_fixture("retro_oven",flip*1.95,-1.27,Vector3(0.87,1.09,0.81))
			_fixture("dining_chair",-flip*1.61,-0.38,Vector3(0.53,0.93,0.56),flip*PI/2)
			_detail("dining_pot",Vector3(flip*1.95,1.09,-1.27),Vector3(0.44,0.23,0.38))
			scraps = "home"
		"beds","clinic","freeze":
			desk = "bunker_table"
			height = 0.81
			tool = "bunker_medkit" if kind=="clinic" else "retro_kettle"
			_fixture("bunker_cot",flip*1.84,-0.63,Vector3(2.35,0.57,0.99),PI/2)
			_detail("retro_pillow",Vector3(flip*1.84,0.57,-1.39),Vector3(0.76,0.19,0.47))
			P.part(site,Vector3(flip*1.84,0.615,-0.26),Vector3(0.96,0.095,1.22),Color("696f66") if kind!="freeze" else Color("a4b8bb"))
			_fixture("bunker_cabinet" if kind=="clinic" else "bunker_footlocker",-flip*1.98,-1.3,Vector3(1,1.72 if kind=="clinic" else 0.61,0.7))
			if kind=="freeze":
				for i in 5:
					P.part(site,Vector3(flip*1.33,0.45,-0.88+i*0.21),Vector3(0.054,rng.randf_range(0.18,0.41),0.06),Color("bcd2db"))
			scraps = "damaged" if torn else "home"
		"sort":
			_fixture("bunker_shelf",-flip*1.89,-1.5,Vector3(1.49,1.96,0.79))
			_fixture("bunker_pallet",flip*1.9,-0.88,Vector3(1.36,0.15,1.18))
			for i in rng.randi_range(2,4):
				_detail("bunker_carton",Vector3(flip*1.9+(i%2-0.5)*0.6,0.15+floori(i/2.0)*0.43,-0.89),Vector3(0.58,0.43,0.77),rng.randf_range(-0.04,0.04))
			tool = "bunker_carton"
		"guard","dispatch":
			desk = "custom_desk"
			height = 0.83
			tool = "bunker_radio"
			tool_size = Vector3(0.52,0.33,0.22)
			_fixture("bunker_locker",flip*1.93,-1.36,Vector3(0.84,2.04,0.83))
			_fixture("bunker_sandbags" if kind=="guard" else "bunker_bookshelf",-flip*1.87,-1.36,Vector3(1.54,0.84 if kind=="guard" else 1.83,0.78))
			_fixture("bunker_chair",0,-1.48,Vector3(0.59,0.93,0.57),rng.randf_range(-0.4,0.4))
		"sew":
			tool = "custom_sewing"
			tool_size = Vector3(0.77,0.5,0.38)
			_fixture("retro_closet",flip*1.98,-1.35,Vector3(1.3,1.92,0.76))
			for i in 4:
				P.part(site,Vector3(-flip*1.84,0.09+i*0.17,-0.9),Vector3(1.15,0.16,0.7),Color("867757") if i%2 else Color("575850")).rotation.y = rng.randf_range(-0.13,0.13)
			P.solid(site,Vector3(-flip*1.84,0.34,-0.9),Vector3(1.1,0.68,0.66))
		"seed","filter":
			tool = "dining_basin" if kind=="seed" else "bunker_gas_mask"
			for i in [-1,1]:
				_fixture("custom_planter" if kind=="seed" else "bunker_barrel_blue",1.93*i,-1,Vector3(1.18,0.82,1.04))
			_detail("bunker_bucket",Vector3(1.9,0,0.18),Vector3(0.43,0.49,0.43))
			scraps = "damaged"
		"valves","repair","cast":
			var concrete := kind=="cast"
			_fixture("bunker_sandbags" if concrete else "custom_motor",flip*1.96,-0.97,Vector3(1.33,0.95,1.21))
			_fixture("bunker_barrel_rust" if kind!="repair" else "bunker_cylinder",-flip*1.94,-1.21,Vector3(0.82,1.29,0.82))
			tool = "bunker_rope" if concrete else "bunker_valve"
			for i in 4:
				P.part(site,Vector3(-0.15,0.08+i*0.11,-1.55),Vector3(2.88,0.095,0.14),P.STEEL if not concrete else Color("846044"))
			if concrete:
				_detail("custom_debris",Vector3(1.75*flip,0.95,-0.92),Vector3(0.85,0.42,0.72))
	_fixture(desk,0,-0.23,Vector3(2.26,height,0.97))
	if kind in ["repair","dispatch","sew","clinic","guard","valves"] or int(site.get_meta("log_index",-1))%3==0:
		site.set_meta("reading_light",Vector3(-flip*0.84,height+0.405,-0.47))
	_detail(tool,Vector3(flip*0.59,height,-0.37),tool_size,rng.randf_range(-0.27,0.27))
	return {"height":height,"scraps":scraps}

# Secondary activities share the room's occupation but use different silhouettes.
func _side_bay(kind: String, flip: int, torn: bool) -> void:
	site.set_meta("side_bay",true)
	match kind:
		"canteen","dispatch","sew":
			_equipment(kind,0)
			_fixture("retro_fridge" if kind=="canteen" else ("retro_closet" if kind=="sew" else "bunker_bookshelf"),flip*1.95,-1.31,Vector3(1.16,1.86,0.76))
			_fixture("dining_chair" if kind=="canteen" else "bunker_chair",-flip*1.62,-0.23,Vector3(0.57,0.92,0.57),flip*PI/2)
		"beds","clinic","freeze":
			for x in [-1.42,1.42]:
				_fixture("bunker_cot",x,-0.31,Vector3(2.42,0.56,1.04),PI/2)
				_detail("retro_pillow",Vector3(x,0.56,-1.06),Vector3(0.78,0.16,0.45))
				if x*flip>0 or not torn:
					P.part(site,Vector3(x,0.60,0.12),Vector3(1.0,0.11,1.47),Color("b4b8ac") if kind=="clinic" else Color("725548"))
					P.part(site,Vector3(x,0.66,-0.4),Vector3(1.0,0.02,0.13),P.IVORY)
			_fixture("bunker_stool",0,-1.24,Vector3(0.51,0.52,0.51))
			_detail("dining_pitcher",Vector3(0,0.52,-1.24),Vector3(0.21,0.29,0.21))
			_detail("bunker_bucket",Vector3(flip*2.27,0,0.43),Vector3.ONE*0.42)
		"guard","cast":
			for i in 3:
				_fixture("bunker_sandbags",-1.65+1.63*i,-1.12,Vector3(1.58,0.69 if i!=1 else 0.5,0.87))
			_fixture("bunker_ammo_crate" if kind=="guard" else "bunker_crate",flip*1.76,0.23,Vector3(0.98,0.62,0.83))
			_detail("bunker_gas_mask" if kind=="guard" else "bunker_rope",Vector3(flip*1.76,0.62,0.23),Vector3(0.46,0.29,0.32))
			if kind=="cast":
				for i in 6:
					P.part(site,Vector3(-flip*1.3+i*0.19,0.74,-1.15),Vector3(0.05,1.48,0.06),Color("7d462b"))
		"seed":
			for i in [-1,0,1]:
				_fixture("custom_planter",i*1.66,-0.48,Vector3(2.47,0.69,1.2),PI/2)
		"filter":
			_equipment(kind,0)
			for side in [-1,1]:
				_fixture("bunker_cylinder",side*1.82,-1,Vector3(0.58,1.7,0.58))
		"valves","repair":
			_fixture("custom_motor" if kind=="repair" else "custom_pump",0,-0.7,Vector3(2.38,1.34,1.65))
			_fixture("bunker_barrel_steel",flip*1.97,-0.95,Vector3(0.85,1.29,0.85))
			_fixture("bunker_cylinder",-flip*1.93,-1.15,Vector3(0.56,1.7,0.56))
			for i in 2:
				var pipe := Vector3(0,0.11+i*0.23,-1.66)
				P.part(site,pipe,Vector3(4.69,0.17,0.17),Color("96502e") if i else P.STEEL)
			_detail("bunker_rope",Vector3(-flip*1.96,0,0.22),Vector3(0.68,0.13,0.66))
			for x in [-2.25,2.25]:
				P.part(site,Vector3(x,0.014,-0.34),Vector3(0.08,0.014,2.78),Color("ac8542"))
		"sort":
			for i in [-1,0,1]:
				var x: float = i*1.64
				var z := rng.randf_range(-0.93,-0.19)
				var layers := rng.randi_range(1,3)
				_fixture("bunker_pallet",x,z,Vector3(1.48,0.16,1.24))
				P.solid(site,Vector3(x,0.16+layers*0.24,z),Vector3(1.33,layers*0.48,1.07))
				for j in layers:
					_detail("bunker_carton" if i else "bunker_crate",Vector3(x,0.16+j*0.48,z),Vector3(1.33,0.48,1.07),rng.randf_range(-0.09,0.09))
	if torn:
		D.litter(site,Vector3(-0.81,0.005,1.28),"damaged",rng,2)

# Walk both faces of the real panels, including the short returns beside doors.
# The earlier pass reserved whole corridors. Only this pass may use their edges.
func _line_walls(room: ModularRoom, interior: Node3D, exterior: Array[Rect2]) -> int:
	var counts := {}
	var total := 0
	var passage_count := 0
	var routes: Array = room.get_meta("inner_corridors",[])
	for wall in panels+exterior:
		var horizontal := wall.size.x>wall.size.y
		var tangent := Vector2.RIGHT if horizontal else Vector2.DOWN
		var half := wall.size.dot(tangent)*0.5
		for side: int in [-1,1]:
			var normal := (Vector2.DOWN if horizontal else Vector2.RIGHT)*side
			var origin := wall.get_center()+normal*absf(wall.size.dot(normal))*0.5
			var offset := -half+1.14
			while offset<half-1.09:
				var anchor := origin+tangent*offset
				offset += 0.46
				var probe := anchor+normal*0.4
				if absf(probe.x)>20.65 or absf(probe.y)>20.65:
					continue
				var route := Rect2()
				for strip: Rect2 in routes:
					if strip.has_point(probe):
						route = strip
						break
				if route.has_area() and not horizontal:
					continue # A cross-wall cabinet would intrude into the turning space.
				var passage := route.has_area() or room.has_meta("gallery_axis") and absf(probe.dot(normal))<3.2
				var key := "hall"+str(wall)+str(side)
				var kind := "hall"
				var area := _area_at(probe)
				if not passage:
					if area.is_empty() or area.left<=0:
						continue
					kind = area.kind
					key = str(area.side)+str(area.start)
				var index := int(counts.get(key,0))
				if index>=3:
					continue
				var depth := 0.49 if passage else 0.8
				var center := anchor+normal*(depth*0.5+0.045)
				var size := tangent*1.94+normal.abs()*depth
				# At exterior corners check the whole unit, not just its wall anchor.
				if room.get_meta("floor_biome","")=="GREENHOUSE" and absf(center.dot(tangent))+0.97>20.7:
					continue
				var clearance := 0.08 if passage else 0.88
				var box := Rect2(center-size/2,size).expand(center+normal*(depth/2+clearance)).grow(0.13)
				var free := true
				for rect in reserved:
					if rect==wall or rect==route:
						continue
					if passage and not route.has_area() and maxf(rect.size.x,rect.size.y)==42.0:
						continue
					if rect.intersects(box):
						free = false
						break
				if not free:
					continue
				_reserve(center,size+Vector2.ONE*0.15)
				site = Node3D.new()
				site.name = "WallUnit_"+kind
				site.position = Vector3(center.x,0,center.y)
				site.rotation.y = atan2(normal.x,normal.y)
				interior.add_child(site)
				site.add_to_group("room_equipment")
				site.set_meta("activity",kind)
				if passage:
					_passage_unit(passage_count)
					passage_count += 1
				else:
					_wall_unit(kind,index)
					area.left -= 1
				counts[key] = index+1
				total += 1
				offset += 2.0 if not passage else 2.7
	room.set_meta("passage_units",passage_count)
	return total

func _wall_unit(kind: String, index: int) -> void:
	match kind:
		"beds","freeze","clinic":
			if index%3==1:
				_fixture("bunker_cabinet",0,0,Vector3(1.46,1.86,0.71))
			else:
				_fixture("bunker_cot",0,0,Vector3(1.93,0.49,0.79))
				var tint: Color = [Color("706451"),Color("625451"),Color("546055")][index%3]
				var fold := 0.44 if index==2 else 0.0
				P.part(site,Vector3(-0.26-fold/2,0.54,0),Vector3(1.3-fold,0.1,0.78),P.IVORY if kind=="clinic" else tint)
				_detail("retro_pillow",Vector3(0.66,0.5,0),Vector3(0.46,0.14,0.62),-0.11)
				if index==2:
					_detail("bunker_papers",Vector3(0.17,0.51,0),Vector3(0.33,0.026,0.28),0.19)
					for x in [-0.32,-0.12]:
						P.part(site,Vector3(x,0.07,0.68),Vector3(0.14,0.12,0.31),P.DARK).rotation.y = x
				else:
					P.part(site,Vector3(-0.54,0.597,0),Vector3(0.06,0.016,0.78),P.IVORY)
					_detail("bunker_mug",Vector3(-0.83,0.01,0.58),Vector3(0.16,0.18,0.16))
		"sort","cast","guard":
			if index%2==0:
				_fixture("bunker_locker",-0.47,0,Vector3(0.91,1.88,0.7))
				_fixture("bunker_crate",0.48,0,Vector3(0.87,0.74,0.68))
				_detail("bunker_ammo_crate" if kind=="guard" else "bunker_carton",Vector3(0.45,0.74,0),Vector3(0.66,0.44,0.6),0.07)
			else:
				_fixture("bunker_shelf",0,0,Vector3(1.89,1.94,0.74))
		"repair","valves","filter","seed":
			_fixture("custom_workbench",0,0,Vector3(1.91,0.89,0.76))
			_detail("bunker_toolbox" if kind in ["repair","valves"] else "bunker_bucket",Vector3(-0.44,0.89,0),Vector3(0.65,0.36,0.43))
			_detail("bunker_rope",Vector3(0.48,0.89,0),Vector3(0.61,0.14,0.5))
		"canteen","dispatch","sew":
			if index%2==1:
				_fixture("custom_bench",0,0,Vector3(1.91,0.5,0.66))
			else:
				_fixture("custom_counter" if kind=="canteen" else "custom_desk",0,0,Vector3(1.88,0.87,0.73))
				var tool: String = {"canteen":"dining_samovar","dispatch":"bunker_radio","sew":"custom_sewing"}[kind]
				_detail(tool,Vector3(-0.38,0.87,0),Vector3(0.42,0.56,0.38) if kind=="canteen" else Vector3(0.72,0.44,0.39))
				_detail("dining_plate" if kind=="canteen" else "bunker_papers",Vector3(0.48,0.87,0),Vector3(0.38,0.04,0.34),0.17)

func _passage_unit(index: int) -> void:
	site.add_to_group("passage_furniture")
	match index%4:
		0:
			_fixture("custom_bench",0,0,Vector3(1.91,0.48,0.47))
			_detail("bunker_papers",Vector3(-0.46,0.48,0),Vector3(0.42,0.032,0.31),0.12)
			_detail("bunker_mug",Vector3(0.46,0.48,0),Vector3(0.15,0.17,0.15))
		1:
			# Cast iron radiator with return pipe and shutoff valve.
			P.solid(site,Vector3(0,0.44,0),Vector3(1.86,0.88,0.38))
			for i in 9:
				P.part(site,Vector3(-0.68+0.16*i,0.48,0),Vector3(0.12,0.68,0.24),Color("938775"))
			for h in [0.21,0.74]:
				P.part(site,Vector3(0,h,0),Vector3(1.88,0.09,0.11),P.STEEL)
			P.part(site,Vector3(0.8,0.82,0),Vector3(0.16,0.095,0.16),Color("903f2b"))
		2:
			_fixture("bunker_locker",-0.46,0,Vector3(0.83,1.83,0.48))
			_fixture("bunker_footlocker",0.44,0,Vector3(0.86,0.48,0.45))
			_detail("bunker_gas_mask",Vector3(0.42,0.48,0),Vector3(0.36,0.32,0.33))
		_:
			_fixture("custom_bench",0,0,Vector3(1.9,0.47,0.46))
			_detail("bunker_toolbox",Vector3(0.45,0.47,0),Vector3(0.59,0.29,0.34))
	if index%3==0:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(0,2.1,0.37)
		lamp.light_color = Color("d4d9ac")
		lamp.light_energy = 0.86
		lamp.omni_range = 4.8
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 22
		site.add_child(lamp)
		P.part(site,Vector3(0,2.08,-0.14),Vector3(1.18,0.12,0.19),P.IVORY)
