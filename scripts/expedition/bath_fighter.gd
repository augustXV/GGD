extends CharacterBody3D

const S := preload("res://scripts/npc/monster_senses.gd")
const Rig := preload("res://scripts/visual/marochny_rig.gd")
const P := preload("res://scripts/expedition/interior_parts.gd")
var hall
var role: String
var hp: int
var rig: Rig
var caption: Label3D
var delay := 0.8
var windup := 0.0
var aimed := Vector3.ZERO
var shells := 2
var path_delay := 0.0
var waypoint := Vector3.ZERO
var shield := false
var executing: PlayerController
var side := 1
var display: String
var warned := false
var shoved := false
var flung := Vector3.ZERO

func setup(parent: Node3D, kind: String, at: Vector3) -> void:
	hall = parent
	role = kind
	parent.add_child(self)
	position = at
	rotation.y = PI
	display = {"vasek":"Марочный Васёк","tolik":"Марочный Толик","grunt":"Замесник"}[role]
	hp = {"vasek":165,"tolik":95,"grunt":38}[role]
	var large := role=="vasek"
	shield = large
	if role=="grunt":
		S.mount(self,"male_a","guard",Color("696860"),1.8,0.34)
		P.part(self,Vector3(0.32,1.05,-0.03),Vector3(0.06,1.4,0.06),Color("864729"))
	else:
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.49 if large else 0.34
		capsule.height = 2.12 if large else 1.8
		shape.shape = capsule
		shape.position.y = capsule.height/2.0
		add_child(shape)
		floor_snap_length = 0.35
		rig = Rig.new()
		rig.build(self,large)
	collision_layer = 1<<18
	collision_mask = 1|2
	caption = preload("res://scripts/visual/enemy_nameplate.gd").mount(self, display, 2.12 if large else 1.8)

func engage() -> void:
	if hp>0 and not is_in_group("enemies"):
		add_to_group("enemies")

func hit_by(actor: PlayerController, amount: int) -> void:
	receive(amount,actor)

func take_damage(amount: int) -> void:
	receive(amount,ExpeditionManager.squad_manager.get_active_leader())

func receive(amount: int, source: Node3D) -> void:
	if hp<=0 or not hall.inside:
		return
	hall.start_fight()
	if source and shield and windup<=0 and -global_basis.z.dot(global_position.direction_to(source.global_position))>0.32:
		amount = maxi(1,amount/5)
		AudioManager.play_at("metal_prop",global_position)
	if rig:
		rig.flinch = 1
	hp = maxi(0,hp-amount)
	if hp==0:
		collision_layer = 0
		remove_from_group("enemies")
		caption.hide()
		AudioManager.play_at("enemy_death",global_position)
		if not rig:
			create_tween().tween_property(self,"rotation:x",-PI/2,0.38)
		hall.fallen(self)

func go(dest: Vector3, speed: float, dt: float) -> void:
	path_delay -= dt
	if path_delay<=0 or global_position.distance_squared_to(waypoint)<0.5:
		path_delay = 0.18
		waypoint = dest
		var nav := get_world_3d().navigation_map
		if NavigationServer3D.map_get_iteration_id(nav)>0 and not S.clear(self,global_position+Vector3.UP*0.4,dest+Vector3.UP*0.4):
			var route := NavigationServer3D.map_get_path(nav,global_position,dest,true)
			for point in route:
				if Vector2(point.x-global_position.x,point.z-global_position.z).length()>0.46:
					waypoint = point
					break
	S.walk(self,waypoint,speed,dt)
	velocity.y = -1
	move_and_slide()

func face(point: Vector3) -> void:
	var dir := point-global_position
	if Vector2(dir.x,dir.z).length()>0.01:
		rotation.y = atan2(-dir.x,-dir.z)

func step(dt: float, target: Node3D) -> void:
	if hp<=0 or not is_instance_valid(target):
		return
	delay = maxf(0,delay-dt)
	if flung.length_squared()>0.2:
		velocity = flung
		move_and_slide()
		flung = flung.move_toward(Vector3.ZERO,dt*18)
		return
	var panic: bool = hall.panic==self
	var gun := role=="tolik"
	shield = role=="vasek" and not panic and not hall.feud and windup<=0
	caption.text = display+" · "+str(hp)
	if windup>0:
		S.stop(self)
		windup -= dt
		caption.text = display + " · " + ("ОБРЕЗ!" if gun else ("ДОБИВАЕТ!" if executing else "ЗАМАХ!"))
		if windup<=0:
			if gun:
				shoot()
			else:
				swing()
		return
	var point := target.global_position
	var d := global_position.distance_to(point)
	var clear := S.clear(self,global_position+Vector3.UP,point+Vector3.UP)
	if gun:
		if not panic and not hall.feud and not warned and absf(position.x-hall.to_local(point).x)>12 and clear:
			warned = true
			hall.say("Толик: «Вась, сбоку заходят! Щит поверни!»")
			hall.vasek.face(point)
		if shells==0:
			if delay>0:
				caption.text = display + " · перезарядка"
				go(hall.to_global(Vector3(side*10,0,-7.7)),2.1 if hall.feud else 4.6,dt)
				return
			shells = 2
		if panic:
			go(hall.to_global(Vector3(side*36,0,-35)),5.0,dt)
		elif not clear or d>19:
			go(point,3.9,dt)
		elif not hall.feud and delay>0 and hall.vasek.hp>0 and hall.vasek.global_position.distance_to(point)>3:
			var behind: Vector3 = hall.vasek.global_position+point.direction_to(hall.vasek.global_position)*1.85
			go(behind,4.2,dt)
		elif d<5 and delay>0 and not hall.feud:
			go(hall.to_global(Vector3(side*12,0,-9)),4.1,dt)
		else:
			S.stop(self)
		if delay<=0 and d<21 and clear:
			aimed = point
			if panic:
				aimed.x += randf_range(-5,5)
				aimed.z += randf_range(-5,5)
			face(aimed)
			windup = 0.42
		return
	var big := role=="vasek"
	if big and not panic and not hall.feud and not shoved and not hall.is_downed(target):
		for follower in hall.fighters:
			if follower.role=="grunt" and follower.hp>0 and global_position.distance_to(follower.global_position)<2.4:
				follower.flung = global_position.direction_to(point)*9.0
				shoved = true
				rig.shove = 1
				hall.say("Васёк: «Куда назад?! Вперёд, я сказал!»")
				break
	if big and not panic and not hall.feud and hall.has_guards() and not hall.is_downed(target) and d>3:
		var cover: Vector3 = hall.to_global(Vector3(-10,0,-7.65))
		if hall.tolik.shells==0:
			cover = hall.tolik.global_position + hall.tolik.global_position.direction_to(point)*1.65
		if global_position.distance_to(cover)>0.85:
			go(cover,3.4,dt)
		else:
			S.stop(self)
			face(point)
		return
	if d>(2.15 if big else 1.45) or not clear:
		go(point,4.6 if panic else (3.3 if big else 3.8),dt)
		return
	S.stop(self)
	face(point)
	if delay<=0:
		aimed = point
		executing = target as PlayerController if big and hall.is_downed(target) else null
		windup = (0.83 if big else 0.34) if not panic else 0.47
		if executing:
			hall.say("Васёк: «Лежи, не дёргайся, ща я тебя в пол утрамбую!»")

func shoot() -> void:
	rig.impact = 1
	shells -= 1
	delay = 0.68 if shells else 3.8
	if not shells:
		side = -side
	S.attack(self,"shot")
	var start := global_position+Vector3.UP
	var direction := start.direction_to(aimed+Vector3.UP)
	var ray := PhysicsRayQueryParameters3D.create(start,start+direction*22,1|2|(1<<18),[get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var end: Vector3 = hit.position if hit else ray.to
	start = rig.muzzle.global_position
	var tracer := P.part(hall,hall.to_local((start+end)/2),Vector3(0.03,0.03,maxf(0.01,start.distance_to(end))),Color("ffc878"))
	if start.distance_to(end)>0.01:
		tracer.look_at(end)
	tracer.create_tween().tween_callback(tracer.queue_free).set_delay(0.09)
	if hit:
		hall.hit(self,hit.collider,16)

func swing() -> void:
	if rig:
		rig.impact = 1
	delay = 1.5 if role=="vasek" else 1.2
	S.attack(self,"melee")
	var victims: Array = []
	victims.append_array(hall.fighters)
	victims.append_array(ExpeditionManager.squad_manager.members)
	for other: Node3D in victims:
		if other==self or global_position.distance_to(other.global_position)>(2.6 if role=="vasek" else 1.85):
			continue
		if hall.panic!=self and -global_basis.z.dot(global_position.direction_to(other.global_position))<0.45:
			continue
		if not S.clear(self,global_position+Vector3.UP,other.global_position+Vector3.UP):
			continue
		if other==executing and hall.is_downed(other):
			var ai := other.get_node("SquadMateAI") as SquadMateAI
			ai.downed_timer = maxf(0,ai.downed_timer-30)
			hall.say("Удар кувалды · у раненого на 30 секунд меньше.")
		else:
			hall.hit(self,other,26 if role=="vasek" else 9)
	executing = null

