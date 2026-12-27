extends RefCounted

# All squad members are candidates, not just the current player-controlled leader.
static func players(owner: Node3D, radius: float) -> Array[PlayerController]:
	var result: Array[PlayerController] = []
	var nodes := owner.get_tree().get_nodes_in_group("squad_members")
	for node in owner.get_tree().get_nodes_in_group("player"):
		if node not in nodes: nodes.append(node)
	for node in nodes:
		var actor := node as PlayerController
		if is_instance_valid(actor) and actor.current_hp > 0 and absf(actor.global_position.y - owner.global_position.y) < 2.0 and owner.global_position.distance_squared_to(actor.global_position) <= radius * radius:
			result.append(actor)
	return result

static func clear(owner: Node3D, from: Vector3, to: Vector3, mask: int = 1) -> bool:
	return owner.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,mask)).is_empty()

static func beam_hits(owner: Node3D, actor: PlayerController, target: Vector3, cone_cos: float = 0.86) -> bool:
	if not is_instance_valid(actor) or actor.flashlight == null or not actor.flashlight.is_visible_in_tree():
		return false
	var light := actor.flashlight
	if light.light_energy<=0 or actor.current_hp<=0:
		return false
	var direction := target - light.global_position
	var dist := direction.length()
	if dist<=0.01 or dist>light.spot_range:
		return false
	var facing := (-light.global_basis.z).normalized().dot(direction/dist)
	var edge := cos(deg_to_rad(light.spot_angle))
	var threshold := lerpf(edge,maxf(edge,cone_cos),smoothstep(2.0,light.spot_range,dist))
	# A near target can intersect the beam with its upper body.
	var raised := target+Vector3.UP*0.36
	var upper := raised-light.global_position
	if facing>=threshold and clear(owner,light.global_position,target):
		return true
	return upper.length()<=light.spot_range and (-light.global_basis.z).normalized().dot(upper.normalized())>=threshold and clear(owner,light.global_position,raised)

static func mount(body: CharacterBody3D, key: String, fallback: String, color: Color, height: float, radius: float, fixed: bool = false) -> void:
	var visual := preload("res://scripts/visual/actor_visual.gd")
	var skin = visual.mount(body,body,[key,Color.WHITE,height],not fixed)
	if skin == null: skin = visual.mount(body,body,[fallback,color,height],not fixed)
	if body.get_node_or_null("MeshInstance3D") != null and skin != null:
		body.get_node("MeshInstance3D").hide()
	if body.get_node_or_null("CollisionShape3D") == null:
		var collider := CollisionShape3D.new()
		collider.name = "CollisionShape3D"
		var shape := CapsuleShape3D.new()
		shape.radius = radius
		shape.height = maxf(radius * 2.0,height)
		collider.shape = shape
		collider.position.y = height * 0.5
		body.add_child(collider)
	if skin == null and body.get_node_or_null("MeshInstance3D") == null:
		var mesh := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = radius
		capsule.height = maxf(radius * 2.0,height)
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		capsule.material = material
		mesh.mesh = capsule
		mesh.position.y = height*0.5
		body.add_child(mesh)
	body.collision_layer = 4
	body.collision_mask = 11
	body.floor_snap_length = 0.35

static func attack(body: Node3D, cue: String, db: float = -6.0) -> void:
	var skin := body.get_node_or_null("ActorVisual")
	if skin != null and skin.has_method("perform_attack"):
		skin.perform_attack()
	AudioManager.play_at(cue,body.global_position,db,24.0)

static func fear(actor: PlayerController, amount: int) -> void:
	var origin := ExpeditionManager._raid_origins.get(actor.get_instance_id()) as ResidentController
	if is_instance_valid(origin):
		# Apply the actual individual resident's persistent sanity, not the whole squad.
		origin.apply_social_deltas(0,-amount,0)

static func temporary_lock(actor: PlayerController, key: String, duration: float) -> void:
	var token := int(actor.get_meta(key,0)) + 1
	actor.set_meta(key,token)
	actor.get_tree().create_timer(duration,false,true).timeout.connect(func() -> void:
		if is_instance_valid(actor) and int(actor.get_meta(key,0)) == token:
			actor.remove_meta(key)
	)

static func stop(body: CharacterBody3D) -> void:
	body.velocity.x = 0.0
	body.velocity.z = 0.0

static func walk(body: CharacterBody3D, dest: Vector3, speed: float, delta: float) -> void:
	var direction := dest - body.global_position
	direction.y = 0.0
	if direction.length_squared() > 0.04:
		direction = direction.normalized()
		body.velocity.x = move_toward(body.velocity.x,direction.x*speed,delta*16.0)
		body.velocity.z = move_toward(body.velocity.z,direction.z*speed,delta*16.0)
		body.rotation.y = lerp_angle(body.rotation.y,atan2(-direction.x,-direction.z),minf(1.0,delta*10.0))
	else: stop(body)
