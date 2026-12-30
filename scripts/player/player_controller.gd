class_name PlayerController
extends CharacterBody3D

signal interaction_prompt_changed(prompt_text: String)
signal hp_changed(current_hp: int, max_hp: int)
signal contamination_changed(value: int)

const WEAPON_CONFIG_PATH := "res://data/default_weapon_config.tres"
const STEP_INTERVAL: float = 0.35
const SPRINT_STEP_INTERVAL: float = 0.22

@export var config: PlayerConfig
@export var weapon_config: WeaponConfig
@export var camera_rig: IsoCameraRig
@export var resident_data: ResidentData

@onready var visual_pivot: Node3D = $VisualPivot
@onready var flashlight: SpotLight3D = $VisualPivot/Flashlight
@onready var interaction_zone: Area3D = $VisualPivot/InteractionZone

var current_hp: int = 100
var contamination: int = 0
var slow_mult: float = 1.0
var is_sprinting: bool = false
var is_crouching: bool = false
var is_carrying_heavy: bool = false:
	set(value):
		is_carrying_heavy = value
		set_collision_mask_value(7,value)
var is_input_locked: bool = false

var _collision_shape: CollisionShape3D = null
var _standing_height: float = 1.8

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _current_target: Node = null
var _attack_cooldown: float = 0.0
var _step_timer: float = 0.0
var _is_dead: bool = false
var _contamination_damage_acc: float = 0.0
var _last_move_direction: Vector3 = Vector3.FORWARD
var _turn_slip_timer: float = 0.0

func _ready() -> void:
	floor_snap_length = 0.35
	_ensure_sprint_action()
	_ensure_crouch_action()
	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _collision_shape != null and _collision_shape.shape is CapsuleShape3D:
		_standing_height = (_collision_shape.shape as CapsuleShape3D).height
	assert(config != null, "Не назначен PlayerConfig в PlayerController!")
	if weapon_config == null:
		weapon_config = load(WEAPON_CONFIG_PATH) as WeaponConfig
	assert(weapon_config != null, "Не найден WeaponConfig: " + WEAPON_CONFIG_PATH)
	weapon_config = weapon_config.duplicate()
	current_hp = weapon_config.max_hp
	if camera_rig == null:
		camera_rig = get_tree().get_first_node_in_group("iso_camera") as IsoCameraRig
	if camera_rig == null:
		camera_rig = _find_camera_rig(get_tree().current_scene)
	_setup_warden_visual()
	if interaction_zone:
		interaction_zone.body_entered.connect(_on_interactable_entered)
		interaction_zone.area_entered.connect(_on_interactable_entered)

func _ensure_sprint_action() -> void:
	if not InputMap.has_action("sprint"):
		InputMap.add_action("sprint")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_SHIFT
		InputMap.action_add_event("sprint", ev)

func _ensure_crouch_action() -> void:
	if not InputMap.has_action("crouch"):
		InputMap.add_action("crouch")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_CTRL
		InputMap.action_add_event("crouch", ev)

func set_crouching(enabled: bool) -> void:
	if is_crouching == enabled:
		return
	is_crouching = enabled
	set_meta("visual_crouched", enabled)
	if is_crouching:
		is_sprinting = false
	if _collision_shape != null and _collision_shape.shape is CapsuleShape3D:
		var cap: CapsuleShape3D = _collision_shape.shape as CapsuleShape3D
		var target_h: float = _standing_height * 0.64 if is_crouching else _standing_height
		cap.height = target_h
		_collision_shape.position.y = target_h * 0.5
	if flashlight != null and visual_pivot != null:
		var base_y: float = 1.40 - visual_pivot.position.y
		flashlight.position.y = base_y - (0.38 if is_crouching else 0.0)

func _unhandled_input(event: InputEvent) -> void:
	if is_input_locked or has_meta("monster_stunned") or has_meta("fused_grabbed_by") or DialogueManager.is_dialogue_active or _is_dead or GameManager.is_game_over:
		return
	if ExpeditionManager.is_expedition_active and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_R,KEY_P]:
		Armory.service(self,event.physical_keycode==KEY_P)
		return
	if event.is_action_pressed("crouch"):
		set_crouching(not is_crouching)
	elif event.is_action_pressed("toggle_flashlight"):
		if has_meta("archive_lamp"):
			EconomyManager.status_message.emit("Фонарь у Завхозника. Проверьте учётную кучу.")
		elif has_meta("flashlight_disabled"):
			EconomyManager.status_message.emit("Батарея фонаря разряжена, подождите.")
		else:
			set_flashlight_enabled(not flashlight.visible)
			AudioManager.play_at("flashlight",global_position,-7.0,8.0)
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_G and ExpeditionManager.is_expedition_active:
		_use_chemical_on_slime()
	elif event.is_action_pressed("interact") and is_instance_valid(_current_target):
		_current_target.interact(self)
	elif event.is_action_pressed("attack"):
		_try_attack()

func _physics_process(delta: float) -> void:
	Armory.tick(self,delta)
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	if _is_dead or DialogueManager.is_dialogue_active or camera_rig == null or GameManager.is_game_over:
		is_sprinting = false
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	if is_input_locked:
		return
	if has_meta("monster_stunned") or has_meta("fused_grabbed_by"):
		velocity = Vector3.ZERO
		return
	_refresh_interaction()

	_handle_movement(delta)
	_handle_aim_rotation(delta)
	move_and_slide()
	_check_sprint_door_bash()
	_handle_footsteps(delta)
	_handle_contamination(delta)

func set_flashlight_enabled(enabled: bool) -> void:
	if flashlight != null:
		flashlight.visible = enabled and not has_meta("flashlight_disabled") and not has_meta("archive_lamp")

func _use_chemical_on_slime() -> void:
	var senses := preload("res://scripts/npc/monster_senses.gd")
	var closest: Node3D
	var distance := 3.5
	for node in get_tree().get_nodes_in_group("slimeneeks"):
		var slime := node as Node3D
		if not is_instance_valid(slime) or slime.is_queued_for_deletion(): continue
		var d := slime.global_position.distance_to(global_position)
		if d < distance and senses.clear(self,global_position+Vector3.UP*0.6,slime.global_position+Vector3.UP*0.35):
			closest = slime
			distance = d
	if closest == null:
		EconomyManager.status_message.emit("Слизневик должен быть рядом, в пределах 3,5 м.")
		return
	if EconomyManager.try_spend({"meds":1}):
		closest.apply_chemical_damage(1)
	else:
		EconomyManager.status_message.emit("Нет химии для уничтожения Слизневика.")

func take_damage(amount: int) -> void:
	if _is_dead:
		return
	var agent := get_node_or_null("SquadMateAI") as SquadMateAI
	if amount > 0 and agent != null and agent.current_command in [SquadMateAI.Command.INTERACT, SquadMateAI.Command.DRIVE]:
		agent.set_command(SquadMateAI.Command.FOLLOW)
		EconomyManager.status_message.emit("Ранение прервало задачу.")
	amount = roundi(amount*Armory.weapon(self).get("stats",{}).get("guard",1.0))
	current_hp = maxi(0, current_hp - amount)
	hp_changed.emit(current_hp, weapon_config.max_hp)
	AudioManager.play_at("hurt",global_position,-5.0,22.0)
	if amount > 15:
		for node: Node in get_tree().get_nodes_in_group("heavy_cargo"):
			var cargo: HeavyCargo = node as HeavyCargo
			if cargo != null:
				cargo.drop_if_carrier(self)
	if current_hp == 0:
		_die()

func get_floor_index() -> int:
	var p: Node = get_parent()
	while p != null:
		if p is BuildingFloor:
			return (p as BuildingFloor).floor_index
		p = p.get_parent()
	return roundi(global_position.y / 3.5)

func _die() -> void:
	if resident_data != null and resident_data.is_warden:
		_is_dead = true
		velocity = Vector3.ZERO
		GameManager.trigger_game_over("Командир погиб. Служба окончена." if GameManager.liquidator else "Управдом погиб. Блок остался без хозяина.")
		return
	var ai: SquadMateAI = get_node_or_null("SquadMateAI") as SquadMateAI
	if ai != null:
		if not ai.is_downed:
			ai.enter_downed()
		return
	_is_dead = true
	velocity = Vector3.ZERO
	GameManager.trigger_game_over("Командир погиб. Служба окончена." if GameManager.liquidator else "Управдом погиб. Блок остался без хозяина.")

func heal(amount: int) -> void:
	if _is_dead:
		return
	current_hp = mini(weapon_config.max_hp, current_hp + amount)
	hp_changed.emit(current_hp, weapon_config.max_hp)

func add_contamination(amount: int) -> void:
	if _is_dead:
		return
	var resist: float = resident_data.raid_anomaly_resist if resident_data != null else 0.0
	var final_amount: int = maxi(0, roundi(float(amount) * (1.0 - resist)))
	contamination = clampi(contamination + final_amount, 0, 100)
	contamination_changed.emit(contamination)

func cleanse_contamination(amount: int) -> void:
	contamination = clampi(contamination - amount, 0, 100)
	contamination_changed.emit(contamination)

func _handle_contamination(delta: float) -> void:
	var exp_config: ExpeditionConfig = ExpeditionManager.config
	if contamination < exp_config.player_contamination_hp_threshold:
		_contamination_damage_acc = 0.0
		return
	_contamination_damage_acc += exp_config.player_contamination_hp_per_sec * delta
	if _contamination_damage_acc >= 1.0:
		var dmg: int = int(_contamination_damage_acc)
		_contamination_damage_acc -= float(dmg)
		take_damage(dmg)

func _try_attack() -> void:
	if is_carrying_heavy or _attack_cooldown > 0.0:
		return
	if Armory.prepare(self,false):
		_fire_shot()
	elif Armory.ready_rounds(self)<=0 or has_meta("archive_unarmed") or Armory.weapon(self).get("stats",{}).get("min_hp",100)<=0:
		_melee_strike()

func _fire_shot() -> void:
	_attack_cooldown = weapon_config.fire_cooldown
	var forward: Vector3 = -visual_pivot.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	velocity -= forward * 0.65 * float(Armory.weapon(self).get("stats",{}).get("recoil",1.0))
	preload("res://scripts/combat/shot_effects.gd").fire(self, visual_pivot.global_position + forward * weapon_config.fire_range)

func _melee_strike() -> void:
	var skin := visual_pivot.get_node_or_null("ActorVisual")
	if skin != null:
		skin.perform_attack()
	_attack_cooldown = weapon_config.melee_cooldown
	AudioManager.play_at("melee",global_position,-5.0,18.0)
	var forward: Vector3 = -visual_pivot.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var dmg_mult: float = resident_data.raid_damage_mult if resident_data != null else 1.0
	var candidates := get_tree().get_nodes_in_group("enemies")
	candidates.append_array(get_tree().get_nodes_in_group("archive_workers"))
	for node: Node in candidates:
		var enemy: Node3D = node as Node3D
		if enemy == null:
			continue
		var to_enemy: Vector3 = enemy.global_position - global_position
		if absf(to_enemy.y) > 2.0:
			continue
		to_enemy.y = 0.0
		if to_enemy.length() <= weapon_config.melee_range and forward.dot(to_enemy.normalized()) > 0.25:
			if enemy.is_in_group("archive_workers"):
				if not enemy.visible or not enemy.call("sees",self) or enemy.get("dazed")>0:
					continue
				enemy.call("hit_by",self,roundi(weapon_config.melee_damage*dmg_mult))
				return
			if enemy.has_method("take_damage"):
				if enemy.has_method("take_melee_damage"):
					enemy.call("take_melee_damage", roundi(float(weapon_config.melee_damage) * dmg_mult), "melee")
				else:
					enemy.call("take_damage", roundi(float(weapon_config.melee_damage) * dmg_mult))
				if enemy is RigidBody3D:
					(enemy as RigidBody3D).apply_central_impulse(forward * 4.0 + Vector3.UP)
				elif enemy is CharacterBody3D:
					(enemy as CharacterBody3D).velocity += forward * 4.0
			return

func _handle_footsteps(delta: float) -> void:
	var horizontal_speed: float = Vector2(velocity.x, velocity.z).length()
	if horizontal_speed > 0.8 and is_on_floor():
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = SPRINT_STEP_INTERVAL if is_sprinting else (STEP_INTERVAL * 1.35 if is_crouching else STEP_INTERVAL)
			var vol_db: float = -7.0 if is_sprinting else (-19.0 if is_crouching else -10.0)
			AudioManager.footstep(self,vol_db)
			if is_sprinting:
				var noise_mult: float = resident_data.raid_noise_mult if resident_data != null else 1.0
				GameManager.emit_noise(global_position, config.sprint_noise_radius * noise_mult)
	else:
		_step_timer = 0.0

func _check_sprint_door_bash() -> void:
	if not is_sprinting:
		return
	for i: int in range(get_slide_collision_count()):
		var col: KinematicCollision3D = get_slide_collision(i)
		var collider: Object = col.get_collider()
		if collider != null and collider.has_method("bash_open"):
			collider.call("bash_open", self)

func _handle_movement(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta

	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var camera: Camera3D = camera_rig.get_active_camera()
	var cam_basis: Basis = camera.global_transform.basis if camera != null else camera_rig.global_transform.basis
	var forward: Vector3 = Vector3(cam_basis.z.x, 0.0, cam_basis.z.z).normalized()
	var right: Vector3 = Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
	var direction: Vector3 = (right * input_dir.x + forward * input_dir.y).normalized()

	if Input.is_action_pressed("sprint") and direction != Vector3.ZERO and not is_carrying_heavy:
		if is_crouching:
			set_crouching(false)
		is_sprinting = true
	else:
		is_sprinting = false

	var char_mult: float = resident_data.raid_speed_mult if resident_data != null else 1.0
	var heavy_mult: float = 0.65 if is_carrying_heavy else 1.0
	var stance_mult: float = config.sprint_speed_mult if is_sprinting else (config.crouch_speed_mult if is_crouching else 1.0)
	var final_speed: float = Armory.mobility(self) * config.move_speed * slow_mult * char_mult * heavy_mult * stance_mult

	if direction != Vector3.ZERO:
		var acceleration: float = config.acceleration * (0.55 if is_carrying_heavy else 1.0)
		var reverse_dot: float = _last_move_direction.dot(direction)
		if reverse_dot < -0.48:
			_turn_slip_timer = 0.22
		_last_move_direction = direction
		var brake_friction: float = config.acceleration * (0.7 if _turn_slip_timer > 0.0 else 1.0)
		_turn_slip_timer = maxf(0.0, _turn_slip_timer - delta)
		velocity.x = move_toward(velocity.x, direction.x * final_speed, acceleration * delta)
		velocity.z = move_toward(velocity.z, direction.z * final_speed, acceleration * delta)
		velocity.x = move_toward(velocity.x, direction.x * final_speed, brake_friction * delta * 0.15)
		velocity.z = move_toward(velocity.z, direction.z * final_speed, brake_friction * delta * 0.15)
	else:
		var friction: float = config.acceleration * (0.7 if _turn_slip_timer > 0.0 else 1.0)
		_turn_slip_timer = maxf(0.0, _turn_slip_timer - delta)
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)
		velocity.z = move_toward(velocity.z, 0.0, friction * delta)

func _handle_aim_rotation(delta: float) -> void:
	var camera: Camera3D = camera_rig.get_active_camera()
	if camera == null:
		return
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var ray_origin: Vector3 = camera.project_ray_origin(mouse_pos)
	var ray_dir: Vector3 = camera.project_ray_normal(mouse_pos)
	var aim_plane: Plane = Plane(Vector3.UP, visual_pivot.global_position.y)
	var hit_point: Variant = aim_plane.intersects_ray(ray_origin, ray_dir)
	if hit_point != null:
		var look_target: Vector3 = hit_point as Vector3
		var direction: Vector3 = (look_target - visual_pivot.global_position)
		direction.y = 0.0
		if direction.length_squared() > 0.001:
			var target_angle: float = atan2(-direction.x, -direction.z)
			visual_pivot.rotation.y = lerp_angle(visual_pivot.rotation.y, target_angle, config.rotation_speed * delta)

func _on_interactable_entered(node: Node3D) -> void:
	if ExpeditionManager.is_expedition_active:
		# Let the physics tick resolve overlapping items and solid walls together.
		return
	if not is_instance_valid(_current_target) and node.has_method("interact") and node.has_method("get_prompt_text"):
		_set_current_interactable(node)

func _refresh_interaction() -> void:
	if not interaction_zone or not interaction_zone.monitoring:
		return
	var best: Node3D
	var score := INF
	var origin := visual_pivot.global_position
	var forward := -visual_pivot.global_basis.z
	var candidates: Array = []
	candidates.append_array(interaction_zone.get_overlapping_bodies())
	candidates.append_array(interaction_zone.get_overlapping_areas())
	for node: Node3D in candidates:
		if not node.has_method("interact") or not node.has_method("get_prompt_text") or node.is_queued_for_deletion():
			continue
		if node is HeavyCargo and (node.carrier_front or not node.visible):
			continue
		var offset := node.global_position - origin
		offset.y = 0
		var cost := offset.length() - forward.dot(offset.normalized()) * 1.4
		if node.is_in_group("raid_lamps"):
			# Doors and supplies remain easy to reach under a ceiling fixture.
			var cam := get_viewport().get_camera_3d()
			var pointed := cam and cam.unproject_position(node.global_position).distance_to(get_viewport().get_mouse_position()) < 16.0
			cost += -3.0 if pointed else 1.25
		if node is LootContainer and node.is_looted:
			cost += 10.0
		if cost >= score:
			continue
		var end := origin + offset
		if node.is_in_group("field_supplies") or node.is_in_group("shift_logs"):
			end.y = node.global_position.y + 0.25
		var ray := PhysicsRayQueryParameters3D.create(origin,end,PhysicsManager.WORLD_LAYER,[get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and hit.collider != node:
			continue
		score = cost
		best = node
	if best != _current_target or (not is_instance_valid(_current_target) and not is_same(_current_target,null)):
		_set_current_interactable(best)

func _set_current_interactable(target: Node) -> void:
	if is_instance_valid(_current_target) and _current_target.has_signal("prompt_changed") and _current_target.prompt_changed.is_connected(_on_target_prompt_updated):
		_current_target.prompt_changed.disconnect(_on_target_prompt_updated)
	_current_target = target
	if is_instance_valid(_current_target):
		if _current_target.has_signal("prompt_changed"):
			_current_target.prompt_changed.connect(_on_target_prompt_updated)
		interaction_prompt_changed.emit(_current_target.get_prompt_text())
	else:
		interaction_prompt_changed.emit("")

func _on_target_prompt_updated(new_text: String) -> void:
	interaction_prompt_changed.emit(new_text)

func _find_camera_rig(node: Node) -> IsoCameraRig:
	if node is IsoCameraRig:
		return node as IsoCameraRig
	for child: Node in node.get_children():
		var found: IsoCameraRig = _find_camera_rig(child)
		if found != null:
			return found
	return null

func _setup_warden_visual() -> void:
	if visual_pivot == null:
		return
	for child: Node in find_children("*", "VisualInstance3D", true, false):
		if child != flashlight and child.name != "WardenModel":
			(child as VisualInstance3D).visible = false
	var actor_visual = preload("res://scripts/visual/actor_visual.gd")
	var model = actor_visual.mount(self, visual_pivot, actor_visual.person(resident_data, resident_data == null), false, -visual_pivot.position.y)
	if model == null:
		var fallback := WardenVisualBuilder.new()
		fallback.name = "WardenModel"
		fallback.position.y = -visual_pivot.position.y
		visual_pivot.add_child(fallback)
		preload("res://scripts/visual/held_weapon_visual.gd").mount(self, visual_pivot, fallback)
	if flashlight != null:
		# Keep the source inside the player's collision radius (0.31m).
		flashlight.position = Vector3(-0.08, 1.40 - visual_pivot.position.y, -0.22)
		flashlight.shadow_enabled = true
		flashlight.shadow_bias = 0.035
		flashlight.shadow_normal_bias = 0.20
