extends CharacterBody3D

const SENSE := preload("res://scripts/npc/monster_senses.gd")
const P := preload("res://scripts/expedition/interior_parts.gd")
const PLATE := preload("res://scripts/visual/enemy_nameplate.gd")
const DROP := preload("res://scripts/interactables/backpack_drop.gd")
const TITLES := {"woodlouse":"Бетоноед","lost":"Ликвидатор-Потеряшка","lift":"Лифтёр-Кадавр"}
const REWARDS := {"woodlouse":"lime_sac","lost":"parts","lift":"lift_cable"}
var kind: String
var hp: int
var target: PlayerController
var sense_time := 0.0
var cooldown := 0.0
var flee := 0.0
var escape := Vector3.ZERO
var weak := false
var windup := 0.0
var attack := ""
var hook_goal: Vector3
var cable: MeshInstance3D
var warning: MeshInstance3D
var gearbox: MeshInstance3D
var memory: Dictionary

func _ready() -> void:
	hp = {"woodlouse":36,"lost":85,"lift":320}[kind]
	if kind == "woodlouse":
		add_to_group("betonoeds")
		collision_layer = 4
		collision_mask = 11
		# Player shots travel horizontally through the 0.9 m weapon pivot.
		P.collision(self,Vector3(0.91,1.0,1.45)).position.y = 0.5
		for i in 7:
			var width := 0.96 - absf(i-3)*0.12
			var z := (i-3)*0.21
			var segment := P.part(self,Vector3(0,0.3,z),Vector3(width,width*0.6,0.22),Color("84817a").lightened(i%2*0.13))
			segment.rotation.x = (i-3)*0.12
			for side in [-1,1]:
				P.part(self,Vector3(width*0.5*side,0.15,z),Vector3(0.09,0.32,0.08),Color("47433e")).rotation.z = side*0.55
		PLATE.mount(self,TITLES[kind],0.68)
		return
	add_to_group("enemies")
	var boss := kind == "lift"
	var height := 2.6 if boss else 1.84
	SENSE.mount(self,"mutant_lore" if boss else "hazmat","mutant",Color.WHITE,height,0.68 if boss else 0.42,true)
	PLATE.mount(self,TITLES[kind],height)
	if not boss:
		P.part(self,Vector3(0,1.18,0.32),Vector3(0.38,0.84,0.26),Color("363e36"))
		P.part(self,Vector3(0,1.2,0.49),Vector3(0.27,0.7,0.19),Color("a44528"))
		P.part(self,Vector3(0,1.6,0.49),Vector3(0.08,0.14,0.08),Color("c29852"))
		return
	add_to_group("lift_cadavers")
	for side in [-1,1]:
		P.part(self,Vector3(side*0.63,1.6,0.22),Vector3(0.45,1.85,0.15),Color("555949")).rotation.z = -side*0.22
		for i in 3:
			P.part(self,Vector3(side*0.39,1.46+i*0.13,-0.29),Vector3(0.72,0.08,0.16),Color("323638")).rotation.z = side*0.25
	gearbox = P.part(self,Vector3(0,1.6,-0.49),Vector3(0.48,0.42,0.22),Color("9b522c"))
	P.part(self,Vector3(0.85,0.88,-0.27),Vector3(0.54,0.84,0.46),Color("414443"))
	cable = P.part(self,Vector3.ZERO,Vector3.ONE,Color("ba9765"))
	cable.hide()
	warning = MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 3.2
	disc.bottom_radius = 3.2
	disc.height = 0.025
	warning.mesh = disc
	var paint := StandardMaterial3D.new()
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.albedo_color = Color(1,0.3,0.05,0.36)
	warning.material_override = paint
	add_child(warning)
	warning.position.y = 0.05
	warning.hide()

func _sense() -> void:
	target = null
	var best := 18.0
	for actor in SENSE.players(self,18.0):
		var dist := global_position.distance_to(actor.global_position)
		if not SENSE.clear(self,global_position+Vector3.UP,actor.global_position+Vector3.UP):
			continue
		if kind == "lift" and not weak and actor.resident_data and actor.resident_data.default_dialogue_id == "lifter_intro":
			weak = true
			if not memory.get("petrovich_seen",false):
				memory.petrovich_seen = true
				SENSE.fear(actor,10)
				EconomyManager.status_message.emit("Михаил Саныч: Господи... Это ж Петрович с сорок пятого пролёта... Бейте в редуктор на груди, там кожух треснутый!")
			gearbox.material_override = gearbox.material_override.duplicate()
			gearbox.material_override.albedo_color = Color.ORANGE_RED
		if dist < best:
			target = actor
			best = dist

func _physics_process(delta: float) -> void:
	if GameManager.is_game_over or DialogueManager.is_dialogue_active or hp <= 0:
		return
	velocity.y = 0.0 if is_on_floor() else velocity.y - 18*delta
	cooldown -= delta
	if kind == "woodlouse":
		flee -= delta
		if flee > 0:
			SENSE.walk(self,global_position+escape,4.3,delta)
			if is_on_wall():
				escape = escape.rotated(Vector3.UP,1.4)
		else:
			SENSE.stop(self)
	elif windup > 0:
		windup -= delta
		if windup <= 0:
			_strike()
	else:
		sense_time -= delta
		if sense_time <= 0:
			sense_time = 0.2
			_sense()
		if is_instance_valid(target):
			_chase(delta)
		else:
			SENSE.stop(self)
	move_and_slide()

func _chase(delta: float) -> void:
	var at := target.global_position
	var gap := global_position.distance_to(at)
	if kind == "lift" and gap <= 10 and cooldown <= 0:
		SENSE.stop(self)
		rotation.y = atan2(global_position.x-at.x,global_position.z-at.z)
		attack = "slam" if gap < 3.0 else "hook"
		windup = 0.95 if attack == "slam" else 0.7
		hook_goal = at
		GameManager.emit_noise(global_position,26.0)
		AudioManager.play_at("door_hit",global_position,-3,25)
		if attack == "slam":
			warning.show()
		else:
			var end := at+Vector3.UP
			var start := global_position+Vector3.UP*1.5
			cable.global_position = (start+end)*0.5
			cable.look_at(end)
			cable.scale = Vector3(0.055,0.055,start.distance_to(end))
			cable.show()
	elif gap > 1.45:
		SENSE.walk(self,at,1.85 if kind=="lift" else 2.4,delta)
	else:
		SENSE.stop(self)
		if kind == "lost" and cooldown <= 0 and SENSE.clear(self,global_position+Vector3.UP,at+Vector3.UP):
			SENSE.attack(self,"enemy_attack")
			target.take_damage(16)
			cooldown = 1.3

func _strike() -> void:
	warning.hide()
	cable.hide()
	SENSE.attack(self,"door_hit")
	cooldown = 2.6 if attack=="slam" else 0.65
	for actor in SENSE.players(self,11.0):
		var offset := global_position - actor.global_position
		if not SENSE.clear(self,global_position+Vector3.UP,actor.global_position+Vector3.UP):
			continue
		if attack == "slam" and offset.length() <= 3.2:
			actor.take_damage(28)
		elif attack == "hook" and actor==target and actor.global_position.distance_to(hook_goal)<1.35:
			offset.y = 0
			actor.move_and_collide(offset.limit_length(maxf(0,offset.length()-1.55)))
			actor.take_damage(8)

func blocks_shot_from(at: Vector3) -> bool:
	var offset := at - global_position
	offset.y = 0
	return kind == "lost" and (-global_basis.z).dot(offset.normalized()) > 0.25

func hit_by(actor: PlayerController, amount: int) -> void:
	var offset := actor.global_position-global_position
	offset.y = 0
	var front := (-global_basis.z).dot(offset.normalized())
	match kind:
		"woodlouse":
			escape = -offset.normalized()
			_hurt(amount if offset.length()<=2.0 else maxi(1,roundi(amount*0.1)))
		"lost":
			_hurt(amount*3 if front < -0.55 else (0 if blocks_shot_from(actor.global_position) else amount))
		"lift":
			_hurt(amount*2 if weak and front>0.45 else amount)

func take_damage(amount: int) -> void:
	_hurt(maxi(1,roundi(amount*0.1)) if kind=="woodlouse" and amount>0 else amount)

func apply_fire_damage(amount: int) -> void:
	_hurt(amount)

func apply_chemical_damage(amount: int) -> void:
	_hurt(amount)

func _hurt(amount: int) -> void:
	if hp<=0 or amount<=0:
		return
	hp -= amount
	if kind=="woodlouse":
		flee = 4.0
		if escape.is_zero_approx():
			escape = global_basis.z
	if hp>0:
		return
	GameManager.register_kill()
	if kind=="lift": Armory.reward("lift",global_position+Vector3.RIGHT*0.65,weak)
	AudioManager.play_at("enemy_death",global_position,-6,20)
	var id: String = REWARDS[kind]
	var drop := DROP.new()
	if kind=="lost":
		drop.item = {"kind":"resource","id":"parts","label":"Детали РБХОПЗ","count":3}
	else:
		drop.item = {"kind":"request","id":id,"label":BaseEventManager.CATALOG.ITEMS[id]}
		memory[kind+"_dead"] = true
		memory[kind+"_loot"] = {id:drop.item}
		drop.pending = memory[kind+"_loot"]
		drop.drop_key = id
	get_parent().add_child(drop)
	drop.global_position = global_position
	queue_free()

