extends RefCounted

const WORKSITE := preload("res://scripts/expedition/worksite_layout.gd")
const GREENHOUSE := preload("res://scripts/expedition/greenhouse_layout.gd")
const INNER := preload("res://scripts/expedition/inner_rooms.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
const RESIDENTIAL := preload("res://scripts/expedition/residential_layout.gd")
const STALLS := preload("res://scripts/expedition/hall_stalls.gd")
const FIND := preload("res://scripts/expedition/field_supplies.gd")
const PARTS := preload("res://scripts/expedition/interior_parts.gd")
const PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
const DRESSING := preload("res://scripts/building/room_dressing.gd")
const BLOCK_NAMES:={
	"apartments":["Семейное общежитие","Жилое крыло","Секция малосемейных квартир"],
	"storage":["Вещевой склад","Сортировка посылок","Кладовые жильцов"],
	"gallery":["Бытовой комбинат","Приёмная ЖЭКа","Блок обслуживания"],
	"service":["Слесарный участок","Узел водоснабжения","Техобслуживание"],
	"workshop":["Дом быта","Ремонтные мастерские","Швейный участок"],
	"ruins":["Бывший медпункт","Отселённое крыло","Брошенные койки"],
	"cold":["Зал разморозки","Остывший медпункт","Холодный склад"],
	"mold":["Заражённый санпункт","Фильтровальная"]
}
static var _object_materials: Dictionary = {}

# Keep the 42m socket grid; partitions change only the content inside a module.
static func furnish(room: ModularRoom, style: String, rng: RandomNumberGenerator, landmark: bool = false, memory: Dictionary = {}) -> void:
	room.set_meta("room_style", style)
	var old: Node = room.get_node_or_null("Interior")
	if old != null:
		room.remove_child(old)
		old.queue_free()
	var interior := Node3D.new()
	interior.name = "FunctionalInterior"
	room.add_child(interior)
	var address := str(room.get_meta("route_label","")) + "/site"
	var variant := posmod(hash([rng.seed,address]),STALLS.TITLES.size())
	var decor := DRESSING.rng_for(rng.seed,address)
	var biome: String = room.get_meta("floor_biome","")
	var work: WORKSITE = GREENHOUSE.new(room) if biome=="GREENHOUSE" else WORKSITE.new()
	work.rng = decor
	var wall_kind := "wall_shared_concrete_panel"
	var floor_kind := "hall"
	if style == "gallery":
		wall_kind = "wall_base_hallway_teal_1"
	elif style == "apartments":
		wall_kind = "wall_base_apartment_wallpaper"
		floor_kind = "living"
	elif style in ["service", "workshop"]:
		wall_kind = "wall_shared_utility_pipes"
		floor_kind = "workshop"
	elif style == "storage":
		floor_kind = "storage"
	elif style in ["ruins", "mold"]:
		wall_kind = "wall_exp_mold" if style == "mold" else ("wall_exp_ruined_dry" if room.get_meta("floor_biome","") == "BETONVOROT_BIOME" else "wall_exp_ruined_soot")
		floor_kind = "ruins" if style == "ruins" else "bath"
	elif style == "cold":
		wall_kind = "wall_base_medbay_mint"
		floor_kind = "cold"
	# A consistent finish across the section, with distinct neighbouring entrances.
	if style=="gallery" and posmod(hash([rng.seed,address,"finish"]),3)==0:
		wall_kind = "wall_shared_concrete_panel"
	var walls: Node = room.get_node_or_null("Walls")
	if walls != null:
		# Keep the inside face flush with fixtures. Socket lengths never change.
		for slab in walls.get_children():
			if not slab is CSGBox3D:
				continue
			var axis := Vector3.AXIS_X if slab.size.x<slab.size.z else Vector3.AXIS_Z
			if not is_equal_approx(slab.size[axis],0.6):
				continue
			var width: float = [0.38,0.48,0.60][posmod(hash([address,style,axis]),3)]
			var middle := 21.0*(room.grid_size[0 if axis==Vector3.AXIS_X else 1]-1)
			slab.position[axis] += signf(middle-slab.position[axis])*(0.6-width)*0.5
			slab.size[axis] = width
		var material := WallMaterialLibrary.get_material(wall_kind, false)
		if material != null:
			WallMaterialLibrary._paint_recursive(walls, material)
	var sockets: Node = room.get_node_or_null("Sockets")
	if sockets != null:
		var material := WallMaterialLibrary.get_material(wall_kind, false)
		if material != null:
			WallMaterialLibrary._paint_recursive(sockets, material)
	var floor_node := room.get_node_or_null("Floor") as CSGBox3D
	if floor_node != null:
		floor_node.material = GREENHOUSE.tile() if work is GREENHOUSE and floor_kind=="bath" else SURFACE.floor_material(floor_kind)
	var ordinary: bool = room.grid_size==Vector2i.ONE and not landmark and not room.has_meta("community_id") and room.get_meta("floor_biome","")!="SANTEKH_BIOME" and style!="apartments"
	if ordinary and work is GREENHOUSE and floor_node:
		floor_node.material = work.wing_tile()
	var plan := DRESSING.rng_for(rng.seed,address+"/plan")
	if ordinary and style=="gallery":
		if plan.randi_range(0,7)==0:
			room.set_meta("waiting_hall",true)
		else:
			_through_gallery(room,interior)
	if room.grid_size != Vector2i.ONE:
		# Populate the 84m hall without breaking the cross routes between its sockets.
		var pillars := room.get_node_or_null("Pillars")
		var concrete := WallMaterialLibrary.get_material("wall_shared_concrete_panel", false)
		if pillars != null and concrete != null:
			WallMaterialLibrary._paint_recursive(pillars, concrete)
		for x: float in [-12.0, 12.0, 30.0, 54.0]:
			for z: float in [-12.0, 12.0, 30.0, 54.0]:
				var corner := (2 if x > 21 else 0) + (1 if z > 21 else 0)
				var stall := (variant+corner)%STALLS.TITLES.size()
				if absf(x-21) > 20 and absf(z-21) > 20:
					STALLS.build(interior,Vector3(x,0,z),stall,address+str(corner),memory)
					continue
				var central := absf(x-21)<20 and absf(z-21)<20
				if landmark and central:
					continue
				var activity: String = STALLS.ACTIVITIES[stall]
				if landmark and work is GREENHOUSE:
					activity = ["seed","filter","beds","clinic"][corner]
				elif landmark:
					activity = WORKSITE.BIOMES[biome][0]
				work.island(interior,Vector3(x,0,z),PI if z>21 else 0.0,activity,corner,not central)
				if absf(x-21)>20:
					var shelves := activity in ["repair","cast","guard","dispatch"]
					_box(interior,Vector3(x-4,0.96,z),Vector3(1.0,1.92,3.55),wall_kind,false,Color.TRANSPARENT,"bunker_shelf" if shelves else "bunker_cabinet")
	elif style == "apartments" and not landmark:
		RESIDENTIAL.new().build(room, interior, rng, memory)
	elif room.has_meta("waiting_hall"):
		# Keep the long sightlines and both crossing routes through the waiting room.
		for x in [-12.0,12.0]:
			for z in [-11.0,11.0]:
				for offset in [-1.6,1.6]:
					_box(interior,Vector3(x+offset,0.4,z),Vector3(2.5,0.8,0.9),wall_kind,false,Color.TRANSPARENT,"custom_bench")
				_box(interior,Vector3(x,0.27,z),Vector3(0.58,0.54,0.62),wall_kind,false,Color.TRANSPARENT,"bunker_footlocker")
				DRESSING.prop(interior,"bunker_papers",Vector3(x,0.56,z),Vector3(0.38,0.04,0.3),decor.randf_range(-0.3,0.3))
				PARTS.part(interior,Vector3(x,0.012,z-signf(z)*1.1),Vector3(5.8,0.012,0.09),Color("b89b58"))
	elif ordinary and not room.has_meta("gallery_axis"):
		var activities: Array = WORKSITE.THEMES.get(style,WORKSITE.THEMES.gallery)
		if work is GREENHOUSE:
			activities = work.activities(style)
		elif style!="storage" and WORKSITE.BIOMES.has(biome):
			activities = [WORKSITE.BIOMES[biome][0]]+activities
		var layout := INNER.new()
		if work is GREENHOUSE and floor_node:
			layout.wet_tile = floor_node.material
		layout.build(room,interior,plan,style,wall_kind,activities)
		if style=="gallery" and layout.zones.size()==3 and room.get_meta("route_role","")!="arrival":
			STALLS.build(interior,Vector3(-12,0,-12),variant,address,memory)
	elif style in ["storage", "workshop", "service"]:
		# Distinct utilitarian geometry: shelves or machinery in banks, not fake flats.
		for sx: int in [-1, 1]:
			for sz: int in [-1, 1]:
				for x: float in [6.1, 16.5]:
					for z: float in [5.5, 14.0, 18.4]:
						# Leave a service aisle between the machinery and the perimeter.
						var bank := 12.0 if x>15 and z<18 and not landmark else x
						var pos := Vector3(float(sx) * bank, 0, float(sz) * z)
						if style == "storage":
							if decor.randf() < 0.33:
								# Cabinet and boxes fit inside the existing rack envelope.
								_box(interior,pos+Vector3(0,0.99,-0.75),Vector3(1.05,1.98,1.38),"wall_shared_utility_pipes",false,Color.TRANSPARENT,"bunker_cabinet")
								_box(interior,pos+Vector3(0,0.52,0.72),Vector3(1.05,1.04,1.38),"wall_shared_utility_pipes",false,Color.TRANSPARENT,"bunker_crate")
							else:
								_box(interior, pos + Vector3.UP * 1.15, Vector3(1.1, 2.3, 3.5), "wall_shared_utility_pipes", false, Color.TRANSPARENT, "bunker_shelf")
						elif style == "service":
							var machine: String = ["custom_pump","custom_pump","custom_motor","custom_console"][decor.randi_range(0,3)]
							var machine_size := Vector3(2.15, 2.0, 2.3) if machine == "custom_pump" else Vector3(2.0,1.45,1.5)
							_box(interior, pos + Vector3.UP * machine_size.y * 0.5, machine_size, "wall_shared_utility_pipes", false, Color.TRANSPARENT, machine)
						else:
							work.island(interior,pos,PI if sz>0 else 0.0,"repair",int(z),false)
				if not landmark:
					# Paint follows the working aisle between the two equipment banks.
					for edge in [7.65,10.25]:
						PARTS.part(interior,Vector3(sx*edge,0.012,sz*9.75),Vector3(0.095,0.012,12),Color("987743") if style!="storage" else Color("999479"))
					if style=="service":
						for pipe in [0.0,0.32]:
							PARTS.part(interior,Vector3(sx*(5.74+pipe),0.095,sz*9.75),Vector3(0.18,0.18,7.45),PARTS.STEEL if pipe else Color("874531"))
				# Lost papers and packing scraps beside the inner equipment bank, not across its main aisle.
				if decor.randf() < 0.62:
					DRESSING.litter(interior,Vector3(float(sx)*8.2-0.2,0.008,float(sz)*5.8),"utility",decor,2)
				if style == "service":
					_box(interior, Vector3(float(sx) * 11.4, 1.25, float(sz) * 18.8), Vector3(6.0, 2.5, 0.22), wall_kind, true)
					if sx == -1 and sz == -1:
						var notice := "БЕРЕГИ ПРОКЛАДКУ!" if room.get_meta("floor_biome","") == "SANTEKH_BIOME" else "УЧЁТ ДАВЛЕНИЯ"
						PARTS.plaque(interior,Vector3(-11.4,1.75,-18.66),Vector3.BACK,notice,2.5)
	elif style == "gallery":
		for x: float in [-16.0, 16.0]:
			for z: float in [-13.0, 13.0]:
				if room.has_meta("community_id"):
					continue
				if room.has_meta("gallery_axis"):
					_box(interior,Vector3(signf(x)*14,1.12,signf(z)*13.78),Vector3(7.8,2.24,0.2),"wall_base_hallway_teal_1",true)
				_box(interior, Vector3(x, 0.4, z), Vector3(2.5, 0.8, 0.9), wall_kind, false, Color.TRANSPARENT, "custom_bench")
	else:
		# Broken/contaminated or cold wings retain the same main through-routes.
		for sx: int in [-1, 1]:
			for sz: int in [-1, 1]:
				for i: int in range(3):
					var pos := Vector3(float(sx) * (7.0 + i * 4.0), 0, float(sz) * 16.8)
					var activity: String = WORKSITE.BIOMES.get(biome,WORKSITE.THEMES.get(style,["beds"]))[0]
					work.island(interior,pos,PI if sz>0 else 0.0,activity,i,false)
				if style in ["mold", "ruins"] and rng.randf() < 0.75:
					_box(interior, Vector3(float(sx) * 14, 1.25, float(sz) * 10), Vector3(7.0, 2.5, 0.22), wall_kind, true)
	if room.grid_size == Vector2i.ONE and not landmark and not room.has_meta("community_id") and style not in ["apartments","gallery"]:
		var kinds := {"storage":"food","workshop":"parts","service":"fuel","ruins":"ammo","mold":"meds","cold":"fuel"}
		FIND.place(interior,Vector3(-7,0.04,-2.8),kinds.get(style,"parts"),address+"/near",memory)
		FIND.place(interior,Vector3(10.5,0.04,6.5),"parts" if variant%2 else "meds",address+"/far",memory)
	if room.grid_size == Vector2i.ONE:
		if not room.faction_anchor_points.is_empty():
			room.faction_anchor_points[0].position = Vector3(0, 0.1, 0)
		if not room.loot_spawn_points.is_empty():
			room.loot_spawn_points[0].position = Vector3(6.0, 0.1, 0.0)
		if not room.recruit_hide_points.is_empty():
			room.recruit_hide_points[0].position = Vector3(-10,0.1,0) if room.has_meta("flat_count") else Vector3(-9.5, 0.1, 9.5)
	if not room.has_meta("flat_count"):
		var wear := rng.randi_range(2,4) if style == "ruins" else rng.randi_range(1,3)
		for i in range(4):
			PARTS.scuff(interior, Vector3(rng.randf_range(-16,16),0.02,rng.randf_range(-16,16)),rng,wear)
		if not landmark and not room.has_meta("community_id") and room.grid_size == Vector2i.ONE and not room.has_meta("waiting_hall"):
			if style == "gallery" and rng.randf() < 0.42:
				room.set_meta("incident","Привал смены")
				var bed := Vector3(13.8,0.08,13) if room.has_meta("inner_zones") else Vector3(16,0.86,13)
				PARTS.part(interior,bed,Vector3(1.92,0.12,0.72),Color("76674c"))
				PARTS.part(interior,bed+Vector3(-0.6,0.13,0),Vector3(0.52,0.16,0.65),PARTS.IVORY)
			elif style in ["workshop","service"] and rng.randf() < 0.35:
				room.set_meta("incident","Брошенный ящик ремонтников")
				for i in 3:
					PARTS.part(interior,Vector3(14+i*0.32,0.08,10.8),Vector3(0.12,0.16,1.85),PARTS.STEEL).rotation.y = 0.19
				PARTS.part(interior,Vector3(13,0.023,10),Vector3(1.24,0.018,2.15),Color("352c24"))
		if room.get_meta("floor_biome") == "SANTEKH_BIOME" and room.grid_size == Vector2i.ONE:
			for side in [-1,1]:
				for end in [-1,1]:
					var p := Vector3(side*3.55,1.2,end*12)
					_box(interior,p,Vector3(0.21,2.4,14),"wall_shared_utility_pipes",true)
					for h in [0.42,0.82]:
						PARTS.part(interior,p+Vector3(-side*0.22,h-1.2,0),Vector3(0.26,0.26,14),Color("904533") if side == 1 else Color("476064"))
	if not room.has_meta("flat_count") and room.grid_size == Vector2i.ONE and not room.has_meta("community_id") and not landmark:
		var utility := style in ["storage","service","workshop","cold"]
		var theme := "utility" if utility else ("damaged" if style in ["mold","ruins"] else "home")
		# Tiny edge clusters only: leave center axes and socket approaches untouched.
		for side in [-1,1]:
			var zz := float(side) * decor.randf_range(8.2,9.8)
			if not room.has_meta("inner_zones"):
				DRESSING.litter(interior,Vector3(float(side)*19.1-0.2,0.008,zz),theme,decor,3 if style == "ruins" else 2)
			DRESSING.public_wall(interior,Vector3(float(side)*20.66,1.8,zz),Vector3.LEFT*side,"utility" if utility else "home",decor,room)
	if landmark:
		var center := Node3D.new()
		center.name = "Landmark"
		center.position = Vector3(float(room.grid_size.x - 1) * 21.0, 0, float(room.grid_size.y - 1) * 21.0)
		interior.add_child(center)
		if work is GREENHOUSE:
			work.landmark(center,room.grid_size==Vector2i(2,2))
			if floor_node and room.grid_size==Vector2i(2,2):
				floor_node.material = GREENHOUSE.hall_tile().duplicate()
		else:
			_landmark(center,biome)
	if room.get_meta("floor_biome", "") == "SANTEKH_BIOME" and room.grid_size == Vector2i.ONE and not room.has_meta("flat_count"):
		PARTS.plaque(interior,Vector3(3.42,1.8,6),Vector3.LEFT,"АРТЕЛЬ САНТЕХМОНТАЖ · ПОДАЧА",2.7)
	if ordinary or (style=="apartments" and not landmark):
		var names:Array=BLOCK_NAMES.get(style,[])
		if not names.is_empty(): room.set_meta("block_title",names[posmod(hash([address,rng.seed,"title"]),names.size())])
		if room.has_meta("waiting_hall"): room.set_meta("block_title","Зал ожидания")
		if room.has_meta("gallery_axis"): room.set_meta("block_title","Проходная галерея")
	if not room.has_meta("waiting_hall"):
		work.populate(room,interior,style,rng.seed,address,memory,landmark)
	if work is GREENHOUSE:
		work.finish_rooms(room,interior,ordinary)
	var light := OmniLight3D.new()
	light.position = Vector3(float(room.grid_size.x - 1) * 21.0, 3.1, float(room.grid_size.y - 1) * 21.0)
	light.omni_range = 22.0 if landmark else 18.0
	light.light_energy = 1.6 if landmark else 1.2
	light.light_color = Color(0.68, 0.79, 0.86) if style in ["cold", "mold"] else Color(0.94, 0.83, 0.66)
	interior.add_child(light)

static func habitat(room: ModularRoom, local: Vector3, kind: String) -> void:
	var nest := Node3D.new()
	nest.name = "Habitat_"+kind
	nest.position = Vector3(local.x,0,local.z)
	room.get_node("FunctionalInterior").add_child(nest)
	room.set_meta("habitat",kind)
	var light := OmniLight3D.new()
	light.position.y = 1.85
	light.omni_range = 5.6
	light.light_energy = 0.65
	light.distance_fade_enabled = true
	light.distance_fade_begin = 24
	nest.add_child(light)
	match kind:
		"lamp":
			light.light_color = Color("ffbf62")
			light.light_energy = 1.6
			for i in 3:
				PARTS.part(nest,Vector3(-0.95+i*0.14,0.024,0),Vector3(0.06,0.03,2.5),PARTS.DARK)
			DRESSING.prop(nest,"bunker_lamp",Vector3(0.95,0.26,0),Vector3(0.38,0.52,0.38),0.4)
		"slime":
			light.light_color = Color("92baae")
			for i in 8:
				PARTS.part(nest,Vector3(-0.63+i*0.18,0.023,0),Vector3(0.12,0.026,1.75),PARTS.STEEL)
			for i in 5:
				PARTS.part(nest,Vector3(-0.87+i*0.4,0.04,sin(i*1.5)*0.68),Vector3(0.68,0.018,0.67),Color("566b44")).rotation.y = i*0.42
		"mushroom":
			light.light_color = Color("c78267")
			for i in 13:
				var at := Vector3(cos(i*2.4),0,sin(i*2.4))*(0.85+i*0.04)
				var h := 0.14+(i%4)*0.085
				PARTS.part(nest,at+Vector3.UP*h/2,Vector3(0.1,h,0.1),Color("b5a487"))
				PARTS.part(nest,at+Vector3.UP*h,Vector3(0.29,0.11,0.29),Color("935949")).rotation.y = i

static func _through_gallery(room: ModularRoom, interior: Node3D) -> void:
	var exits: Array[Vector3] = []
	for socket: RoomSocket in room.get_sockets():
		if socket.is_connected:
			exits.append(room.to_local(socket.global_position))
	if exits.size() != 2 or exits[0].normalized().dot(exits[1].normalized()) > -0.98:
		return
	var along_x := absf(exits[0].x) > absf(exits[0].z)
	var axis := Vector3.RIGHT if along_x else Vector3.BACK
	var side := Vector3.BACK if along_x else Vector3.RIGHT
	room.set_meta("gallery_axis",axis)
	# The central break lets a loaded squad turn into either side bay.
	for sign_side: int in [-1,1]:
		for end: int in [-1,1]:
			var center := axis * end * 11.25 + side * sign_side * 3.2
			var size := axis * 15.5 + side * 0.18 + Vector3.UP * 2.6
			_box(interior,center + Vector3.UP * 1.3,size,"wall_base_hallway_teal_1",true)
			PARTS.part(interior,center - side * sign_side * 0.18 + Vector3.UP * 0.16,
				axis * 15.5 + side * 0.12 + Vector3.UP * 0.12,PARTS.STEEL)

static func alter(room: ModularRoom) -> void:
	var parent := room.get_node("FunctionalInterior") as Node3D
	if room.has_meta("flat_count") or room.has_meta("community_id"):
		_detail(parent,Vector3(1.9,0.25,-6.5),Vector3(1.1,0.5,2.4),Color("77665c"))
		return
	for i in range(3):
		_box(parent, Vector3(-11.0 + i * 1.8, 0.65, 12.0), Vector3(1.5, 1.3, 2.5), "wall_exp_ruined_soot", false, Color.TRANSPARENT, "custom_debris")

static func _landmark(parent: Node3D, biome: String) -> void:
	match biome:
		"BETONVOROT_BIOME":
			for i in range(4):
				_box(parent, Vector3(-9.0 + i * 5.0, 1.1, -7.0), Vector3(2.5, 2.2, 2.0), "wall_shared_concrete_panel", false, Color.TRANSPARENT, "bunker_locker")
		"FROST_CONDENSER_BIOME", "SANTEKH_BIOME":
			for x: float in [-6.5, 6.5]:
				for z: float in [-8.0, 11.0]:
					_box(parent, Vector3(x, 1.4, z), Vector3(3.2, 2.8, 3.2), "wall_shared_utility_pipes", false, Color.TRANSPARENT, "custom_motor")
		"LIFT_SHAFT_BIOME":
			# The access shaft is fenced; the two walkable aisles remain connected.
			_box(parent, Vector3(8.0, 0.3, -8.0), Vector3(8.0, 0.6, 8.0), "wall_exp_ruined_soot", false)
			for z: float in [-12.5, -3.5]:
				_box(parent, Vector3(8.0, 0.65, z), Vector3(9.0, 1.3, 0.2), "wall_shared_vent_rust", false)
			for x: float in [3.5, 12.5]:
				_box(parent, Vector3(x, 0.65, -8.0), Vector3(0.2, 1.3, 9.0), "wall_shared_vent_rust", false)
		"QUIET_DEN":
			for x: float in [-6.5, 6.5]:
				_box(parent, Vector3(x, 0.4, -4.5), Vector3(3.6, 0.8, 1.4), "", false, Color(0.29, 0.36, 0.29), "retro_sofa")
				_detail(parent, Vector3(x, 0.53, -4.9), Vector3(3.5, 0.22, 0.35), Color(0.18, 0.26, 0.19))
				_box(parent, Vector3(x, 0.5, -8.0), Vector3(2.5, 1.0, 1.5), "", false, Color(0.35, 0.26, 0.17), "retro_table")

static func _color_material(color: Color) -> StandardMaterial3D:
	if not _object_materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.9
		_object_materials[color] = mat
	return _object_materials[color]

static func _detail(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> void:
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.material_override = _color_material(color)
	visual.position = pos
	parent.add_child(visual)

static func _box(parent: Node3D, pos: Vector3, size: Vector3, kind: String, is_wall: bool, color: Color = Color.TRANSPARENT, prop: String = "") -> void:
	if is_wall:
		size = PARTS.wall_size(pos,size,kind)
	var body := StaticBody3D.new()
	body.position = pos
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	if not prop.is_empty() and preload("res://scripts/visual/prop_visual.gd").mount(body, prop, Vector3.ZERO, size) != null:
		parent.add_child(body)
		if prop=="bunker_shelf":
			DRESSING.stock_shelf(body,size)
		return
	var visual: MeshInstance3D
	if is_wall:
		visual = SURFACE.wall_visual(size, kind)
	else:
		visual = MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		visual.mesh = mesh
		visual.material_override = _color_material(color) if color.a > 0.0 else WallMaterialLibrary.get_material(kind, false)
	body.add_child(visual)
	parent.add_child(body)
