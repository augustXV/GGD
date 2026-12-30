extends RefCounted

# Fictional game collision, damage and target rules. Presentation consumes outcomes.
const CATALOG := preload("res://scripts/combat/armory_catalog.gd")
const MASK := 1 | 2 | 4 | (1<<18)
const OBSTRUCTION_MASK := 1 | 2
const VISUAL := preload("res://scripts/combat/shot_effects.gd")

static func same_floor(actor: PlayerController, target: Node3D) -> bool:
	if absf(actor.global_position.y-target.global_position.y)>2.0:
		return false
	if target.has_method("get_floor_index"):
		return actor.get_floor_index()==int(target.call("get_floor_index"))
	return true

static func can_damage(actor: PlayerController, target: Object) -> bool:
	return is_instance_valid(target) and target is Node3D and not target.is_queued_for_deletion() and not target is PlayerController and not target is ResidentController and same_floor(actor,target)

static func clear_path(actor: PlayerController, aim: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(actor.visual_pivot.global_position, aim, OBSTRUCTION_MASK, [actor.get_rid()])
	if GameManager.combat_profile_enabled: GameManager.combat_ray_queries += 1
	return actor.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

static func fire(actor: PlayerController, aim: Vector3, assisted: bool = false, cursor := Vector2.INF) -> Dictionary:
	return fire_outcome(actor, aim, assisted, cursor).get("damage", {})

static func fire_outcome(actor: PlayerController, aim: Vector3, assisted: bool = false, cursor := Vector2.INF) -> Dictionary:
	var measured_start := Time.get_ticks_usec() if GameManager.combat_profile_enabled else 0
	var outcome := resolve_ranged(actor, aim, assisted, cursor)
	if GameManager.combat_profile_enabled:
		GameManager.combat_last_resolve_usec = Time.get_ticks_usec() - measured_start
	if not outcome.is_empty():
		VISUAL.present(actor, outcome, assisted)
	return outcome

static func contacted_target(outcome: Dictionary) -> bool:
	return bool(outcome.get("fixture_hit", false)) or not outcome.get("damage", {}).is_empty()

# Remainders go to the center and mirrored pairs, never favoring one side.
static func ray_damage(total: int, count: int, distance_from_center: int, focus: float) -> int:
	var reserved := roundi(total * focus)
	total -= reserved
	var remainder := total % count
	var extra := remainder % 2 if distance_from_center == 0 else int(distance_from_center * 2 <= remainder)
	return floori(float(total) / count) + extra + (reserved if distance_from_center == 0 else 0)

static func resolve_ranged(actor: PlayerController, aim: Vector3, assisted: bool = false, cursor := Vector2.INF) -> Dictionary:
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
	var profile := CATALOG.fire_profile(gun)
	var rays: int = profile.rays
	var focus: float = profile.get("focus", 0.0)
	var center := rays >> 1
	spread *= float(stats.get("spread", 1.0)) * float(profile.spread)
	var total := maxi(1, roundi(float(config.shot_damage) * mult))
	GameManager.emit_noise(actor.global_position, ExpeditionManager.config.shot_noise_radius*float(stats.get("noise",1.0)))
	var impacts: Array[Dictionary] = []
	var fixture_hit := false
	var contact := PlayerController.ShotContact.MISS
	var space := actor.get_world_3d().direct_space_state
	var damage: Dictionary = {}
	var strikes: Array[Vector3] = []
	var paths := PackedVector3Array()
	var echo := PackedVector3Array()
	for i in rays:
		var offset := float(i - center) / maxi(1, center)
		var direction := forward.rotated(Vector3.UP, deg_to_rad(spread * offset))
		var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * config.fire_range, MASK, [actor.get_rid()])
		if GameManager.combat_profile_enabled: GameManager.combat_ray_queries += 1
		var hit := space.intersect_ray(query)
		if fixture and (hit.is_empty() or origin.distance_squared_to(hit.position)>origin.distance_squared_to(fixture.global_position)):
			if i == center:
				paths.append(fixture.global_position)
				fixture.shatter()
				fixture_hit = true
				impacts.append({"at": fixture.global_position, "normal": -forward, "organic": false})
			continue
		if family != "powder" and (family != "fire" or i % 2 == 0):
			paths.append(hit.get("position", query.to))
		if hit.is_empty():
			continue
		var where: Vector3 = hit["position"]
		var normal: Vector3 = hit["normal"]
		var collider: Object = hit["collider"]
		if collider is PlayerController or collider is ResidentController:
			contact = PlayerController.ShotContact.ALLY
		elif contact == PlayerController.ShotContact.MISS:
			contact = PlayerController.ShotContact.COVER
		var distinct := true
		for previous in strikes:
			if previous.distance_to(where) < 0.20:
				distinct = false
				break
		if distinct:
			strikes.push_back(where)
			impacts.append({"at": where + normal * 0.025, "normal": normal, "organic": collider is CharacterBody3D})
		if can_damage(actor, collider) and (collider.has_method("take_damage") or collider.has_method("hit_by")):
			var portion := ray_damage(total, rays, absi(i - center), focus)
			if portion == 0: continue
			damage[collider] = int(damage.get(collider, 0)) + portion
	# A single echo may jump to a nearby visible enemy, never through cover.
	if family=="anomaly" and not damage.is_empty():
		var source: Object = damage.keys()[0]
		if source is CollisionObject3D:
			var start: Vector3 = source.global_position+Vector3.UP*0.7
			for other in actor.get_tree().get_nodes_in_group("enemies"):
				if other in damage or not can_damage(actor, other) or not other.has_method("take_damage"): continue
				var end: Vector3 = other.global_position+Vector3.UP*0.7
				if start.distance_squared_to(end)>9.0: continue
				var ray := PhysicsRayQueryParameters3D.create(start,end,MASK,[source.get_rid()])
				if GameManager.combat_profile_enabled: GameManager.combat_ray_queries += 1
				if space.intersect_ray(ray).get("collider")==other:
					echo = PackedVector3Array([start, end])
					damage[other] = maxi(1,roundi(total*0.4))
					impacts.append({"at": end, "normal": Vector3.UP, "organic": true})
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
	if not damage.is_empty():
		contact = PlayerController.ShotContact.TARGET
	elif fixture_hit:
		contact = PlayerController.ShotContact.FIXTURE
	return {"family": family, "paths": paths, "echo": echo, "contact": contact, "damage": damage, "impacts": impacts, "direction": forward, "fixture_hit": fixture_hit}


static func resolve_melee(actor: PlayerController) -> Node3D:
	var forward: Vector3 = -actor.visual_pivot.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var config := actor.weapon_config
	var dmg_mult: float = actor.resident_data.raid_damage_mult if actor.resident_data != null else 1.0
	var candidates := actor.get_tree().get_nodes_in_group("enemies")
	candidates.append_array(actor.get_tree().get_nodes_in_group("archive_workers"))
	var target: Node3D
	var distance := INF
	for node: Node in candidates:
		var enemy := node as Node3D
		if not can_damage(actor,enemy): continue
		var offset := enemy.global_position-actor.global_position
		offset.y = 0.0
		var length := offset.length()
		if length > config.melee_range or forward.dot(offset.normalized()) <= 0.25 or length >= distance: continue
		if not clear_path(actor,enemy.global_position+Vector3.UP*0.9): continue
		if enemy.is_in_group("archive_workers"):
			if not enemy.visible or not enemy.call("sees",actor) or enemy.get("dazed")>0: continue
		elif not enemy.has_method("take_damage"):
			continue
		target = enemy
		distance = length
	if not is_instance_valid(target):
		return null
	var amount := roundi(config.melee_damage*dmg_mult)
	if target.is_in_group("archive_workers"):
		target.call("hit_by",actor,amount)
	else:
		if target.has_method("take_melee_damage"):
			target.call("take_melee_damage",amount,"melee")
		else:
			target.call("take_damage",amount)
		if is_instance_valid(target) and target is RigidBody3D:
			target.apply_central_impulse(forward*4.0+Vector3.UP)
		elif is_instance_valid(target) and target is CharacterBody3D:
			target.velocity += forward*4.0
	return target
