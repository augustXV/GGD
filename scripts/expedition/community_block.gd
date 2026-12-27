extends Node3D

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
	var idx := 0
	for person: Dictionary in c.people:
		if not bool(person.alive) or bool(person.away):
			continue
		var pos := shelter.to_global(Vector3(-3.0 + float(idx % 2) * 6, 0.2, -3.0 + float(idx / 2) * 4))
		if c.status == "ruined":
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
	body.add_child(SURFACE.wall_visual(size, kind))
	parent.add_child(body)
	return body
