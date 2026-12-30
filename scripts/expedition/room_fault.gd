extends Area3D

const P := preload("res://scripts/expedition/interior_parts.gd")
const TYPES := ["Пробой кабеля","Сорванный паровой кран","Сигнальная растяжка"]
const ACTIONS := ["Обесточить кабель","Закрыть вентиль","Снять растяжку"]
const COLORS := [Color("dfa339"),Color("91b4b9"),Color("b45039")]
var kind := 0
var fixes: Dictionary
var key: String
var area: Area3D
var tripped := false

static func install(room: ModularRoom, memory: Dictionary, floor_seed: int) -> void:
	if room.has_meta("community_id") or room.has_meta("empty_hall"): return
	var zones: Array = room.get_meta("inner_zones",[])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([floor_seed,room.get_center_cell(),"faults"])
	if zones.is_empty() or rng.randf()>0.7: return
	var zone: Dictionary = zones[rng.randi_range(0,zones.size()-1)]
	var id := str(room.get_center_cell())+"/fault"
	var saved: Dictionary = memory.get_or_add("room_fixes",{})
	if saved.has(id): return
	var item = new()
	item.key = id
	item.fixes = saved
	item.kind = {"service":0,"workshop":0,"storage":2,"cold":1,"ruins":2}.get(room.get_meta("room_style"),rng.randi_range(0,2))
	# Place the switch on the approach, the hazard just behind the threshold.
	item.position = Vector3(zone.entry.x,0,zone.entry.y-zone.side.y*0.95)
	room.add_child(item)
	item.setup(zone.side.y)

func setup(side: float) -> void:
	add_to_group("room_faults")
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	P.collision(self,Vector3(0.8,1.2,0.8)).position.y = 0.6
	var color: Color = COLORS[kind]
	P.part(self,Vector3(0,0.1,0),Vector3(0.58,0.2,0.42),P.STEEL)
	P.part(self,Vector3(0,0.24,0),Vector3(0.4,0.1,0.32),color)
	P.label(self,Vector3.UP*1.15,TYPES[kind],10)
	area = Area3D.new()
	area.collision_layer = 0
	area.collision_mask = PhysicsManager.CHARACTER_LAYER
	area.position.z = side*1.9
	add_child(area)
	P.collision(area,Vector3(3.4,1.5,1.6)).position.y = 0.75
	for i in 7:
		var strip := P.part(area,Vector3(i*0.46-1.38,0.04,0),Vector3(0.12,0.025,1.4),color)
		strip.rotation.y = 0.23
	area.body_entered.connect(_cross)

func _cross(body: Node3D) -> void:
	if not body is PlayerController or fixes.has(key): return
	if kind==2:
		if tripped or (body.resident_data and body.resident_data.default_dialogue_id=="petya_intro"): return
		tripped = true
		GameManager.emit_noise(global_position,29.0)
		AudioManager.play_at("drop",global_position,0,29)
		EconomyManager.status_message.emit("Грохот растяжки привлёк внимание.")
		_resolve()
	else:
		body.take_damage(5 if kind==0 else 3)
		EconomyManager.status_message.emit(TYPES[kind]+" · отключите у входа")

func get_prompt_text() -> String:
	return "[SPACE] "+ACTIONS[kind]

func interact(actor: Node3D) -> void:
	if fixes.has(key) or actor.global_position.distance_to(global_position)>3.5: return
	AudioManager.play_at("repair",global_position,-8,8)
	EconomyManager.status_message.emit("Проход безопасен · "+TYPES[kind])
	_resolve()

func _resolve() -> void:
	fixes[key] = true
	queue_free()
