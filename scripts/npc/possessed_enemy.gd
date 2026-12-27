class_name PossessedEnemy
extends CharacterBody3D

enum State { SEEK_DOOR, ATTACK_DOOR, CHASE_TARGET }

const ENEMY_CONFIG_PATH := "res://data/default_enemy_config.tres"
const BUILDING_CONFIG_PATH := "res://data/default_building_config.tres"

@export var config: EnemyConfig
@export var building_config: BuildingConfig

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var visual_mesh: Node3D = $MeshInstance3D

var current_hp: int = 70

var _state: State = State.SEEK_DOOR
var _target_door: BlastDoor = null
var _target_entity: Node3D = null
var patrol: Array[Vector3] = []
var _patrol_index := 0
var _attack_timer: float = 0.0
var _breath_timer: float = 5.0
var _repath_timer: float = 0.0
var _is_dead: bool = false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _camera_rig: IsoCameraRig = null
var _alert_pos: Vector3 = Vector3.ZERO
var _alert_timer: float = 0.0
var _blind_timer: float = 0.0
var _light_check_timer: float = 0.0
var _speed_mult: float = 1.0
var _last_seen: Vector3 = Vector3.INF
var _memory_left := 0.0
var _look_left := 0.0
var _light_source: PlayerController
var has_slime_cuirass: bool = true
var concentrate_attracted: bool = true

func _ready() -> void:
	var actor_visual = preload("res://scripts/visual/actor_visual.gd")
	var key: String = "possessed_lore" if ResourceLoader.exists("res://assets/characters/possessed_lore.glb") else ("infected" if get_instance_id() % 9 == 0 else "human_possessed")
	var skin = actor_visual.mount(self, self, [key, Color.WHITE, 1.85], false)
	if skin != null:
		visual_mesh.hide()
		visual_mesh = skin
	if config == null:
		config = load(ENEMY_CONFIG_PATH) as EnemyConfig
	assert(config != null, "Не найден EnemyConfig: " + ENEMY_CONFIG_PATH)
	if building_config == null:
		building_config = load(BUILDING_CONFIG_PATH) as BuildingConfig
	current_hp = config.max_hp
	add_to_group("enemies")
	preload("res://scripts/visual/enemy_nameplate.gd").mount(self, "Одержимый", 1.85)
	GameManager.noise_made.connect(_on_noise_made)
	call_deferred("_connect_camera_floor_tracking")

func _physics_process(delta: float) -> void:
	if _is_dead:
		return
	if not is_on_floor():
		velocity.y -= _gravity * delta

	if DialogueManager.is_dialogue_active or GameManager.is_game_over:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	_attack_timer -= delta
	_breath_timer -= delta
	if _breath_timer<=0.0:
		_breath_timer=7.0+float(get_instance_id()%7)
		AudioManager.play_at("enemy_presence",global_position,-14.0,15.0)
	_repath_timer -= delta
	_alert_timer = maxf(0.0, _alert_timer - delta)
	_memory_left = maxf(0.0,_memory_left-delta)
	_look_left -= delta
	_blind_timer = maxf(0.0, _blind_timer - delta)
	_light_check_timer -= delta
	if _light_check_timer <= 0.0:
		_light_check_timer = 0.09
		_check_flashlight()
	_speed_mult = 1.0
	if _blind_timer > 0.0:
		_speed_mult = config.flashlight_slow_mult
	elif _is_in_lit_room():
		_speed_mult = config.lit_room_slow_mult

	if _blind_timer > 0.0 and is_instance_valid(_light_source):
		# Suppression drives it away, rather than merely slowing its approach.
		var retreat := global_position - _light_source.global_position
		retreat.y = 0.0
		retreat = retreat.normalized()
		velocity.x = retreat.x*config.move_speed*0.7
		velocity.z = retreat.z*config.move_speed*0.7
		_face_toward(_light_source.global_position,delta)
		move_and_slide()
		return
	match _state:
		State.SEEK_DOOR:
			_process_seek_door(delta)
		State.ATTACK_DOOR:
			_process_attack_door(delta)
		State.CHASE_TARGET:
			_process_chase(delta)

	move_and_slide()
	AudioManager.movement_foley(self,delta)
	if Vector2(velocity.x,velocity.z).length_squared()>0.1:
		_face_toward(global_position+velocity,delta)
	if _camera_rig != null:
		_on_camera_floor_changed(_camera_rig.get_current_floor_index())

func take_damage(amount: int) -> void:
	if _is_dead:
		return
	var final_damage: int = amount
	if has_slime_cuirass:
		final_damage = ceili(float(amount) * 0.55)
	current_hp = maxi(0, current_hp - final_damage)
	if current_hp>0 and final_damage>0:
		AudioManager.play_at("enemy_hit",global_position,-11.0,20.0)
	if current_hp == 0:
		_die()

func take_melee_damage(amount: int, _weapon_id: String = "") -> void:
	take_damage(amount)
	if has_slime_cuirass:
		has_slime_cuirass = false
		_spawn_cuirass_shards()

func _spawn_cuirass_shards() -> void:
	for i: int in range(randi_range(3, 4)):
		var shard := RigidBody3D.new()
		shard.name = "SlimeShard_%d" % i
		shard.mass = 0.2
		shard.continuous_cd = true
		shard.collision_layer = PhysicsManager.PROP_LAYER
		shard.collision_mask = PhysicsManager.WORLD_LAYER | PhysicsManager.CHARACTER_LAYER | PhysicsManager.PROP_LAYER
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.12, 0.08, 0.18)
		shape.shape = box
		shard.add_child(shape)
		get_parent().add_child(shard)
		shard.global_position = global_position + Vector3.UP * 0.8
		shard.apply_central_impulse(Vector3(randf_range(-2.5, 2.5), randf_range(1.5, 3.5), randf_range(-2.5, 2.5)))
		get_tree().create_timer(3.0).timeout.connect(func() -> void:
			if is_instance_valid(shard):
				shard.queue_free()
		)

func get_floor_index() -> int:
	var p: Node = get_parent()
	while p != null:
		if p is BuildingFloor:
			return (p as BuildingFloor).floor_index
		p = p.get_parent()
	var h: float = building_config.floor_height if building_config != null else 3.5
	return roundi(global_position.y / h)

func _die() -> void:
	_is_dead = true
	GameManager.register_kill()
	AudioManager.play_at("enemy_death",global_position,-4.0,26.0)
	queue_free()

func _process_seek_door(delta: float) -> void:
	if not patrol.is_empty():
		_state = State.CHASE_TARGET
		return
	if not _is_door_attackable(_target_door):
		_target_door = _find_attackable_door()
	if _target_door == null:
		_state = State.CHASE_TARGET
		return
	_repath_to(_target_door.global_position)
	if _horizontal_distance_to(_target_door.global_position) <= config.attack_range:
		_state = State.ATTACK_DOOR
		velocity.x = 0.0
		velocity.z = 0.0
		return
	_move_along_nav(delta)

func _process_attack_door(delta: float) -> void:
	if not _is_door_attackable(_target_door):
		_state = State.CHASE_TARGET
		return
	if _horizontal_distance_to(_target_door.global_position) > config.attack_range * 1.3:
		_state = State.SEEK_DOOR
		return
	velocity.x = 0.0
	velocity.z = 0.0
	_face_toward(_target_door.global_position, delta)
	if _attack_timer <= 0.0:
		_attack_timer = config.attack_interval
		_target_door.take_damage(config.door_damage)
		if visual_mesh.has_method("perform_attack"):
			visual_mesh.perform_attack()
		AudioManager.play_at("door_hit",_target_door.global_position,-3.0,30.0)

func _process_chase(delta: float) -> void:
	if _alert_timer > 0.0:
		_repath_to(_alert_pos)
		_move_along_nav(delta)
		return
	if _look_left <= 0.0:
		_look_left = 0.25
		_target_entity = _find_chase_target()
		if _target_entity != null:
			_last_seen = _target_entity.global_position
			_memory_left = 4.0
	if not is_instance_valid(_target_entity):
		_target_entity = null
		if _memory_left > 0.0 and _last_seen.is_finite() and _horizontal_distance_to(_last_seen)>1.3:
			_repath_to(_last_seen)
			_move_along_nav(delta)
			return
		if not patrol.is_empty():
			if NavigationServer3D.map_get_iteration_id(nav_agent.get_navigation_map()) == 0:
				return
			if _horizontal_distance_to(patrol[_patrol_index]) < 1.3:
				_patrol_index = (_patrol_index + 1) % patrol.size()
				_repath_timer = 0
			_repath_to(patrol[_patrol_index])
			_speed_mult *= 0.45
			_move_along_nav(delta)
			return
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)
		if _find_attackable_door() != null:
			_state = State.SEEK_DOOR
		return
	_repath_to(_target_entity.global_position)
	if _horizontal_distance_to(_target_entity.global_position) <= config.attack_range:
		var ray := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP, _target_entity.global_position + Vector3.UP, PhysicsManager.WORLD_LAYER)
		if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			_move_along_nav(delta)
			return
		velocity.x = 0.0
		velocity.z = 0.0
		_face_toward(_target_entity.global_position, delta)
		if _attack_timer <= 0.0:
			_attack_timer = config.attack_interval
			_attack_target(_target_entity)
			if visual_mesh.has_method("perform_attack"):
				visual_mesh.perform_attack()
		return
	_move_along_nav(delta)

func _attack_target(target: Node3D) -> void:
	if target is PlayerController:
		(target as PlayerController).take_damage(config.target_damage)
		AudioManager.play_at("enemy_attack",global_position,-5.0,20.0)
	elif target is ResidentController:
		var resident: ResidentController = target as ResidentController
		resident.apply_social_deltas(0, -config.resident_sanity_damage, config.resident_contamination_damage)
		AudioManager.play_at("enemy_attack",global_position,-5.0,20.0)

func _is_door_attackable(door: BlastDoor) -> bool:
	return is_instance_valid(door) and not door.is_open and door.current_hp > 0 and _get_node_floor(door) == get_floor_index()

func _find_attackable_door() -> BlastDoor:
	var best: BlastDoor = null
	var best_dist: float = INF
	for node: Node in get_tree().get_nodes_in_group("blast_doors"):
		var door: BlastDoor = node as BlastDoor
		if door == null or not _is_door_attackable(door):
			continue
		var dist: float = _horizontal_distance_to(door.global_position)
		if dist < best_dist:
			best_dist = dist
			best = door
	return best

func _find_chase_target() -> Node3D:
	var best: Node3D = null
	var best_dist: float = config.chase_radius
	var candidates: Array[Node] = []
	candidates.append_array(get_tree().get_nodes_in_group("player"))
	for actor in get_tree().get_nodes_in_group("squad_members"):
		if actor not in candidates: candidates.append(actor)
	candidates.append_array(get_tree().get_nodes_in_group("residents"))
	for node: Node in candidates:
		var body: Node3D = node as Node3D
		if body == null or _get_node_floor(body) != get_floor_index():
			continue
		if body is PlayerController and body.current_hp <= 0: continue
		if body is ResidentController and body.on_expedition: continue
		var dist: float = _horizontal_distance_to(body.global_position)
		var senses := preload("res://scripts/npc/monster_senses.gd")
		if dist <= best_dist and senses.clear(self,global_position+Vector3.UP,body.global_position+Vector3.UP):
			best_dist = dist
			best = body
	return best

func _get_node_floor(node: Node3D) -> int:
	if node.has_method("get_floor_index"):
		return int(node.get_floor_index())
	var p: Node = node.get_parent()
	while p != null:
		if p is BuildingFloor:
			return (p as BuildingFloor).floor_index
		p = p.get_parent()
	var h: float = building_config.floor_height if building_config != null else 3.5
	return roundi(node.global_position.y / h)

func _repath_to(world_pos: Vector3) -> void:
	if _repath_timer <= 0.0:
		_repath_timer = config.repath_interval
		nav_agent.target_position = world_pos

func _move_along_nav(_delta: float) -> void:
	if nav_agent.is_navigation_finished():
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var next_pos: Vector3 = nav_agent.get_next_path_position()
	var dir: Vector3 = next_pos - global_position
	dir.y = 0.0
	if dir.length_squared() > 0.001:
		dir = dir.normalized()
		velocity.x = dir.x * config.move_speed * _speed_mult
		velocity.z = dir.z * config.move_speed * _speed_mult

func _face_toward(world_pos: Vector3, delta: float) -> void:
	var dir: Vector3 = world_pos - global_position
	dir.y = 0.0
	if dir.length_squared() > 0.001:
		var target_angle: float = atan2(-dir.x, -dir.z)
		rotation.y = lerp_angle(rotation.y, target_angle, 10.0 * delta)

func _horizontal_distance_to(world_pos: Vector3) -> float:
	var diff: Vector3 = world_pos - global_position
	diff.y = 0.0
	return diff.length()

func _on_noise_made(world_pos: Vector3, radius: float) -> void:
	if _is_dead:
		return
	if absf(world_pos.y - global_position.y) > 2.0:
		return
	if _horizontal_distance_to(world_pos) <= radius:
		_alert_pos = world_pos
		_alert_timer = config.noise_alert_duration
		_state = State.CHASE_TARGET

func _is_in_lit_room() -> bool:
	var p: Node = get_parent()
	while p != null:
		if p is ModularRoom:
			return (p as ModularRoom).is_lit
		p = p.get_parent()
	var sector: ExpeditionSector = ExpeditionManager.active_sector
	if sector != null:
		return sector.is_position_in_lit_room(global_position)
	return false

func _check_flashlight() -> void:
	var senses := preload("res://scripts/npc/monster_senses.gd")
	for player in senses.players(self,16.0):
		if senses.beam_hits(self,player,global_position+Vector3.UP*0.9,config.flashlight_cone_cos):
			_light_source = player
			_blind_timer = config.flashlight_blind_duration
			return

func _connect_camera_floor_tracking() -> void:
	_camera_rig = get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if _camera_rig == null:
		_camera_rig = _find_camera_rig(get_tree().current_scene)
	if _camera_rig != null:
		_camera_rig.floor_changed.connect(_on_camera_floor_changed)
		_on_camera_floor_changed(_camera_rig.get_current_floor_index())

func _on_camera_floor_changed(active_camera_floor: int) -> void:
	if visual_mesh == null:
		return
	visual_mesh.visible = (get_floor_index() == active_camera_floor)
	var fallback_label := get_node_or_null("EnemyName") as Label3D
	if fallback_label != null:
		fallback_label.visible = visual_mesh.visible

func _find_camera_rig(node: Node) -> IsoCameraRig:
	if node is IsoCameraRig:
		return node as IsoCameraRig
	for child: Node in node.get_children():
		var found: IsoCameraRig = _find_camera_rig(child)
		if found != null:
			return found
	return null
