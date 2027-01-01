extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
const ITEMS := preload("res://scripts/expedition/household_item.gd")
const DRAWER := preload("res://scripts/expedition/flat_drawer.gd")
const FIND := preload("res://scripts/expedition/field_supplies.gd")
const DRESSING := preload("res://scripts/building/room_dressing.gd")
const FURNISH := preload("res://scripts/expedition/apartment_furnishing.gd")
const PLAN := preload("res://scripts/expedition/apartment_plan.gd")
const HISTORY := preload("res://scripts/expedition/interior_history.gd")
const PAPER := "wall_base_apartment_wallpaper"
const STORIES := ["Обжито", "Спешный отъезд", "Разграблено", "Последняя оборона", "Прорыв трубы", "Ночлег утильщиков", "Нападение мутантов"]
const EDGE := 18.2
const LANDING := 4.1
const FRONT := 7.8
const SLAB_BOTTOM := -1.90
var room: ModularRoom
var rng: RandomNumberGenerator
var memory: Dictionary
var flats := 0
var serial: String
var checks: Array[Vector3] = []

func build(module: ModularRoom, parent: Node3D, random: RandomNumberGenerator, saves: Dictionary) -> void:
	room = module
	room.set_meta("sight_rooms",[])
	rng = random
	memory = saves
	serial = str(room.get_meta("route_label"))
	# The cross is the only continuous floor. Each quadrant has its own slab.
	var floor_mesh := room.get_node("Floor") as CSGBox3D
	floor_mesh.size.x = 5.6
	floor_mesh.material = P.SURFACE.floor_material("hall")
	# Render the exposed foundation below the crossing; collision stays the original slab.
	var support_height := floor_mesh.position.y - floor_mesh.size.y * 0.5 - SLAB_BOTTOM
	var support := P.part(parent, Vector3(0, SLAB_BOTTOM + support_height * 0.5, 0), Vector3(floor_mesh.size.x, support_height, floor_mesh.size.z), P.STEEL)
	support.name = "StructuralFloorSupport"
	support.material_override = P.SURFACE.floor_material("hall")
	support.visibility_range_end = 0.0
	support.add_to_group("structural_floor_visuals")
	for side in [-1, 1]:
		_slab(parent, Vector3(11.9 * side, 0, 0), Vector3(18.2, 0.4, 5.6), "hall")
	var extra := rng.randi_range(0, 2)
	var turn := rng.randi_range(0, 3)
	# Keep route choices independent of decoration draws.
	var routes := RandomNumberGenerator.new()
	routes.seed = hash([rng.seed, "flat_routes"])
	var first_pair := routes.randi_range(0, 3)
	var aging := RandomNumberGenerator.new()
	aging.seed = hash([serial,turn])
	for index in 4:
		var bay := Node3D.new()
		bay.name = "Landing%d" % index
		bay.rotation.y = (index + turn) * PI * 0.5
		bay.position = bay.basis * Vector3(2.8, 0, 2.8)
		parent.add_child(bay)
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(9,3,11)
		lamp.omni_range = 12
		lamp.light_color = Color("ffe0af") if index != 2 else Color("93b2b9")
		lamp.light_energy = 0.66
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 27
		bay.add_child(lamp)
		var rise: float = [1.44, 0.0, -1.44, 0.5][index]
		_landing(bay, rise, index)
		var level := Node3D.new()
		level.position.y = rise
		bay.add_child(level)
		P.scuff(bay,Vector3(5,0.025,-1.6),aging,2)
		P.scuff(level,Vector3(9,0.025,5.7),aging,3)
		var split := posmod(index - first_pair, 4) < extra
		var divider := rng.randf_range(8.64, 9.05)
		if split:
			var passage := routes.randf()
			_flat(level, 0.0, divider, "standard", passage >= 0.4)
			_flat(level, divider, 17.8 - divider, "sealed" if passage < 0.16 else ("linked" if passage < 0.4 else "standard"))
		else:
			_flat(level, 0.0, 17.8, ["standard","walkthrough","loop"][routes.randi_range(0,2)])
		_v(level, 17.8, FRONT, 17.8, -1, PAPER)
		_h(level, 17.8, 0, 17.8, -1, PAPER)
	room.set_meta("flat_count", flats)
	room.set_meta("walk_targets", checks)

func _slab(parent: Node3D, top: Vector3, size: Vector3, kind: String) -> void:
	var body := P.solid(parent, top - Vector3.UP * size.y * 0.5, size)
	var visible_size := size
	if size.y <= 0.5:
		visible_size.y = maxf(size.y, top.y - SLAB_BOTTOM)
	var visual := P.part(body, Vector3.DOWN * (visible_size.y - size.y) * 0.5, visible_size, P.STEEL)
	visual.name = "StructuralFloor"
	visual.material_override = P.SURFACE.floor_material(kind)
	visual.visibility_range_end = 0.0
	visual.add_to_group("structural_floor_visuals")

func _landing(bay: Node3D, rise: float, index: int) -> void:
	_slab(bay, Vector3(EDGE * 0.5, rise, (EDGE + LANDING) * 0.5), Vector3(EDGE, 0.45, EDGE - LANDING), "hall")
	var stair_x := rng.randf_range(6.0, 10.5)
	var half := 2.0
	if rise == 0.5:
		stair_x = 6.0
	for span: Vector2 in [Vector2(0, stair_x - half), Vector2(stair_x + half, 13.5 if rise == 0.5 else EDGE)]:
		var length := span.y - span.x
		var center := (span.x + span.y) * 0.5
		_slab(bay, Vector3(center, 0, LANDING * 0.5), Vector3(length, 0.4, LANDING), "hall")
		P.wall(bay, Vector3(center, 1.25 + minf(rise,0), LANDING), Vector3(length, 2.5 + absf(rise), 0.18), PAPER)
	if not is_zero_approx(rise):
		P.wall(bay, Vector3(0, 1.25 + minf(rise,0), (LANDING + FRONT) / 2), Vector3(0.18, 2.5 + absf(rise), FRONT - LANDING), PAPER)
	if rise < 0:
		for axis in [0, 1]:
			var edge := Vector3(18.04, -0.8, 9.1) if axis == 0 else Vector3(9.1, -0.8, 18.04)
			_slab(bay, edge + Vector3.UP, Vector3(0.28, 1.8, EDGE) if axis == 0 else Vector3(EDGE, 1.8, 0.28), "hall")
	var ramp_run := LANDING if rise != 0.5 else 1.05
	var begin := LANDING - ramp_run
	if begin > 0:
		_slab(bay, Vector3(stair_x, 0, begin / 2), Vector3(4, 0.4, begin), "hall")
	var incline := -atan2(rise, ramp_run)
	var slope := P.solid(bay, Vector3(stair_x, rise / 2, begin + ramp_run / 2), Vector3(4, 0.18, Vector2(ramp_run,rise).length()))
	slope.rotation.x = incline
	slope.get_child(0).position.y = -0.09
	var steps := 9 if absf(rise) > 1 else 1
	for j in steps:
		var top: float = rise * (j + (1 if rise > 0 else 0)) / steps
		var depth := ramp_run / steps
		var thickness := maxf(top - minf(0,rise) + 0.065, top - SLAB_BOTTOM)
		var tread := P.part(bay, Vector3(stair_x, top - thickness * 0.5, begin + (j + 0.5) * depth), Vector3(4, thickness, depth), Color("776f62") if j % 2 == 0 else Color("82796c"))
		tread.material_override = P.SURFACE.floor_material("workshop")
		tread.visibility_range_end = 0.0
		tread.add_to_group("structural_floor_visuals")
		if steps > 1:
			P.part(tread, Vector3(0, thickness * 0.5 + 0.004, -depth * 0.41), Vector3(3.98,0.01,0.05), P.DARK)
	if steps > 1:
		for sign_x in [-1, 1]:
			var at := Vector3(stair_x + sign_x * 1.96, 0, 0)
			P.handrail(bay, at, LANDING, rise)
			P.solid(bay, at + Vector3(0, rise * 0.5 + 0.15, LANDING / 2), Vector3(0.1, absf(rise) + 1.1, LANDING))
		slope.add_to_group("half_flights")
	elif rise == 0.5:
		# The short lip is a shortcut for unladen people. A second, level-width stair accepts loads.
		var barrier := P.solid(bay, Vector3(stair_x, 0.7, begin + 0.35), Vector3(4.0,1.5,0.15))
		barrier.collision_layer = 64
		barrier.collision_mask = 0
		P.plaque(bay, Vector3(stair_x - 3.65,1.75,LANDING - 0.11), Vector3.FORWARD, "Уступ 0,5 м · без груза", 2.7)
		slope.add_to_group("low_ledges")
		var alternate := P.solid(bay, Vector3(15.85, 0.25, LANDING * 0.5), Vector3(4.7, 0.18, Vector2(LANDING, rise).length()))
		alternate.rotation.x = -atan2(rise, LANDING)
		alternate.get_child(0).position.y = -0.09
		var ramp := P.part(alternate, Vector3(0, -0.09, 0), Vector3(4.7, 0.18, Vector2(LANDING, rise).length()), P.STEEL)
		ramp.material_override = P.SURFACE.floor_material("workshop")
		ramp.visibility_range_end = 0.0
		ramp.add_to_group("structural_floor_visuals")
		P.plaque(bay, Vector3(stair_x + 3.75,1.25,LANDING - 0.11), Vector3.FORWARD, "← Грузовой пандус", 2.7)
		# The front sign is hidden by the wall on the return trip.
		P.plaque(bay, Vector3(10.75,1.85,LANDING + 0.11), Vector3.BACK, "С грузом к лифту →", 3.2)
		for side in [-1,1]:
			P.part(alternate, Vector3(2.08*side,0.005,0), Vector3(0.11,0.01,4.05), Color("c39b50"))
	P.mailboxes(bay, Vector3(2.35, 1.33, LANDING - 0.22), index)
	var lights:Array=room.get_meta("lamp_anchors",[])
	var light_at:=room.to_local(bay.to_global(Vector3(2.35,2.14,LANDING-0.25)))
	var normal:=room.global_basis.inverse()*bay.global_basis*Vector3.FORWARD
	lights.append({"at":light_at,"kind":"wall","yaw":atan2(normal.x,normal.z)})
	room.set_meta("lamp_anchors",lights)
	var panel := preload("res://scripts/building/wall_attachment.gd").mount(bay, Vector3(2, 0.54, LANDING - 0.115), Vector3.FORWARD, 1.08)
	if panel != null:
		P.part(panel, Vector3.ZERO, Vector3(3.65, 1.08, 0.032), Color("405d54"))
	P.plaque(bay, Vector3(stair_x + 3.75, 1.75 + minf(rise, 0), LANDING - 0.11), Vector3.FORWARD, "Секция " + serial + " · " + ["А", "Б", "В · цоколь", "Г"][index], 2.7)
	P.scuff(bay, Vector3(3, rise + 0.035, 5.7), rng, rng.randi_range(1, 3))
	checks.append(room.to_local(bay.to_global(Vector3(stair_x, rise, 5.9))))

func _model(parent: Node3D, key: String, pos: Vector3, size: Vector3, color: Color) -> void:
	var prop := preload("res://scripts/visual/prop_visual.gd")
	var front := Vector3.ZERO
	if key in ["custom_counter","retro_sink","bunker_bookshelf"]:
		front = Vector3.LEFT
	elif key in ["retro_tv","bunker_footlocker"]:
		front = Vector3.RIGHT
	elif key=="retro_closet":
		front = Vector3.FORWARD
	var visual := prop.mount(parent,key,pos,size) if front==Vector3.ZERO else prop.facing(parent,key,pos,size,front)
	if visual==null:
		P.part(parent, pos, size, color)

func _h(parent: Node3D, z: float, left: float, right: float, door: float, finish: String) -> void:
	if door >= 0:
		_h(parent, z, left, door - 1.14, -1, finish)
		_h(parent, z, door + 1.14, right, -1, finish)
	elif right > left:
		P.wall(parent, Vector3((left + right) / 2, 1.25, z), Vector3(right-left,2.5,0.15), finish)

func _v(parent: Node3D, x: float, near: float, far: float, door: float, finish: String) -> void:
	if door >= 0:
		_v(parent, x, near, door - 1.12, -1, finish)
		_v(parent, x, door + 1.12, far, -1, finish)
	elif far > near:
		P.wall(parent, Vector3(x,1.25,(near + far)/2),Vector3(0.15,2.5,far-near),finish)

func _surface(flat: Node3D, title: String, rect: Rect2, kind: String) -> void:
	room.get_meta("sight_rooms").append([flat,rect])
	var c := rect.get_center()
	var tile := P.part(flat, Vector3(c.x, 0.012, c.y), Vector3(rect.size.x - 0.04, 0.018, rect.size.y - 0.04), P.WOOD)
	tile.name = title
	var finish := kind
	if kind == "parquet":
		finish = ["parquet", "parquet", "boards", "living"][posmod(hash([serial, flats, flat.get_meta("wear", 1)]),4)]
	tile.material_override = P.SURFACE.floor_material(finish)
	HISTORY.tint(tile,rect.size,flat.get_meta("wear"),flat.get_meta("address"),1.0 if kind=="hall" else (2.0 if kind=="parquet" else 3.0))
	tile.visibility_range_end = 0.0
	tile.add_to_group("structural_floor_visuals")
	tile.set_meta("audio_surface",kind)
	tile.add_to_group("audio_floor_tiles")
	checks.append(room.to_local(tile.global_position))
	if title=="Коридор": return
	var anchors: Array = room.get_meta("lamp_anchors",[])
	var fixture_kind := "chandelier" if title in ["Гостиная","Спальня"] else "cage"
	anchors.append({"at":room.to_local(tile.global_position+Vector3.UP*2.45),"kind":fixture_kind})
	room.set_meta("lamp_anchors",anchors)

func _flat(level: Node3D, x0: float, width: float, route: String, allow_plan := true) -> void:
	flats += 1
	var flat := Node3D.new()
	flat.name = "Flat%d" % flats
	flat.position = Vector3(x0, 0, FRONT)
	level.add_child(flat)
	flat.add_to_group("expedition_flats")
	var address := "%s-%02d" % [serial, flats]
	var event := rng.randi_range(0, STORIES.size() - 1)
	var wear := rng.randi_range(1, 2) if event in [0, 1, 5] else rng.randi_range(2, 4)
	var decor := DRESSING.rng_for(rng.seed,address)
	flat.set_meta("incident", STORIES[event])
	flat.set_meta("trace_event",HISTORY.EVENTS[event])
	flat.set_meta("wear", wear)
	flat.set_meta("address",address)
	flat.set_meta("route",route)
	flat.set_meta("plan_id","legacy")
	if allow_plan and route == "standard":
		var layout := PLAN.choose(width,rng.seed,address,memory)
		if not layout.is_empty():
			_build_plan(flat,width,layout,address,event,wear)
			return
	var breach := route in ["sealed","linked"]
	var wall := PAPER
	# The vestibule connects to services on either side, then to the shared inner hall.
	var edge := width
	var hall := rng.randf_range(4.05, 4.49) if width < 10 else rng.randf_range(5.2, 6.4)
	var wet := hall - 1.32
	var kitchen := hall + 1.32
	var cross := rng.randf_range(2.86,3.24)
	var back := cross + 2.54
	var divider := width * rng.randf_range(0.46,0.54)
	_v(flat, 0, 0, 10, cross + 1.27 if breach else -1, wall)
	if route == "sealed":
		_h(flat, 0, 0, width, -1, PAPER)
		P.plaque(flat,Vector3(hall,1.55,-0.1),Vector3.FORWARD,"Ход через соседей →",2.6)
	else:
		_h(flat, 0, 0, width, hall, PAPER)
	_v(flat, wet, 0, cross, cross/2, PAPER)
	_v(flat, kitchen, 0, cross, cross/2, PAPER)
	_h(flat,cross,0,wet,-1,PAPER)
	_h(flat,cross,kitchen,width,-1,PAPER)
	var patrol:Array=room.get_meta("patrol_sites",[])
	patrol.append({"position":room.to_local(flat.to_global(Vector3(hall,0.12,cross+1.27))),"activity":"beds","incident":flat.get_meta("trace_event")})
	room.set_meta("patrol_sites",patrol)
	_surface(flat,"Прихожая",Rect2(wet,0,2.64,cross),"hall")
	_surface(flat,"Санузел",Rect2(0,0,wet,cross),"bath")
	_surface(flat,"Кухня",Rect2(kitchen,0,width-kitchen,cross),"kitchen")
	_surface(flat,"Коридор",Rect2(0,cross,width,back-cross),"hall")
	if width > 12:
		var third := width * 0.68
		divider = width * 0.34
		var office_door := (third+width)*0.5
		_v(flat,third,back,10,back+1.55 if route != "standard" else -1,wall)
		_h(flat,back,third,width,-1 if route == "walkthrough" else office_door,wall)
		_surface(flat,"Кабинет",Rect2(third,back,width-third,10-back),"parquet")
		var desk := ITEMS.make(flat,"desk",Vector3(third + 1.4,0,9.3), address + "/desk",memory, wear)
		if desk:
			var top := ITEMS.SIZES.desk.y*0.5
			DRESSING.prop(desk,"bunker_papers",Vector3(-0.2,top+0.02,-0.05),Vector3(0.52,0.04,0.35),-0.13)
			if event!=2:
				DRESSING.prop(desk,"bunker_lamp",Vector3(0.57,top+0.21,0.19),Vector3(0.25,0.42,0.26))
		_model(flat,"bunker_bookshelf",Vector3(edge-0.52,1.02,8.4),Vector3(0.76,2.04,2.1),P.WOOD)
		P.solid(flat,Vector3(edge-0.52,1.02,8.4),Vector3(0.76,2.04,2.1))
		if event==2:
			_model(flat,"bunker_papers",Vector3(third+2.5,0.07,8.7),Vector3(0.61,0.1,0.48),P.IVORY)
		if event != 2:
			FIND.place(flat,Vector3(edge-1.48,0.04,9.26),"ammo" if event in [3,6] else "parts",address+"/office",memory)
		width = third
	_h(flat,back,0,divider,divider*0.5,wall)
	_h(flat,back,divider,width,(divider+width)*0.5,wall)
	_v(flat,divider,back,10,-1,wall)
	_surface(flat,"Спальня",Rect2(0,back,divider,10-back),"parquet")
	_surface(flat,"Гостиная",Rect2(divider,back,width-divider,10-back),"parquet")
	# The bathtub, pipe chase and wardrobe are built in. All open doors have a clear approach.
	P.solid(flat,Vector3(0.53,0.3,1.24),Vector3(0.83,0.55,1.77))
	P.solid(flat,Vector3(edge-0.5,0.44,1.4),Vector3(0.76,0.87,2.5))
	P.solid(flat,Vector3(0.78,0.28,8.42),Vector3(1.18,0.49,2.32))
	if event in [0,5]:
		ITEMS.make(flat,"radio",Vector3(1.81,0,9.55),address+"/radio",memory,wear)
	_model(flat, "custom_bathtub", Vector3(0.53,0.31,1.24),Vector3(0.83,0.62,1.77),P.IVORY)
	var toilet := Vector3(1.59,0.46,0.55)
	_model(flat,"retro_toilet",toilet,Vector3(0.56,0.92,0.81),P.IVORY)
	P.solid(flat,toilet,Vector3(0.56,0.92,0.81))
	if wet>3.5:
		var washer := Vector3(wet-0.68,0.49,0.57)
		_model(flat,"custom_washer",washer,Vector3(0.93,0.98,0.83),P.IVORY)
		P.solid(flat,washer,Vector3(0.93,0.98,0.83))
		DRESSING.prop(flat,"dining_basin",washer+Vector3.UP*0.61,Vector3(0.58,0.24,0.52))
	for pipe in [0.29,0.53]:
		P.part(flat,Vector3(pipe,1.2,2.56),Vector3(0.11,2.4,0.11),P.STEEL)
	_model(flat, "custom_counter", Vector3(edge-0.5,0.48,1.4),Vector3(0.81,0.96,2.53),P.WOOD)
	_model(flat, "retro_sink", Vector3(edge-0.5,0.97,0.91),Vector3(0.55,0.16,0.77),P.STEEL)
	_model(flat, "dining_samovar", Vector3(edge-0.5,1.07,2.1),Vector3(0.24,0.25,0.24),P.IVORY)
	_model(flat, "bunker_cot", Vector3(0.78,0.39,8.42),Vector3(1.18,0.78,2.32),P.WOOD)
	var fabric: Color = [Color("83453c"),Color("516c61"),Color("4a5e73")][decor.randi_range(0,2)]
	var length := 1.42 if event in [0,5] else 0.79
	P.part(flat,Vector3(0.78,0.82,7.36+length/2),Vector3(1.14,0.08,length),fabric)
	P.part(flat,Vector3(0.78,0.87,7.24+length),Vector3(1.14,0.025,0.11),P.IVORY)
	_model(flat,"retro_pillow",Vector3(0.78,0.86,9.12),Vector3(0.8,0.16,0.44),P.IVORY)
	_model(flat,"bunker_bucket",Vector3(0.53,0.84,0.39),Vector3(0.34,0.38,0.34),P.STEEL)
	if event != 2:
		FIND.place(flat,Vector3(edge-0.73,0.98,1.54),"meds" if event == 4 else "food",address+"/kitchen",memory)
	if edge > 12:
		_model(flat,"retro_oven",Vector3(edge-3.33,0.5,0.65),Vector3(0.98,1.0,1.02),P.IVORY)
		P.solid(flat,Vector3(edge-3.33,0.5,0.65),Vector3(0.98,1.0,1.02))
		_model(flat,"dining_pot",Vector3(edge-3.33,1.14,0.65),Vector3(0.45,0.28,0.42),P.STEEL)
	# Keep the far side clear for the through-door to the study.
	var stand := Vector3(divider+0.5,0.32,7.63)
	_model(flat,"bunker_footlocker",stand,Vector3(0.72,0.64,1.32),P.WOOD)
	P.solid(flat,stand,Vector3(0.72,0.64,1.32))
	if event==2:
		DRESSING.prop(flat,"bunker_papers",stand+Vector3.UP*0.34,Vector3(0.34,0.04,0.46),0.18)
	else:
		_model(flat,"retro_tv",stand+Vector3.UP*0.67,Vector3(0.58,0.7,0.94),P.WOOD)
	var rug := Vector3((divider+width)*0.5,0.036,7.51)
	P.part(flat,rug,Vector3(2.55,0.022,1.69),fabric)
	P.part(flat,rug+Vector3.UP*0.017,Vector3(2.28,0.014,1.42),Color("c5915a"))
	P.part(flat,rug+Vector3.UP*0.03,Vector3(2.14,0.014,1.28),fabric.darkened(0.1))
	for i in 5:
		P.part(flat,rug+Vector3((i-2)*0.39,0.045,0),Vector3(0.22,0.012,0.22),P.IVORY).rotation.y = PI/4
	var item := "sofa" if rng.randf() < 0.6 else "armchair"
	ITEMS.make(flat,item,Vector3((divider+width)*0.5,0,9.28),address+"/seat",memory,wear)
	ITEMS.make(flat,"stool",Vector3(kitchen + (1.0 if edge>12 else 0.55),0,cross - 0.65),address+"/stool",memory,wear)
	if edge > 12:
		ITEMS.make(flat,"fridge",Vector3(edge-2.05,0,0.7),address+"/cold",memory,wear)
		var table := ITEMS.make(flat,"table",Vector3(kitchen+2.0,0,2.29),address+"/table",memory,wear)
		if table and event!=2:
			DRESSING.kitchen(table,Vector3(-0.19,ITEMS.SIZES.table.y*0.5,0),decor)
	var cabinet := DRAWER.new()
	cabinet.position = Vector3(divider-0.62,0,9.28)
	cabinet.configure(memory, address, event)
	flat.add_child(cabinet)
	_model(cabinet, "retro_closet",Vector3(0,0.95,0),Vector3(0.98,1.9,0.78),P.WOOD)
	P.plaque(flat,Vector3(hall + 2.25,1.9,-0.10),Vector3.FORWARD,"Кв. "+address,1.8)
	P.scuff(flat,Vector3(hall,0.037,1.8),rng,wear)
	P.scuff(flat,Vector3(divider*0.5,0.04,7.18),rng,wear)
	for i in wear:
		var at := Vector3(0.09,1.9 - i * 0.24,6.9 + rng.randf())
		var size := Vector3(0.014,0.5,0.15 + rng.randf())
		var paper := preload("res://scripts/building/wall_attachment.gd").mount(flat, at, Vector3.RIGHT, size.y)
		if paper != null:
			paper.add_to_group("wall_papers")
			P.part(paper, Vector3.ZERO, size, Color("796d56"))
	if not breach and event in [3,6]:
		var boards := P.solid(flat,Vector3(0.66,0.54,cross+1.27),Vector3(0.86,1.08,2.1))
		boards.name = "Barricade"
		for i in 4:
			P.part(boards,Vector3(0,i*0.29-0.4,0),Vector3(0.56,0.21,1.94),P.WOOD).rotation.x = 0.1 if i % 2 else -0.13
		P.part(flat,Vector3(hall,0.05,cross+0.5),Vector3(1.35,0.01,0.61),Color("512e29")).rotation.y = 0.32
	elif event == 4:
		P.part(flat,Vector3(1.43,0.039,1.31),Vector3(1.5,0.012,1.8),Color("415555"))
	elif not breach and event in [1,5]:
		_model(flat,"bunker_footlocker",Vector3(0.7,0.26,4.3),Vector3(0.71,0.5,1.05),Color("5a5133"))
	elif event == 2:
		P.part(cabinet,Vector3(0,0.15,-0.75),Vector3(0.88,0.18,0.68),P.WOOD).rotation.y = -0.26
	# Clutter records tell the same incident story without blocking the through-hall.
	if event!=0:
		DRESSING.litter(flat,Vector3(2.12,0.04,9.38),"damaged" if wear >= 3 else "home",decor,2 if divider>4.5 else 1)
	DRESSING.wall_prop(flat,Vector3(0.09,1.88,9.08),Vector3.RIGHT,"bunker_clock",Vector3(0.35,0.35,0.10))
	DRESSING.wall_prop(flat,Vector3(edge-0.85,1.88,0.09),Vector3.BACK,"retro_kitchen_shelf",Vector3(0.65,0.44,0.25))
	if event in [0,1,5]:
		DRESSING.prop(flat,"dining_mug",Vector3(edge-0.48,1.03,0.38),Vector3(0.13,0.12,0.13))
	var fixtures: Array = room.get_meta("lamp_anchors")
	fixtures.append({"at":room.to_local(flat.to_global(Vector3(divider+0.4,1.5,9.28))),"kind":"floor"})

func _build_plan(flat: Node3D, width: float, layout: Dictionary, address: String, event: int, wear: int) -> void:
	var plan: Dictionary = layout.plan
	flat.set_meta("plan_id",plan.id)
	HISTORY.traces(flat,Vector3(layout.entry,0.037,1.25),1.0,HISTORY.EVENTS[event],wear,rng.seed,"residential")
	flat.set_meta("plan_mirrored",layout.flip)
	flat.set_meta("plan_altered",layout.altered)
	_v(flat,0,0,10,-1,PAPER)
	_h(flat,0,0,width,layout.entry,PAPER)
	for wall in layout.walls:
		if wall[0]:
			_v(flat,wall[1],wall[2],wall[3],-1,PAPER)
		else:
			_h(flat,wall[1],wall[2],wall[3],-1,PAPER)
	for key in layout.floors:
		_surface(flat,plan.rooms[key][0],layout.floors[key],plan.rooms[key][1])
	var sign_x: float = layout.entry + (2.25 if layout.entry < width/2 else -2.25)
	P.plaque(flat,Vector3(sign_x,1.9,-0.1),Vector3.FORWARD,"Кв. "+address,1.8)
	var center: Vector2 = layout.floors[plan.patrol].get_center()
	var patrol: Array = room.get_meta("patrol_sites",[])
	patrol.append({"position":room.to_local(flat.to_global(Vector3(center.x,0.12,center.y))),"activity":"beds","incident":flat.get_meta("trace_event")})
	room.set_meta("patrol_sites",patrol)
	for prop in FURNISH.arrange(layout,width,address,rng.seed,memory):
		var at := Vector3(prop[1],0,prop[2])
		var direction: String = prop[3]
		var yaw: float = {"N":PI,"S":0.0,"W":-PI/2,"E":PI/2}[direction]
		var kind: String = prop[0]
		if ITEMS.SIZES.has(kind):
			var key: String = address+"/"+prop[4]
			var item := ITEMS.make(flat,kind,at,key,memory,wear)
			if item != null and not memory.furniture.has(key):
				item.rotation.y = yaw - (PI if kind in ["sofa","armchair","desk","radio"] else 0.0)
		elif kind == "closet":
			var cabinet := DRAWER.new()
			cabinet.position = at
			cabinet.rotation.y = yaw-PI
			cabinet.configure(memory,address,event)
			flat.add_child(cabinet)
			_model(cabinet,"retro_closet",Vector3(0,0.95,0),Vector3(0.98,1.9,0.78),P.WOOD)
		else:
			var anchor := Node3D.new()
			anchor.position = at
			anchor.rotation.y = yaw
			flat.add_child(anchor)
			_fixture(anchor,kind,address,event)

func _fixture(anchor: Node3D, kind: String, address: String, event: int) -> void:
	var size: Vector3
	var model: String
	var color := P.IVORY
	match kind:
		"bed":
			size = Vector3(1.18,0.78,2.32)
			model = "bunker_cot"
			color = P.WOOD
			_model(anchor,"retro_pillow",Vector3(0,0.86,-0.72),Vector3(0.8,0.16,0.44),P.IVORY)
			P.part(anchor,Vector3(0,0.82,0.34),Vector3(1.14,0.08,1.42),Color("516c61") if event%2 else Color("83453c"))
		"counter":
			anchor.rotation.y += PI/2
			size = Vector3(0.81,0.96,2.53)
			color = P.WOOD
			model = "custom_counter"
			_model(anchor,"retro_sink",Vector3(0,0.97,-0.67),Vector3(0.55,0.16,0.77),P.STEEL)
			if event != 2:
				FIND.place(anchor,Vector3(-0.22,0.98,0.28),"meds" if event==4 else "food",address+"/kitchen",memory)
		"tv":
			anchor.rotation.y -= PI/2
			size = Vector3(0.72,0.64,1.32)
			model = "bunker_footlocker"
			color = P.WOOD
			if event != 2:
				_model(anchor,"retro_tv",Vector3(0,0.99,0),Vector3(0.58,0.7,0.94),P.WOOD)
		"tub":
			size = Vector3(0.83,0.62,1.77)
			model = "custom_bathtub"
		"toilet":
			size = Vector3(0.56,0.92,0.81)
			model = "retro_toilet"
		_:
			push_warning("Unknown apartment fixture: "+kind)
			return
	var pos := Vector3.UP*size.y*0.5
	_model(anchor,model,pos,size,color)
	P.solid(anchor,pos,size)
