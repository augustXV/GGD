extends Node3D

const P := preload("res://scripts/expedition/interior_parts.gd")
const PROP := preload("res://scripts/visual/prop_visual.gd")
const POST := preload("res://scripts/expedition/community_post.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
const VISUAL := preload("res://scripts/visual/actor_visual.gd")

static func install(sector: ExpeditionSector, room: ModularRoom, c: Dictionary) -> Node3D:
	var shelter := Node3D.new()
	shelter.name = "Community_" + str(c.id).replace(":", "_")
	room.add_child(shelter)
	shelter.position = Vector3(-12.0, 0, -12.0)
	for x: float in [-7.0, 7.0]:
		_wall(shelter, Vector3(x, 1.4, 0), Vector3(0.32, 2.8, 14))
	_wall(shelter, Vector3(0, 1.4, -7), Vector3(14, 2.8, 0.32))
	for x: float in [-4.3, 4.3]:
		_wall(shelter, Vector3(x, 1.4, 7), Vector3(5.4, 2.8, 0.32))
	var gate := _wall(shelter, Vector3(0, 1.4, 7), Vector3(3.2, 2.8, 0.42), "wall_shared_utility_pipes")
	gate.name = "HermeticGate"
	_furnish(room,shelter,c)
	var link := NavigationLink3D.new()
	link.name = "GateRoute"
	link.start_position = Vector3(0, -1.0, -1.7)
	link.end_position = Vector3(0, -1.0, 1.7)
	link.enabled = false
	gate.add_child(link)
	# The doorway has a real collider. NPCs cannot open it.
	var post = POST.new()
	post.community_id = c.id
	post.gate = gate
	post.block = shelter
	shelter.add_child(post)
	post.position = Vector3(2.5, 0, 8.0)
	var sign_text := str(c.title) + (" | КАРАНТИН" if c.status == "quarantine" else (" | РЕКВИЗИЦИЯ" if c.attitude == "hostile" else (" | АВАРИЯ" if c.status == "ruined" else "")))
	if GameManager.liquidator:
		if not c.route_open: sign_text+=" | НЕТ ПОСТАВОК"
		if c.get("blackout",false): sign_text+=" | БЕЗ ТОКА"
		if c.get("passage",false) and c.route_open:
			for i in 3: PROP.mount(shelter,"bunker_crate",Vector3(-5+i,0.45,5),Vector3(0.9,0.9,0.9))
	if c.status == "abandoned":
		sign_text += " | ОПУСТЕЛ"
		var trace := Label3D.new()
		trace.text = "Вещи прежних жильцов\n" + ", ".join(c.get("former_residents", []))
		trace.position = Vector3(-3, 1.4, -3)
		trace.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		trace.font_size = 24
		trace.pixel_size = 0.009
		shelter.add_child(trace)
		for x in [-3.0, 3.0]:
			var bed := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(2.4, 0.5, 1.1)
			bed.mesh = mesh
			bed.position = Vector3(x, 0.25, -3)
			bed.material_override = WallMaterialLibrary.get_material("wall_base_apartment_wallpaper", false)
			shelter.add_child(bed)
			if preload("res://scripts/visual/prop_visual.gd").mount(shelter, "bunker_cot", bed.position, mesh.size) != null:
				bed.hide()
	preload("res://scripts/expedition/interior_parts.gd").plaque(shelter, Vector3(4.3, 1.95, 7.18), Vector3.BACK, sign_text, 4.8)
	if c.attitude == "hostile":
		var guard := load("res://scenes/enemy_physics.tscn").instantiate() as PhysicalEnemy
		if guard != null and sector._count_own_enemies() < sector.expedition_config.max_enemies:
			guard.enemy_type = PhysicalEnemy.EnemyType.LIQUIDATOR
			sector._add_field_enemy(guard)
			guard.global_position = shelter.to_global(Vector3(-4.8, 0.2, 9.0))
		elif guard != null:
			guard.queue_free()
	var courier_sent := false
	var idx := 0
	for person: Dictionary in c.people:
		if not bool(person.alive) or bool(person.away):
			continue
		if GameManager.liquidator:
			var assignment: Dictionary=GameManager.service_post.orders.active
			if assignment.get("kind","")=="draft" and assignment.site==person.id: continue
			if not courier_sent and c.get("passage",false) and c.route_open and c.status=="active" and c.systems>=20 and not person.sick and person.name!=c.leader:
				var courier:=preload("res://scenes/resident.tscn").instantiate() as ResidentController
				courier.data=ResidentData.new()
				courier.data.resident_name=person.name
				courier.set_meta("community_person_id",person.id)
				courier.set_meta("supply_route",shelter.to_global(Vector3(0,0.15,9)))
				sector.add_child(courier)
				courier.global_position=sector.get_entry_position()+Vector3(1.6,0,0)
				courier.interactable.collision_layer=0
				P.label(courier,Vector3.UP*2.1,person.name+" · снабжение",10)
				courier_sent=true
				continue
		var pos := shelter.to_global(Vector3(-3.0 + float(idx % 2) * 6, 0.2, -3.0 + float(idx / 2) * 4))
		if idx>=4:
			pos=shelter.to_global(Vector3(-5+float((idx-4)%5)*2.4,0.2,1.5))
			PROP.mount(shelter,"bunker_cot",shelter.to_local(pos)+Vector3(0,0.1,-1.1),Vector3(2.1,0.55,0.9))
		if c.status == "ruined" or (GameManager.liquidator and c.systems<20):
			if not bool(c.rescued):
				_spawn_survivor(sector, person, c, pos)
		else:
			var npc := Node3D.new()
			shelter.add_child(npc)
			npc.global_position = pos
			npc.set_meta("community_person_id", person.id)
			var variants := ["worker", "male_a", "male_b", "female_a", "female_c", "hoodie"]
			var skin := str(person.get("model_key", variants[posmod(hash(str(person.id)), variants.size())]))
			person.model_key = skin
			VISUAL.mount(npc, npc, [skin, Color("#727b6c"), 1.72], false)
			var label := Label3D.new()
			label.position.y = 2.05
			label.text = str(person.name) + (" • болен" if person.sick else "")
			label.font_size = 20
			label.pixel_size = 0.009
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			npc.add_child(label)
		idx += 1
	for key: String in c.labor_contracts:
		var contract: Dictionary = ExpeditionManager.community_world.labor_contracts.get(key, {})
		if contract.is_empty() or contract.direction != "outgoing" or contract.status not in ["active", "delayed"]:
			continue
		var npc := Node3D.new()
		shelter.add_child(npc)
		npc.position = Vector3(-3.0 + float(idx % 2) * 6.0, 0.2, 4.0)
		VISUAL.mount(npc, npc, ["worker", Color("#747460"), 1.74], false)
		var label := Label3D.new()
		label.text = str(contract.worker_name) + " • на смене"
		label.position.y = 2.1
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.009
		npc.add_child(label)
		idx += 1
	return shelter

static func _spawn_survivor(sector: ExpeditionSector, person: Dictionary, c: Dictionary, pos: Vector3) -> void:
	var npc := load("res://scenes/resident.tscn").instantiate() as ResidentController
	var data := ResidentData.new()
	data.resident_name = str(person.name)
	data.role_title = "Выживший Н-17"
	data.work_specialty = str(person.profession)
	data.roster_category = "survivor"
	npc.data = data
	npc.set_meta("recruitable", true)
	npc.set_meta("recruit_id", person.id)
	npc.set_meta("recruit_group", c.id)
	npc.set_meta("community_id", c.id)
	npc.set_meta("community_person_id", person.id)
	sector.add_child(npc)
	npc.global_position = pos
	npc.set_home(pos)

static func _wall(parent: Node3D, pos: Vector3, size: Vector3, kind: String = "wall_shared_concrete_panel") -> StaticBody3D:
	size = preload("res://scripts/expedition/interior_parts.gd").wall_size(pos,size,kind)
	var body := StaticBody3D.new()
	body.collision_layer = PhysicsManager.WORLD_LAYER
	body.position = pos
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	body.add_child(shape)
	body.add_child(SURFACE.wall_visual(size, kind, true))
	parent.add_child(body)
	return body

static func _unit(parent: Node3D, at: Vector3, key: String, size: Vector3, yaw := 0.0) -> Node3D:
	var unit := Node3D.new()
	unit.position = at
	unit.rotation.y = yaw
	parent.add_child(unit)
	unit.add_to_group("community_equipment")
	var center := Vector3.UP*size.y/2
	P.solid(unit,center,size)
	PROP.mount(unit,key,center,size)
	if key=="bunker_shelf":
		preload("res://scripts/building/room_dressing.gd").stock_shelf(unit,size,center)
	return unit

static func _light(parent: Node3D, at: Vector3, tint: Color) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = tint
	lamp.light_energy = 1.32
	lamp.omni_range = 8.0
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 34
	parent.add_child(lamp)

static func _furnish(room: ModularRoom, shelter: Node3D, c: Dictionary) -> void:
	var sick: bool = c.status=="quarantine"
	var vacant: bool = c.status in ["abandoned","ruined"]
	# Residents stand at x=±3. Leave the central route to the hermetic gate open.
	for side: int in [-1,1]:
		for z in [-4.7,-1.7,1.4,4.5]:
			var bed := _unit(shelter,Vector3(side*5.92,0,z),"bunker_cot",Vector3(2.28,0.55,1.12),-side*PI/2)
			P.part(bed,Vector3(-0.27,0.596,0),Vector3(1.58,0.09,1.06),P.IVORY if sick else Color("736551"))
			PROP.mount(bed,"retro_pillow",Vector3(0.85,0.64,0),Vector3(0.43,0.18,0.85))
		_unit(shelter,Vector3(side*4.25,0,-6.2),"bunker_locker",Vector3(1.6,2,0.78))
		_unit(shelter,Vector3(side*4.7,0,6.2),"bunker_footlocker",Vector3(1.75,0.66,0.71),PI)
	var kitchen := _unit(shelter,Vector3(0,0,-6.14),"custom_counter",Vector3(4.8,0.91,0.95))
	PROP.mount(kitchen,"dining_samovar",Vector3(-1.46,1.23,0),Vector3(0.49,0.64,0.42))
	PROP.mount(kitchen,"dining_pot",Vector3(1,1.07,0),Vector3(0.54,0.32,0.5))
	var powered: bool=not GameManager.liquidator or (not c.get("blackout",false) and c.utilities.get("power",true))
	if not vacant and powered:
		_light(shelter,Vector3(0,2.2,-2),Color("c5dbce") if sick else Color("ffdb9b"))
	# The three remaining corners are a waiting area, a repair bay and stores.
	for i in 3:
		var x := 6.8+i*3.75
		var table := _unit(room,Vector3(x,0,-12),"retro_table",Vector3(2.28,0.82,1.13))
		for side: int in [-1,1]:
			_unit(room,Vector3(x,0,-12+side*1.22),"custom_bench",Vector3(2.1,0.48,0.54))
			PROP.mount(table,"dining_plate",Vector3(side*0.6,0.85,0),Vector3(0.4,0.06,0.4))
		PROP.mount(table,"dining_pitcher",Vector3(0,1.01,0),Vector3(0.24,0.38,0.25))
		_unit(room,Vector3(x,0,-16.95),"bunker_cabinet" if sick else "custom_counter",Vector3(3.55,1.65 if sick else 0.96,0.98))
		var work := _unit(room,Vector3(-16.95,0,6.5+i*4.4),"custom_workbench",Vector3(3.2,0.95,1.1),PI/2)
		PROP.mount(work,"bunker_toolbox",Vector3(-0.7,1.14,0),Vector3(0.75,0.38,0.49))
		var task: String = ["retro_radio","bunker_valve","custom_motor"][i]
		PROP.mount(work,task,Vector3(0.7,1.17,0),Vector3(0.6,0.44,0.34))
		_unit(room,Vector3(-5.8-i*3.8,0,16.75),"custom_motor",Vector3(2.5,1.18,1.4),PI)
		for z in [7.0,16.7]:
			_unit(room,Vector3(x,0,z),"bunker_shelf",Vector3(2.95,1.84,1.08),PI if z>10 else 0.0)
		var pallet := _unit(room,Vector3(x,0,11.0),"bunker_pallet",Vector3(2.35,0.19,1.44))
		for j in 2:
			_unit(pallet,Vector3(-0.55+j*1.1,0.19,0),"bunker_ammo_crate" if c.attitude=="hostile" else "bunker_crate",Vector3(1,0.76,1.04))
	if not powered: return
	_light(room,Vector3(10,2.4,-12),Color("ffda91"))
	_light(room,Vector3(-17,2.4,10),Color("a4c3bf"))
	_light(room,Vector3(10,2.4,12),Color("c5c29a"))
