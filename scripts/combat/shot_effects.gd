extends RefCounted

# Gameplay pellets, not separate physics bodies. One ammo cost and one noise event per shot.
const PELLETS := 5
const MASK := 1 | 4 | (1<<18)
static var _spark_material: StandardMaterial3D
static var _flash_material: StandardMaterial3D

static func fire(actor: PlayerController, aim: Vector3, assisted: bool = false, cursor := Vector2.INF) -> Dictionary:
	var origin := actor.visual_pivot.global_position
	var forward := aim - origin
	var fixture: Node3D
	var sector := ExpeditionManager.active_sector
	if not assisted:
		forward.y = 0.0
		if sector and sector.lighting:
			var viewport := actor.get_viewport()
			fixture = sector.lighting.aimed(viewport.get_camera_3d(),cursor if cursor.is_finite() else viewport.get_mouse_position())
			if fixture and fixture.global_position.distance_to(origin)<=actor.weapon_config.fire_range:
				forward = fixture.global_position-origin
			else:
				fixture = null
	if forward.length_squared() < 0.001:
		return {}
	forward = forward.normalized()
	var config := actor.weapon_config
	var mult: float = actor.resident_data.raid_damage_mult if actor.resident_data != null else 1.0
	var spread: float = actor.resident_data.raid_spread_deg if actor.resident_data != null else 4.0
	var gun := Armory.weapon(actor)
	var stats: Dictionary = gun.get("stats",{})
	var family: String = gun.get("family","powder")
	var kills := GameManager.kill_count
	spread *= float(stats.get("spread",1.0)) * (4.0 if family=="fire" else 1.0)
	if family=="gauss": spread *= 0.12
	var total := maxi(1, roundi(float(config.shot_damage) * mult))
	var effects := Node3D.new()
	effects.name = "ShotEffects"
	actor.get_parent().add_child(effects)
	var muzzle := origin
	var held := actor.visual_pivot.get_node_or_null("ActorVisual/HeldWeaponVisual") as Node3D
	var candidate := origin + forward * 0.40 + actor.visual_pivot.global_basis.x * 0.22
	if held != null and held.is_visible_in_tree():
		candidate = held.call("front_point") if held.has_method("front_point") else held.to_global(Vector3(0.0, 0.055, -0.595))
	var clear := PhysicsRayQueryParameters3D.create(origin, candidate, MASK, [actor.get_rid()])
	if actor.get_world_3d().direct_space_state.intersect_ray(clear).is_empty():
		muzzle = candidate
	if held != null and held.has_method("kick"):
		held.call("kick")
	_flash(effects, muzzle, forward)
	AudioManager.play_at("shot", muzzle, -5.0 if assisted else -2.0, 48.0)
	GameManager.emit_noise(actor.global_position, ExpeditionManager.config.shot_noise_radius*float(stats.get("noise",1.0)))
	var space := actor.get_world_3d().direct_space_state
	var damage: Dictionary = {}
	var strikes: Array[Vector3] = []
	for i in PELLETS:
		var offset := float(i - PELLETS / 2) / float(PELLETS / 2)
		var direction := forward.rotated(Vector3.UP, deg_to_rad(spread * offset))
		var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * config.fire_range, MASK, [actor.get_rid()])
		var hit := space.intersect_ray(query)
		if fixture and (hit.is_empty() or origin.distance_squared_to(hit.position)>origin.distance_squared_to(fixture.global_position)):
			if i==PELLETS/2:
				fixture.shatter()
				_impact(effects,fixture.global_position,-forward,false)
			continue
		if hit.is_empty():
			continue
		var where: Vector3 = hit["position"]
		var normal: Vector3 = hit["normal"]
		var collider: Object = hit["collider"]
		var distinct := true
		for previous in strikes:
			if previous.distance_to(where) < 0.20:
				distinct = false
				break
		if distinct:
			strikes.push_back(where)
			_impact(effects, where + normal * 0.025, normal, collider is CharacterBody3D)
		if is_instance_valid(collider) and (collider.has_method("take_damage") or collider.has_method("hit_by")):
			var portion := int(total / PELLETS) + (1 if i < total % PELLETS else 0)
			damage[collider] = int(damage.get(collider, 0)) + portion
	# A single echo may jump to a nearby visible enemy, never through cover.
	if family=="anomaly" and not damage.is_empty():
		var source: Object = damage.keys()[0]
		if source is CollisionObject3D:
			var start: Vector3 = source.global_position+Vector3.UP*0.7
			for other in actor.get_tree().get_nodes_in_group("enemies"):
				if other in damage or not other is Node3D or not other.has_method("take_damage"): continue
				var end: Vector3 = other.global_position+Vector3.UP*0.7
				if start.distance_squared_to(end)>9.0: continue
				var ray := PhysicsRayQueryParameters3D.create(start,end,MASK,[source.get_rid()])
				if space.intersect_ray(ray).get("collider")==other:
					damage[other] = maxi(1,roundi(total*0.4))
					_impact(effects,end,Vector3.UP,true)
					break
	for collider: Object in damage:
		if not is_instance_valid(collider) or collider.is_queued_for_deletion():
			continue
		if collider is CharacterBody3D and (family=="industrial" or "bp_impact" in stats.get("effects",[])):
			collider.velocity += forward*4.0
		if family=="fire" and collider.has_method("apply_fire_damage"):
			collider.call("apply_fire_damage",damage[collider])
		elif (family=="lab" or "bp_lab" in stats.get("effects",[])) and collider.has_method("apply_chemical_damage"):
			collider.call("apply_chemical_damage",damage[collider])
		elif collider.has_method("hit_by"):
			collider.call("hit_by",actor,damage[collider])
		else:
			collider.call("take_damage", damage[collider])
		if collider is RigidBody3D and is_instance_valid(collider):
			collider.apply_central_impulse(forward * 3.0)
	if not gun.is_empty(): gun.kills += GameManager.kill_count-kills
	actor.get_tree().create_timer(0.50).timeout.connect(effects.queue_free)
	return damage

static func _material(color: Color, emission: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = emission
	if emission:
		m.emission = color
		m.emission_energy_multiplier = 2.0
	return m

static func _ball(parent: Node3D, at: Vector3, dim: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 6
	mesh.rings = 3
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	node.global_position = at
	node.scale = dim
	return node

static func _flash(parent: Node3D, at: Vector3, direction: Vector3) -> void:
	if _flash_material == null:
		_flash_material = _material(Color(1.0, 0.65, 0.22, 1.0), true)
	var flash := _ball(parent, at + direction * 0.12, Vector3(0.19, 0.18, 0.45), _flash_material)
	flash.look_at(at + direction * 2.0, Vector3.UP)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.36)
	light.light_energy = 2.5
	light.omni_range = 2.4
	light.shadow_enabled = true
	parent.add_child(light)
	light.global_position = at
	var fade := parent.get_tree().create_timer(0.085)
	fade.timeout.connect(flash.queue_free)
	fade.timeout.connect(light.queue_free)
	_puff(parent, at + direction * 0.24, direction * 0.26 + Vector3.UP * 0.18, Color(0.43, 0.43, 0.40, 0.22), 0.12, 0.36)

static func _puff(parent: Node3D, at: Vector3, drift: Vector3, color: Color, start: float, finish: float) -> void:
	var mat := _material(color)
	var smoke := _ball(parent, at, Vector3.ONE * start, mat)
	var tween := parent.create_tween().set_parallel(true)
	tween.tween_property(smoke, "global_position", at + drift, 0.38)
	tween.tween_property(smoke, "scale", Vector3.ONE * finish, 0.38)
	tween.tween_property(mat, "albedo_color", Color(color.r, color.g, color.b, 0.0), 0.42)

static func _impact(parent: Node3D, at: Vector3, normal: Vector3, organic: bool) -> void:
	var color := Color(0.28, 0.18, 0.16, 0.42) if organic else Color(0.62, 0.57, 0.48, 0.38)
	_puff(parent, at, normal * 0.12 + Vector3.UP * 0.22, color, 0.07, 0.30)
	if organic:
		return
	if _spark_material == null:
		_spark_material = _material(Color(1.0, 0.72, 0.38, 0.93), true)
	for i in 3:
		var spark := _ball(parent, at, Vector3(0.018, 0.018, 0.07), _spark_material)
		var direction := (normal + Vector3(float(i - 1) * 0.6, 0.35 + i * 0.24, float(1 - i) * 0.4)).normalized()
		spark.look_at(at + direction, Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT)
		var tween := parent.create_tween().set_parallel(true)
		tween.tween_property(spark, "global_position", at + direction * 0.40, 0.14)
		tween.tween_property(spark, "scale", Vector3.ZERO, 0.14)
