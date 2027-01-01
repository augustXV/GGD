class_name PlayerController
extends CharacterBody3D

signal interaction_prompt_changed(prompt_text: String)
signal hp_changed(current_hp: int, max_hp: int)
signal contamination_changed(value: int)
signal attack_feedback(result: int, armory_result: int, contact: bool)

# Actor-owned intent and interval; the existing hit/equipment rules stay intact.
enum LifeState { ACTIVE, DOWNED, RESCUED, DEAD }
enum AttackSource { PLAYER, SQUAD_AI }
enum AttackResult { READY, RANGED, MELEE, BLOCKED, NOT_OWNER, COOLDOWN, BUSY, UNAVAILABLE, INVALID_AIM, OBSTRUCTED }

const WEAPON_CONFIG_PATH := "res://data/default_weapon_config.tres"
const STEP_INTERVAL: float = 0.35
const SPRINT_STEP_INTERVAL: float = 0.22
# Rendering layer 20 isolates the carrier from their own flashlight shadows.
const FLASHLIGHT_OWNER_LAYER := 1 << 19

@export var config: PlayerConfig
@export var weapon_config: WeaponConfig
@export var camera_rig: IsoCameraRig
@export var resident_data: ResidentData

@onready var visual_pivot: Node3D = $VisualPivot
@onready var flashlight: SpotLight3D = $VisualPivot/Flashlight
@onready var interaction_zone: Area3D = $VisualPivot/InteractionZone

var current_hp: int = 100:
	set(value):
		current_hp = clampi(value,0,maxi(0,weapon_config.max_hp) if weapon_config != null else 100)
var contamination: int = 0
var slow_mult: float = 1.0
var is_sprinting: bool = false
var is_crouching: bool = false
var is_carrying_heavy: bool = false:
	set(value):
		is_carrying_heavy = value
		set_collision_mask_value(7,value)
var is_input_locked: bool = false:
	set(value):
		is_input_locked = value
		if value:
			_auto_weapon_id = 0

var _collision_shape: CollisionShape3D = null
var _standing_height: float = 1.8

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _current_target: Node = null
var _auto_weapon_id := 0
var _auto_cursor := Vector2.ZERO
var _attack_cooldown: float = 0.0
var _attack_committing: bool = false
enum ShotContact { MISS, COVER, ALLY, FIXTURE, TARGET }
var last_shot_contact := ShotContact.MISS
var attack_action_id: int = 0
var last_attack_result: AttackResult = AttackResult.READY
var last_armory_result: int = -1
var _step_timer: float = 0.0
var _is_dead: bool = false
var _raid_rescued: bool = false
var _temporary_locks: Dictionary = {}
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

func get_life_state() -> LifeState:
	if _is_dead: return LifeState.DEAD
	if _raid_rescued: return LifeState.RESCUED
	var ai := get_node_or_null("SquadMateAI") as SquadMateAI
	if ai != null and ai.is_downed: return LifeState.DOWNED
	return LifeState.ACTIVE

func is_combat_available() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and current_hp>0 and get_life_state()==LifeState.ACTIVE

func _can_act() -> bool:
	return (
		is_combat_available() and not get_tree().paused and not GameManager.is_game_over
		and not DialogueManager.is_dialogue_active
		and not has_meta("monster_stunned") and not has_meta("fused_grabbed_by")
	)

func can_player_input() -> bool:
	if not _can_act() or is_input_locked:
		return false
	var ai := get_node_or_null("SquadMateAI") as SquadMateAI
	return ai == null or (ai.is_leader and not ai.is_downed)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_auto_weapon_id = 0

func _input(event: InputEvent) -> void:
	# Release must work even when a UI control consumes the mouse event.
	if _auto_weapon_id == 0: return
	if event is InputEventMouseMotion:
		_auto_cursor = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_auto_weapon_id = 0

func _continue_fire() -> void:
	var gun := Armory.weapon(self)
	var hovered := get_viewport().gui_get_hovered_control()
	if not can_player_input() or is_carrying_heavy or gun.get("id", 0) != _auto_weapon_id \
			or (hovered != null and hovered.mouse_filter == Control.MOUSE_FILTER_STOP) \
			or has_meta("archive_unarmed") or Armory.ready_rounds(self) <= 0 \
			or gun.stats.min_hp <= 0 or gun.hot or gun.jam or gun.wait > 0.0:
		_auto_weapon_id = 0
		return
	if _attack_cooldown > 0.0: return
	if request_attack(AttackSource.PLAYER, Vector3.ZERO, _auto_cursor) != AttackResult.RANGED:
		_auto_weapon_id = 0

func _unhandled_input(event: InputEvent) -> void:
	if not can_player_input() or (event is InputEventKey and event.echo):
		return
	if ExpeditionManager.is_expedition_active and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_R,KEY_P]:
		get_viewport().set_input_as_handled()
		Armory.service(self,event.physical_keycode==KEY_P)
		return
	if event.is_action_pressed("crouch"):
		get_viewport().set_input_as_handled()
		set_crouching(not is_crouching)
	elif event.is_action_pressed("toggle_flashlight"):
		get_viewport().set_input_as_handled()
		if has_meta("archive_lamp"):
			EconomyManager.status_message.emit("Фонарь у Завхозника. Проверьте учётную кучу.")
		elif has_meta("flashlight_disabled"):
			EconomyManager.status_message.emit("Батарея фонаря разряжена, подождите.")
		else:
			set_flashlight_enabled(not flashlight.visible)
			AudioManager.play_at("flashlight",global_position,-7.0,8.0)
	elif event is InputEventKey and event.pressed and event.physical_keycode == KEY_G and ExpeditionManager.is_expedition_active:
		# SquadManager owns G in a squad; only the standalone actor handles it here.
		if not is_instance_valid(ExpeditionManager.squad_manager):
			get_viewport().set_input_as_handled()
			_use_chemical_on_slime()
	elif event.is_action_pressed("interact") and is_instance_valid(_current_target):
		get_viewport().set_input_as_handled()
		_current_target.interact(self)
	elif event.is_action_pressed("attack"):
		get_viewport().set_input_as_handled()
		if event is InputEventMouseButton:
			_auto_weapon_id = 0
			var gun := Armory.weapon(self)
			var result := request_attack(AttackSource.PLAYER, Vector3.ZERO, event.position)
			if event.button_index == MOUSE_BUTTON_LEFT and result in [AttackResult.RANGED, AttackResult.COOLDOWN] \
					and Armory.C.fire_profile(gun).automatic and can_player_input():
				_auto_weapon_id = gun.id
				_auto_cursor = event.position
		else:
			_try_attack()

func _physics_process(delta: float) -> void:
	Armory.tick(self,delta)
	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	if _auto_weapon_id != 0:
		_continue_fire()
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

# True means this intent belonged to chemistry, even if its resource was absent.
# False permits the squad to route G to its neutral search command.
func _use_chemical_on_slime(report_missing: bool = true) -> bool:
	if not can_player_input():
		return false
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
		if report_missing:
			EconomyManager.status_message.emit("Слизневик должен быть рядом, в пределах 3,5 м.")
		return false
	if EconomyManager.try_spend({"meds":1}):
		closest.apply_chemical_damage(1)
	else:
		EconomyManager.status_message.emit("Нет химии для уничтожения Слизневика.")
	return true

func take_damage(amount: int) -> void:
	if amount <= 0 or not is_combat_available():
		return
	var agent := get_node_or_null("SquadMateAI") as SquadMateAI
	if amount > 0 and agent != null and agent.current_command in [SquadMateAI.Command.INTERACT, SquadMateAI.Command.DRIVE]:
		agent.set_command(SquadMateAI.Command.FOLLOW)
		EconomyManager.status_message.emit("Ранение прервало задачу.")
	amount = maxi(0,roundi(amount*Armory.weapon(self).get("stats",{}).get("guard",1.0)))
	if amount==0: return
	current_hp -= amount
	hp_changed.emit(current_hp, weapon_config.max_hp)
	AudioManager.play_at("hurt",global_position,-5.0,22.0)
	var skin := visual_pivot.get_node_or_null("ActorVisual") as ActorVisual
	if skin != null: skin.react_to_hit()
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
		if not mark_dead(): return
		GameManager.trigger_game_over("Командир погиб. Служба окончена." if GameManager.liquidator else "Управдом погиб. Блок остался без хозяина.")
		return
	var ai: SquadMateAI = get_node_or_null("SquadMateAI") as SquadMateAI
	if ai != null:
		if not ai.is_downed:
			ai.enter_downed()
		return
	if not mark_dead(): return
	GameManager.trigger_game_over("Командир погиб. Служба окончена." if GameManager.liquidator else "Управдом погиб. Блок остался без хозяина.")

# Timed statuses belong to the actor's tree, never to captured freed nodes.
func apply_temporary_lock(key: String, duration: float) -> void:
	if duration<=0 or not is_combat_available(): return
	var old := _temporary_locks.get(key) as Timer
	if is_instance_valid(old):
		old.stop()
		old.queue_free()
	var timer := Timer.new()
	timer.one_shot = true
	timer.process_callback = Timer.TIMER_PROCESS_PHYSICS
	timer.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(timer)
	_temporary_locks[key] = timer
	set_meta(key,true)
	timer.timeout.connect(_expire_temporary_lock.bind(key,timer))
	timer.start(duration)

func _expire_temporary_lock(key: String, timer: Timer) -> void:
	if _temporary_locks.get(key)==timer:
		_temporary_locks.erase(key)
		if has_meta(key): remove_meta(key)
	timer.queue_free()

func clear_combat_transients() -> void:
	for key: String in _temporary_locks.keys():
		var timer := _temporary_locks[key] as Timer
		if is_instance_valid(timer):
			timer.stop()
			timer.queue_free()
		if has_meta(key): remove_meta(key)
	_temporary_locks.clear()
	if has_meta("fused_grabbed_by"):
		var grabber_id := int(get_meta("fused_grabbed_by"))
		if is_instance_id_valid(grabber_id):
			var grabber := instance_from_id(grabber_id) as SrosshiesyaEnemy
			if is_instance_valid(grabber) and grabber.grab_target==self:
				grabber.release()
		if has_meta("fused_grabbed_by"): remove_meta("fused_grabbed_by")
	for key: String in ["monster_stunned","flashlight_disabled"]:
		if has_meta(key): remove_meta(key)

func mark_dead() -> bool:
	if _is_dead or _raid_rescued: return false
	_is_dead = true
	var had_hp := current_hp>0
	current_hp = 0
	is_input_locked = true
	is_sprinting = false
	velocity = Vector3.ZERO
	clear_combat_transients()
	var ai := get_node_or_null("SquadMateAI") as SquadMateAI
	if ai != null:
		ai.release_carry_links()
		ai.is_downed = false
	for cargo: HeavyCargo in get_tree().get_nodes_in_group("heavy_cargo"):
		cargo.drop_if_carrier(self)
	is_carrying_heavy = false
	if had_hp: hp_changed.emit(current_hp,weapon_config.max_hp)
	return true

func mark_rescued() -> bool:
	if get_life_state()!=LifeState.DOWNED: return false
	_raid_rescued = true
	is_input_locked = true
	velocity = Vector3.ZERO
	clear_combat_transients()
	var ai := get_node_or_null("SquadMateAI") as SquadMateAI
	if ai != null: ai.release_carry_links()
	return true

func clear_raid_combat_state() -> void:
	clear_combat_transients()
	var ai := get_node_or_null("SquadMateAI") as SquadMateAI
	if ai != null: ai.release_carry_links()
	var restore_archive_light := has_meta("archive_lamp")
	for key: String in ["archive_unarmed","archive_lamp"]:
		if has_meta(key): remove_meta(key)
	if restore_archive_light: set_flashlight_enabled(true)
	_attack_cooldown = 0.0
	_attack_committing = false
	is_sprinting = false

func heal(amount: int) -> void:
	if amount <= 0 or not is_combat_available():
		return
	current_hp = mini(weapon_config.max_hp, current_hp + amount)
	hp_changed.emit(current_hp, weapon_config.max_hp)

func add_contamination(amount: int) -> void:
	if _is_dead or _raid_rescued or is_queued_for_deletion():
		return
	var resist: float = resident_data.raid_anomaly_resist if resident_data != null else 0.0
	var final_amount: int = maxi(0, roundi(float(amount) * (1.0 - resist)))
	contamination = clampi(contamination + final_amount, 0, 100)
	contamination_changed.emit(contamination)

func cleanse_contamination(amount: int) -> void:
	if amount <= 0 or _is_dead or is_queued_for_deletion(): return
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

# A single actor interval is ticked in _physics_process, irrespective of its current
# controller. A leader switch must never create a second independent attack clock.
func attack_block_reason(source: AttackSource) -> AttackResult:
	if not _can_act() or is_carrying_heavy or has_meta("weapon_pinned"):
		return AttackResult.BLOCKED
	var ai := get_node_or_null("SquadMateAI") as SquadMateAI
	if source == AttackSource.PLAYER:
		if not can_player_input():
			return AttackResult.NOT_OWNER
	elif ai == null or ai.is_leader or ai.is_downed:
		return AttackResult.NOT_OWNER
	if _attack_committing:
		return AttackResult.BUSY
	if _attack_cooldown > 0.0:
		return AttackResult.COOLDOWN
	return AttackResult.READY

func request_attack(source: AttackSource, aim: Vector3 = Vector3.ZERO, cursor := Vector2.INF) -> AttackResult:
	var reason := attack_block_reason(source)
	if reason != AttackResult.READY:
		if source == AttackSource.PLAYER and reason == AttackResult.BLOCKED:
			attack_feedback.emit(reason, -1, false)
		return reason
	var assisted := source == AttackSource.SQUAD_AI
	if assisted:
		if not aim.is_finite() or aim.distance_squared_to(visual_pivot.global_position)<0.001:
			return AttackResult.INVALID_AIM
		if absf(aim.y-visual_pivot.global_position.y)>2.0 or not preload("res://scripts/combat/combat_rules.gd").clear_path(self,aim):
			return AttackResult.OBSTRUCTED
	var manual_dir := _cursor_direction(cursor) if not assisted and cursor.is_finite() else Vector3.ZERO
	# Armory emits synchronous resource/status signals. Reserve the actor before
	# calling it, so a listener cannot re-enter and execute the same action twice.
	_attack_committing = true
	var result := AttackResult.UNAVAILABLE
	var contact := false
	last_armory_result = Armory.prepare_result(self, assisted)
	if last_armory_result == Armory.PrepareResult.ACCEPTED:
		if assisted:
			# Preserve the existing slower AI cadence and its no-recoil execution.
			_attack_cooldown = weapon_config.fire_cooldown * 1.45
			var rules := preload("res://scripts/combat/combat_rules.gd")
			contact = rules.contacted_target(rules.fire_outcome(self, aim, true))
		else:
			contact = _fire_shot(manual_dir, cursor)
		result = AttackResult.RANGED
	# Existing player fallback is retained pending owner decision in the plan.
	elif not assisted and (Armory.ready_rounds(self)<=0 or has_meta("archive_unarmed") or Armory.weapon(self).get("stats",{}).get("min_hp",100)<=0):
		contact = _melee_strike()
		result = AttackResult.MELEE
	if result in [AttackResult.RANGED, AttackResult.MELEE]:
		attack_action_id += 1
	last_attack_result = result
	if not assisted:
		attack_feedback.emit(result, last_armory_result, contact)
	_attack_committing = false
	return result

func _try_attack() -> AttackResult:
	return request_attack(AttackSource.PLAYER)

func _fire_shot(direction := Vector3.ZERO, cursor := Vector2.INF) -> bool:
	if not direction.is_zero_approx():
		visual_pivot.global_rotation.y = atan2(-direction.x, -direction.z)
	_attack_cooldown = weapon_config.fire_cooldown
	var forward: Vector3 = -visual_pivot.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	velocity -= forward * 0.65 * float(Armory.weapon(self).get("stats",{}).get("recoil",1.0))
	var rules := preload("res://scripts/combat/combat_rules.gd")
	var outcome := rules.fire_outcome(self, visual_pivot.global_position + forward * weapon_config.fire_range, false, cursor)
	last_shot_contact = outcome.get("contact", ShotContact.MISS)
	return rules.contacted_target(outcome)

func _melee_strike() -> bool:
	var skin := visual_pivot.get_node_or_null("ActorVisual")
	if skin != null:
		skin.perform_attack()
	_attack_cooldown = weapon_config.melee_cooldown
	AudioManager.play_at("melee",global_position,-5.0,18.0)
	return preload("res://scripts/combat/combat_rules.gd").resolve_melee(self) != null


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

func _cursor_direction(mouse_pos: Vector2) -> Vector3:
	var camera := camera_rig.get_active_camera() if camera_rig else null
	if camera == null:
		return Vector3.ZERO
	var origin := visual_pivot.global_position
	var point: Variant = Plane(Vector3.UP, origin.y).intersects_ray(
		camera.project_ray_origin(mouse_pos), camera.project_ray_normal(mouse_pos))
	if point == null:
		return Vector3.ZERO
	var direction: Vector3 = point - origin
	direction.y = 0.0
	return direction.normalized() if direction.length_squared() > 0.001 else Vector3.ZERO

func _handle_aim_rotation(delta: float) -> void:
	var direction := _cursor_direction(get_viewport().get_mouse_position())
	if not direction.is_zero_approx():
		var target := atan2(-direction.x, -direction.z)
		visual_pivot.global_rotation.y = lerp_angle(visual_pivot.global_rotation.y, target, minf(config.rotation_speed * delta, 1.0))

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
	# The hatch switch is embedded in the jamb. Aim at the reachable part
	# of the doorway instead, including when the door collider is disabled.
	var post := GameManager.service_post
	var hatch: Node3D
	var hatch_point := origin
	if GameManager.liquidator and is_instance_valid(post) and not ExpeditionManager.is_expedition_active:
		hatch = post.get_node_or_null("hatch")
		if hatch:
			var door: StaticBody3D = post.door
			var local := door.to_local(origin)
			var half_width := (door.get_child(0).shape as BoxShape3D).size.x * 0.5
			if absf(local.x) <= half_width and absf(local.z) <= 1.5 and absf(local.y) < 2.0:
				hatch_point = door.to_global(Vector3(local.x * 0.94, local.y, 0))
				if hatch not in candidates:
					candidates.append(hatch)
			else:
				hatch = null
	# The cabin is wider than the forward interaction box. Keep it usable from its sides.
	var site:=ExpeditionManager.active_sector
	if GameManager.liquidator and is_instance_valid(site) and is_instance_valid(site._entry_room):
		var lift:=site._entry_room.get_node_or_null("ElevatorExit") as Node3D
		if lift and global_position.distance_squared_to(lift.global_position)<=6.25 and lift not in candidates:
			candidates.append(lift)
		var assignment=GameManager.service_post.orders.field
		if assignment!=null:
			for panel in assignment.controls:
				if panel.visible and panel.code not in ["seal","cut","replace"] and global_position.distance_squared_to(panel.global_position)<2.25 and panel not in candidates:
					candidates.append(panel)
		if assignment!=null and is_instance_valid(assignment.escort):
			var person: ResidentController=assignment.escort
			if person.interactable.collision_layer!=0 and global_position.distance_squared_to(person.global_position)<2.56 and person.interactable not in candidates:
				candidates.append(person.interactable)
	for node: Node3D in candidates:
		if not node.has_method("interact") or not node.has_method("get_prompt_text") or node.is_queued_for_deletion():
			continue
		if node is HeavyCargo and (node.carrier_front or not node.visible):
			continue
		var offset := (hatch_point if node == hatch else node.global_position) - origin
		offset.y = 0
		var cost := offset.length() - forward.dot(offset.normalized()) * 1.4
		if node.is_in_group("raid_lamps"):
			# Only aim directly at a damaged fixture to repair it.
			var cam := get_viewport().get_camera_3d()
			var pointed := cam and cam.unproject_position(node.global_position).distance_to(get_viewport().get_mouse_position()) < 16.0
			if not pointed or node.collision_layer==0: continue
			cost-=3.0
		if node is LootContainer and node.is_looted:
			cost += 10.0
		if cost >= score:
			continue
		var end := origin + offset
		if node.is_in_group("field_supplies") or node.is_in_group("shift_logs"):
			end.y = node.global_position.y + 0.25
		var ray := PhysicsRayQueryParameters3D.create(origin,end,PhysicsManager.WORLD_LAYER,[get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and hit.collider != node and not (node == hatch and hit.collider == post.door):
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
		flashlight.shadow_bias = 0.025
		flashlight.shadow_normal_bias = 0.08
		flashlight.shadow_caster_mask = 0xffffffff ^ FLASHLIGHT_OWNER_LAYER
		for geometry: GeometryInstance3D in visual_pivot.find_children("*", "GeometryInstance3D", true, false):
			if geometry.layers != 0:
				geometry.layers = FLASHLIGHT_OWNER_LAYER
