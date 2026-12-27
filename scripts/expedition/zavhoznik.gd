extends CharacterBody3D

const ART := preload("res://scripts/expedition/archive_art.gd")
const P := preload("res://scripts/expedition/interior_parts.gd")
const SHELL := Color("565537")
const HIDE := Color("392b25")
const OCHRE := Color("aa733d")
const INK := Color("171519")
const RED := Color("993429")

var body := Node3D.new()
var rig := Node3D.new()
var face := Node3D.new()
var legs: Array[Node3D] = []
var arms: Array[Node3D] = []
var parcel := Node3D.new()
var gun := Node3D.new()
var lamp := Node3D.new()
var walk := 0.0
var reach := 0.0
var chew := 0.0
var target: PlayerController
var next_point := Vector3.ZERO
var refresh := 0.0
var patrol := false
var hp := 80
var bite_delay := 0.0
var avoid_time := 0.0
var avoidance := Vector3.ZERO
var dazed := 0.0
const HIT_LAYER := 1<<18
var cargo: PhysicsBody3D
var find: PhysicsBody3D
var scan_delay := 0.0
var old_layer := 0
var was_frozen := false
var floor_target_time := 0.0
var skipped: PhysicsBody3D
var skip_time := 0.0

func _ready() -> void:
	add_to_group("archive_workers")
	preload("res://scripts/visual/enemy_nameplate.gd").mount(self, "Завхозник", 1.15)
	collision_layer = HIT_LAYER
	collision_mask = 1
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.31
	capsule.height = 1.08
	shape.shape = capsule
	shape.position.y = 0.54
	add_child(shape)
	add_child(rig)
	rig.scale = Vector3(0.5,0.61,0.65)
	rig.add_child(body)
	body.position.y = 0.77
	ART.oval(body,Vector3(0,0,-0.19),Vector3(1.18,1.02,1.55),HIDE)
	for j in 4:
		var plate := ART.oval(body,Vector3(0,0.15,-0.73+j*0.31),Vector3(1.29-0.05*abs(j-2),1.09,0.67),SHELL.lightened(j*0.035))
		plate.rotation.x = 0.32
	# Worn leather harness and a chipped enamel inventory tag.
	for s in [-1,1]:
		P.part(body,Vector3(s*0.3,0.638,-0.23),Vector3(0.105,0.06,1.11),HIDE)
		P.part(body,Vector3(s*0.3,0.681,-0.44),Vector3(0.15,0.04,0.12),ART.BRASS)
	P.part(body,Vector3(0,0.721,0.01),Vector3(0.55,0.044,0.36),RED).rotation.y = -0.12
	P.part(body,Vector3(0,0.749,0.01),Vector3(0.51,0.02,0.32),P.IVORY).rotation.y = -0.12
	var tag := Label3D.new()
	body.add_child(tag)
	tag.text = "№ %03d" % (get_index()+1)
	tag.font_size = 42
	tag.pixel_size = 0.003
	tag.outline_size = 0
	tag.modulate = INK
	tag.position = Vector3(0,0.763,0.01)
	tag.rotation = Vector3(-PI/2,-0.12,0)
	body.add_child(face)
	face.position = Vector3(0,0.07,0.57)
	ART.oval(face,Vector3.ZERO,Vector3(0.96,0.79,0.88),Color("746044"))
	for s in [-1,1]:
		ART.oval(face,Vector3(s*0.26,0.06,0.32),Vector3(0.32,0.34,0.19),INK)
		ART.oval(face,Vector3(s*0.24,0.12,0.405),Vector3(0.079,0.079,0.045),P.IVORY)
		ART.oval(face,Vector3(s*0.107,-0.15,0.4),Vector3(0.16,0.29,0.13),OCHRE).rotation.z = -s*0.37
		P.part(face,Vector3(s*0.31,0.46,0.13),Vector3(0.035,0.56,0.04),HIDE).rotation.z = -s*0.55
		ART.oval(face,Vector3(s*0.46,0.69,0.13),Vector3(0.1,0.15,0.11),OCHRE)
		for j in 3:
			var leg := Node3D.new()
			body.add_child(leg)
			legs.append(leg)
			leg.position = Vector3(s*0.45,-0.19,j*0.43-0.66)
			ART.oval(leg,Vector3(s*0.16,-0.09,0),Vector3(0.23,0.43,0.22),OCHRE).rotation.z = s*0.88
			ART.oval(leg,Vector3(s*0.27,-0.36,0),Vector3(0.145,0.43,0.16),HIDE)
			ART.oval(leg,Vector3(s*0.27,-0.51,0.06),Vector3(0.22,0.14,0.33),INK)
		var arm := Node3D.new()
		body.add_child(arm)
		arms.append(arm)
		arm.position = Vector3(s*0.48,-0.12,0.35)
		ART.oval(arm,Vector3(s*0.09,0,0.33),Vector3(0.25,0.28,0.85),HIDE)
		ART.oval(arm,Vector3(0,0,0.77),Vector3(0.31,0.35,0.4),OCHRE)
		for h in [-1,1]:
			ART.oval(arm,Vector3(-s*0.11,h*0.11,0.94),Vector3(0.11,0.11,0.3),ART.BRASS).rotation.y = -s*0.7
	parcel.name = "Parcel"
	rig.add_child(parcel)
	make_bundle(parcel)
	rig.add_child(gun)
	ART.PROP.mount_path(gun,"res://assets/weapons/custom_samopal.glb","custom_samopal",Vector3.ZERO,Vector3(0.18,0.33,1.08))
	gun.rotation.y = PI/2
	gun.scale = Vector3(1.55,1.4,1.85)
	gun.hide()
	rig.add_child(lamp)
	P.part(lamp,Vector3.ZERO,Vector3(0.7,0.25,0.25),INK)
	P.part(lamp,Vector3(0.33,0,0),Vector3(0.2,0.33,0.33),OCHRE)
	P.part(lamp,Vector3(0.44,0,0),Vector3(0.03,0.29,0.29),P.IVORY)
	lamp.hide()

func carrying() -> bool:
	return parcel.visible or gun.visible or lamp.visible or is_instance_valid(cargo)

func hit_by(actor: PlayerController, amount: int) -> void:
	if dazed>0 or not visible or amount<=0:
		return
	hp -= amount
	AudioManager.play_at("enemy_hit",global_position,-9,12)
	if hp<=0:
		dazed = 25
		collision_layer = 0
		rig.rotation.z = PI
		rig.position.y = 0.86
	get_parent().complain(self,actor,true)

func recover(dt: float) -> void:
	bite_delay = maxf(0,bite_delay-dt)
	if dazed<=0:
		return
	dazed = maxf(0,dazed-dt)
	if dazed==0:
		hp = 80
		collision_layer = HIT_LAYER
		rig.rotation.z = 0
		rig.position.y = 0

func bite(actor: PlayerController, dt: float) -> void:
	if not approach(actor.global_position,4.5,dt,1.18) or not sees(actor):
		reach = 0
		return
	if bite_delay>0:
		return
	reach += dt*3
	if reach>=1:
		reach = 0
		bite_delay = 1.45
		AudioManager.play_at("enemy_attack",global_position,-7,12)
		actor.take_damage(8)

func escape_from(actor: PlayerController) -> Vector3:
	var away := global_position-actor.global_position
	away.y = 0
	if away.length_squared()<0.01:
		away = Vector3.FORWARD
	var best := Vector3.ZERO
	var options := 0
	for angle in [0,45,-45,90,-90]:
		var dir := away.normalized().rotated(Vector3.UP,deg_to_rad(angle))
		var start := global_position+Vector3.UP*0.48
		var ray := PhysicsRayQueryParameters3D.create(start,start+dir*3.5,PhysicsManager.WORLD_LAYER)
		if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			if options==0:
				best = dir
			options += 1
	return best if options>=2 else Vector3.ZERO

func _avoid_creatures(dir: Vector3, dt: float) -> Vector3:
	avoid_time -= dt
	if avoid_time<=0:
		avoid_time = 0.2
		avoidance = Vector3.ZERO
		for other in get_tree().get_nodes_in_group("enemies"):
			if not other is PhysicsBody3D or other==self or other.is_in_group("archive_workers"):
				continue
			var away: Vector3 = global_position-other.global_position
			if away.length_squared()>25 or absf(away.y)>2 or not sees(other):
				continue
			away.y = 0
			var side := Vector3(-dir.z,0,dir.x)
			if side.dot(away)<0:
				side = -side
			avoidance += (side+away.normalized()*0.4)*(1.0-away.length()/5.0)
	var detour := (dir+avoidance.limit_length(1.1)).normalized()
	if avoidance!=Vector3.ZERO:
		var start := global_position+Vector3.UP*0.5
		var ray := PhysicsRayQueryParameters3D.create(start,start+detour*1.25,1)
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			return dir
	return detour

static func solo_load(actor: PlayerController) -> HeavyCargo:
	if actor.is_carrying_heavy:
		for item: HeavyCargo in actor.get_tree().get_nodes_in_group("heavy_cargo"):
			if item.carrier_front == actor and item.carry_type == HeavyCargo.CarryType.SOLO:
				return item
	return null

func _available(item: PhysicsBody3D) -> bool:
	if not is_instance_valid(item) or item.is_queued_for_deletion() or not item.is_visible_in_tree() or item.has_meta("archive_carried"):
		return false
	if item is HeavyCargo:
		return item.carry_type == HeavyCargo.CarryType.SOLO and not item.carrier_front
	return item.is_in_group("field_supplies") or item.is_in_group("physical_loot")

func search_floor(dt: float, heap: Vector3) -> PhysicsBody3D:
	scan_delay -= dt
	skip_time -= dt
	if not _available(find):
		find = null
	if scan_delay>0:
		return find
	scan_delay = 0.25
	var query := PhysicsShapeQueryParameters3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 7
	query.shape = sphere
	query.transform.origin = global_position
	query.collision_mask = PhysicsManager.TRIGGER_LAYER | PhysicsManager.PROP_LAYER | PhysicsManager.HEAVY_CARGO_LAYER
	var best := 49.0
	var next: PhysicsBody3D
	for hit in get_world_3d().direct_space_state.intersect_shape(query,64):
		var item := hit.collider as PhysicsBody3D
		if not _available(item) or (item==skipped and skip_time>0):
			continue
		if item.has_meta("archive_stored") and item.global_position.distance_to(heap)<6:
			continue
		var d := global_position.distance_squared_to(item.global_position)
		if d<best and absf(global_position.y-item.global_position.y)<1.4 and sees(item):
			best = d
			next = item
	if next!=find:
		floor_target_time = 0
		refresh = 0
	find = next
	return find

func fetch(dt: float) -> void:
	floor_target_time += dt
	if floor_target_time>6:
		skipped = find
		skip_time = 8
		find = null
		floor_target_time = 0
	elif approach(find.global_position,3.1,dt,0.92) and sees(find) and _available(find):
		take_item(find)

func take_item(item: PhysicsBody3D) -> void:
	if item is HeavyCargo and item.carrier_front:
		item.drop_cargo()
	cargo = item
	find = null
	target = null
	reach = 0
	refresh = 0
	old_layer = item.collision_layer
	item.collision_layer = 0
	item.set_meta("archive_carried",true)
	if item is RigidBody3D:
		was_frozen = item.freeze
		item.linear_velocity = Vector3.ZERO
		item.angular_velocity = Vector3.ZERO
		item.freeze = true
	_move_item()
	AudioManager.play_at("pickup",global_position,-11,10)

func _move_item() -> void:
	var height := 0.31 if cargo is StaticBody3D else 0.52
	cargo.global_position = to_global(Vector3(0,height+body.position.y*0.1,0.91))

func put_down(at: Vector3, stored: bool) -> void:
	if not is_instance_valid(cargo):
		return
	cargo.remove_meta("archive_carried")
	cargo.global_position = at + (Vector3.UP*0.45 if cargo is RigidBody3D else Vector3.ZERO)
	cargo.collision_layer = old_layer
	if cargo is HeavyCargo:
		cargo.drop_cargo()
		cargo.collision_layer = old_layer
	elif cargo is RigidBody3D:
		cargo.freeze = was_frozen
	if stored:
		cargo.set_meta("archive_stored",Callable(get_parent(),"reclaimed"))
	cargo = null
	AudioManager.play_at("drop",at,-10,12)

static func make_bundle(parent: Node3D) -> void:
	P.part(parent,Vector3.ZERO,Vector3(0.74,0.39,0.53),Color("946839"))
	P.part(parent,Vector3(0,0.09,0),Vector3(0.75,0.055,0.54),HIDE)
	P.part(parent,Vector3.ZERO,Vector3(0.074,0.41,0.55),P.IVORY)
	P.part(parent,Vector3(0.18,0,0.272),Vector3(0.22,0.12,0.01),RED)

func sees(actor: PhysicsBody3D) -> bool:
	var height := 0.78 if actor is PlayerController else 0.2
	var ray := PhysicsRayQueryParameters3D.create(global_position+Vector3.UP*0.5,actor.global_position+Vector3.UP*height,1,[get_rid(),actor.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func approach(goal: Vector3, speed: float, dt: float, radius: float) -> bool:
	var offset := goal-global_position
	offset.y = 0
	var arrived := offset.length() <= radius
	refresh -= dt
	if not arrived:
		if refresh <= 0 or global_position.distance_squared_to(next_point)<0.09:
			refresh = 0.19
			var map := get_world_3d().navigation_map
			next_point = goal
			# For the last few metres avoid detours to a neighbouring navmesh polygon.
			var start := global_position + Vector3.UP*0.5
			var direct := offset.length_squared() <= 9.0 and get_world_3d().direct_space_state.intersect_ray(
				PhysicsRayQueryParameters3D.create(start,start+offset,1,[get_rid()])).is_empty()
			if not direct and NavigationServer3D.map_get_iteration_id(map)>0:
				var path := NavigationServer3D.map_get_path(map,global_position,goal,true)
				if path.size()>1:
					next_point = path[1]
		offset = next_point-global_position
		offset.y = 0
	else:
		refresh = 0
	if not arrived and offset.length_squared()>0.01:
		offset = _avoid_creatures(offset.normalized(),dt)
	if offset.length_squared()>0.001:
		rotation.y = rotate_toward(rotation.y,atan2(offset.x,offset.z),dt*10)
	var desired := Vector3.ZERO if arrived else offset.normalized()*speed
	velocity = Vector3.ZERO if arrived else velocity.move_toward(desired,dt*24)
	velocity.y = -1
	move_and_slide()
	var pace := Vector2(get_real_velocity().x,get_real_velocity().z).length()
	var prev := walk
	walk += pace*dt*5.8
	if int(prev/PI)!=int(walk/PI):
		AudioManager.play_at("step_wood",global_position,-22,8)
	var stride := minf(1,pace/2.0)
	body.rotation.z = sin(walk)*stride*0.075
	body.position.y = 0.77+abs(sin(walk))*stride*0.055
	for j in legs.size():
		var swing := sin(walk+PI*(j%2))*stride
		legs[j].rotation.x = swing*0.53
		legs[j].position.y = -0.19+maxf(0,cos(walk+PI*(j%2)))*stride*0.095
	chew = maxf(0,chew-dt)
	face.rotation.x = 0.3+sin(chew*36)*0.16 if chew>0 else -reach*0.45
	for arm in arms:
		arm.rotation.x = -reach*0.8 if reach>0 else (0.07 if carrying() else 0.49)
	parcel.position = Vector3(0,body.position.y-0.17,1.19)
	gun.position = parcel.position
	lamp.position = parcel.position
	if is_instance_valid(cargo):
		_move_item()
	return arrived

