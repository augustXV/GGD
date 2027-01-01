extends HeavyCargo

signal prompt_changed(text: String)

const CONTENTS := {"fridge":{"food":2},"desk":{"parts":1},"sofa":{"ammo":2},"armchair":{"meds":1},"table":{"food":1}}
var searched: Dictionary
const P := preload("res://scripts/expedition/interior_parts.gd")
const LABELS := {"sofa":"Диван", "armchair":"Кресло", "table":"Стол", "desk":"Письменный стол", "fridge":"Холодильник", "stool":"Табурет", "radio":"Радиоприёмник"}
const SIZES := {"sofa":Vector3(2.16,0.88,0.91), "armchair":Vector3(0.94,0.9,0.89), "table":Vector3(1.42,0.82,0.88), "desk":Vector3(1.7,0.84,0.86), "fridge":Vector3(0.86,1.85,0.83), "stool":Vector3(0.42,0.46,0.42), "radio":Vector3(0.49,0.32,0.22)}
var packed := false
var moved := false
var record: Dictionary
var item_key: String
var history: Dictionary

static func make(parent: Node3D, kind: String, pos: Vector3, key: String, memory: Dictionary, wear: int) -> Node3D:
	if not memory.has("furniture"):
		memory.furniture = {}
	var history_: Dictionary = memory.furniture
	if history_.get(key,{}).get("taken",false):
		return null
	var item = new()
	item.record = {"kind":kind,"wear":wear,"source":str(memory.get("floor_number","?")) + " · " + key.get_slice("/",0)}
	item.history = history_
	if not memory.has("searched_furniture"):
		memory.searched_furniture = {}
	item.searched = memory.searched_furniture
	item.item_key = key
	item.carry_type = CarryType.DUO if kind in ["sofa","desk","fridge"] else CarryType.SOLO
	var size: Vector3 = SIZES[kind]
	item.position = pos + Vector3.UP * (size.y/2 + 0.035)
	P.collision(item,size)
	var model := Node3D.new()
	item.add_child(model)
	if kind in ["sofa","armchair","desk","radio"]:
		model.rotation.y = PI
	model.position.y = -size.y/2
	draw(model,item.record)
	parent.add_child(item)
	if history_.has(key):
		var sector := FloorLayout.get_floor_of(parent)
		# The room can still move while the floor is assembled.
		item.set_deferred("global_transform", sector.global_transform * history_[key].pose)
	return item

func _ready() -> void:
	super._ready()
	freeze = true
	collision_layer = PhysicsManager.TRIGGER_LAYER | PhysicsManager.HEAVY_CARGO_LAYER
	add_to_group("household_items")
	if record.kind == "radio":
		remove_from_group("heavy_cargo")
		remove_from_group("interactables")

func get_prompt_text() -> String:
	if record.kind == "radio":
		return "[Space] Радиоприёмник в рюкзак (1)"
	var action := ""
	if CONTENTS.has(record.kind):
		action = " · осмотрено" if searched.has(item_key) else " · [Space] Обыскать"
	return "%s%s · износ %d/4 · [C] %s" % [LABELS[record.kind], action, record.wear, "вдвоём" if carry_type == CarryType.DUO else "одному"]

func interact(_actor: Node3D) -> void:
	if has_meta("archive_carried"):
		return
	if packed or carrier_front or not ExpeditionManager.is_expedition_active or not reachable(_actor):
		return
	if record.kind != "radio":
		if not CONTENTS.has(record.kind) or searched.has(item_key):
			EconomyManager.status_message.emit(get_prompt_text())
			return
		var contents: Dictionary = CONTENTS[record.kind]
		if record.wear == 4:
			contents = {}
		if not contents.is_empty() and not ExpeditionManager.collect_supplies(contents):
			EconomyManager.status_message.emit("Не хватает места в рюкзаке")
			return
		searched[item_key] = true
		if has_meta("archive_stored") and not contents.is_empty():
			get_meta("archive_stored").call(self,_actor)
		prompt_changed.emit(get_prompt_text())
		AudioManager.play_at("pickup",global_position,-9.0,12.0)
		EconomyManager.status_message.emit("Внутри только труха" if contents.is_empty() else "Найдено · " + EconomyManager.format_bundle(contents))
		if record.kind in ["desk","fridge"]:
			GameManager.emit_noise(global_position,16.0)
		return
	if not ExpeditionManager.can_take_cargo({}, "", "", 1):
		EconomyManager.status_message.emit("В рюкзаке нет места")
		return
	ExpeditionManager.pocket_load += 1
	ExpeditionManager.cargo_changed.emit()
	packed = true
	if has_meta("archive_stored"):
		get_meta("archive_stored").call(self,_actor)
	AudioManager.play_at("pickup",global_position,-9.0,12.0)
	collision_layer = 0
	hide()
	EconomyManager.status_message.emit("Радиоприёмник в рюкзаке")

func reachable(actor: Node3D) -> bool:
	if not actor or actor.global_position.distance_to(global_position) > 3.0:
		return false
	var ray := PhysicsRayQueryParameters3D.create(actor.global_position + Vector3.UP,global_position,PhysicsManager.WORLD_LAYER)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func pickup_duo(front: PlayerController, rear: PlayerController) -> bool:
	if not reachable(front) or not reachable(rear) or not super.pickup_duo(front,rear):
		return false
	_leave_lamp()
	return true

func pickup_solo(carrier: PlayerController) -> bool:
	if record.kind=="radio" or not reachable(carrier) or not super.pickup_solo(carrier):
		return false
	_leave_lamp()
	return true

func _leave_lamp() -> void:
	if has_meta("desk_lamp"):
		var lamp := get_meta("desk_lamp") as Node3D
		# Leave the lamp at the original location when the table is carried away.
		lamp.position.y -= SIZES[record.kind].y
		remove_meta("desk_lamp")

func drop_cargo() -> void:
	moved = true
	super.drop_cargo()
	freeze = true
	collision_layer = PhysicsManager.TRIGGER_LAYER | PhysicsManager.HEAVY_CARGO_LAYER
	var space := get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(global_position + Vector3.UP*0.3,global_position + Vector3.DOWN*4,PhysicsManager.WORLD_LAYER))
	if not hit.is_empty():
		global_position.y = hit.position.y + SIZES[record.kind].y * 0.5 + 0.035
	global_rotation = Vector3(0,snappedf(global_rotation.y,PI/2),0)

func throw_solo(_forward: Vector3) -> void:
	drop_cargo()

func depart(sector: ExpeditionSector, success: bool) -> void:
	var point := sector.get_exit_position()
	if success and (packed or _at_exit(point)):
		history[item_key] = {"taken":true}
		ExpeditionManager.furniture_stock.append(record.duplicate())
	elif moved or carrier_front != null:
		if carrier_front != null:
			drop_cargo()
		history[item_key] = {"pose":sector.global_transform.affine_inverse() * global_transform}

func _at_exit(point: Vector3) -> bool:
	return is_instance_valid(carrier_front) and carrier_front.global_position.distance_to(point) <= 7 and (carry_type == CarryType.SOLO or (is_instance_valid(carrier_rear) and carrier_rear.global_position.distance_to(point) <= 7))

static func draw(parent: Node3D, data: Dictionary) -> void:
	var kind: String = data.kind
	var dim: Vector3 = SIZES[kind]
	var keys := {"sofa":"retro_sofa","armchair":"bunker_armchair","table":"retro_table","desk":"custom_desk","fridge":"retro_fridge","stool":"bunker_stool","radio":"retro_radio"}
	if preload("res://scripts/visual/prop_visual.gd").mount(parent, keys[kind], Vector3.UP * dim.y * 0.5, dim) != null:
		return
	var wood := P.WOOD.darkened(0.06 * int(data.wear))
	match kind:
		"sofa","armchair":
			var cloth := Color("89563f") if kind == "sofa" else Color("577069")
			P.part(parent, Vector3(0,0.25,0),Vector3(dim.x,0.38,dim.z),wood)
			P.part(parent, Vector3(0,0.48,0),Vector3(dim.x-0.21,0.16,0.81),cloth)
			P.part(parent, Vector3(0,0.64,0.35),Vector3(dim.x,0.49,0.21),cloth.darkened(0.15))
			for sign_x in [-1,1]:
				P.part(parent,Vector3(sign_x*(dim.x/2-0.07),0.55,0),Vector3(0.14,0.24,0.9),wood)
			P.part(parent,Vector3(0.14,0.57,0),Vector3(0.25,0.01,0.28),Color("b09f84"))
		"fridge":
			P.part(parent,dim.y/2*Vector3.UP,dim,P.IVORY)
			P.part(parent,Vector3(0,1.36,-0.42),Vector3(0.86,0.035,0.03),P.DARK)
			P.part(parent,Vector3(0.31,1.07,-0.46),Vector3(0.046,0.36,0.09),P.STEEL)
		"radio":
			P.part(parent,dim.y/2*Vector3.UP,dim,wood)
			P.part(parent,Vector3(0,0.22,-0.12),Vector3(0.39,0.085,0.025),P.IVORY)
		_:
			P.part(parent,Vector3(0,dim.y-0.05,0),Vector3(dim.x,0.1,dim.z),wood)
			for x in [-1,1]:
				for z in [-1,1]:
					P.part(parent,Vector3(x*(dim.x/2-0.07),dim.y/2,z*(dim.z/2-0.07)),Vector3(0.065,dim.y-0.06,0.065),wood)
			if kind == "desk":
				P.part(parent,Vector3(0.53,0.39,0),Vector3(0.52,0.69,0.77),wood)
				P.part(parent,Vector3(-0.3,0.85,0),Vector3(0.37,0.022,0.29),P.IVORY).rotation.y = 0.27
