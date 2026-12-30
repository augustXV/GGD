class_name SquadManager
extends Node

signal leader_changed(new_leader: PlayerController, index: int)
signal squad_updated(members: Array[PlayerController])

const MAX_SQUAD_SIZE: int = 3
const INTERACT_SEARCH_RADIUS: float = 12.0

var members: Array[PlayerController] = []
var leader_index: int = 0
var camera_rig: IsoCameraRig = null
var evac_point: Vector3 = Vector3.ZERO

var selected_mate: PlayerController
var _reported_deaths: Dictionary = {}

func _ready() -> void:
	_ensure_squad_actions()

func _ensure_squad_actions() -> void:
	var bindings: Dictionary = {
		"squad_next": KEY_TAB,
		"squad_1": KEY_1,
		"squad_2": KEY_2,
		"squad_3": KEY_3,
		"cmd_search": KEY_G,
		"cmd_guard": KEY_H,
		"cmd_return_home": KEY_B,
		"cmd_follow": KEY_Z,
		"cmd_hold": KEY_X,
		"cmd_interact": KEY_C,
		"cmd_retreat": KEY_V,
	}
	for action_name: String in bindings.keys():
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name)
			var ev := InputEventKey.new()
			ev.physical_keycode = int(bindings[action_name])
			InputMap.action_add_event(action_name, ev)

func setup_squad(squad_bodies: Array[PlayerController], rig: IsoCameraRig, entry_evac_pos: Vector3) -> void:
	members.clear()
	_reported_deaths.clear()
	camera_rig = rig
	evac_point = entry_evac_pos

	for i: int in range(mini(MAX_SQUAD_SIZE, squad_bodies.size())):
		var m: PlayerController = squad_bodies[i]
		if m == null:
			continue
		m.add_to_group("squad_members")
		var ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai == null:
			ai = SquadMateAI.new()
			ai.name = "SquadMateAI"
			m.add_child(ai)
		if not ai.member_died.is_connected(_on_member_died):
			ai.member_died.connect(_on_member_died)
		if not ai.downed_state_changed.is_connected(_on_downed):
			ai.downed_state_changed.connect(_on_downed)
		members.append(m)

	if not members.is_empty():
		select_leader(0)
	squad_updated.emit(members)

func select_leader(index: int) -> void:
	if index < 0 or index >= members.size():
		return
	var target: PlayerController = members[index]
	if not is_instance_valid(target) or not target.is_combat_available():
		EconomyManager.status_message.emit("Боец без сознания — нельзя передать управление!")
		return

	if index != leader_index:
		for cargo: HeavyCargo in get_tree().get_nodes_in_group("heavy_cargo"):
			if is_instance_valid(cargo.carrier_rear) and members.has(cargo.carrier_front):
				cargo.transfer_control(target, get_active_leader())
	selected_mate = null
	leader_index = index
	var wing_slot: int = 1
	for i: int in range(members.size()):
		var m: PlayerController = members[i]
		var m_ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai != null:
			var is_new_leader: bool = (i == leader_index)
			m_ai.set_leader_mode(is_new_leader)
			if not is_new_leader:
				m_ai.formation_slot = wing_slot
				wing_slot += 1
			elif m_ai.current_command in [SquadMateAI.Command.INTERACT, SquadMateAI.Command.DRIVE]:
				m_ai.set_command(SquadMateAI.Command.FOLLOW)

	if camera_rig != null:
		camera_rig.target = target
	leader_changed.emit(target, leader_index)
	AudioManager.play_sfx("ui_select",-6.0)

func get_active_leader() -> PlayerController:
	if leader_index >= 0 and leader_index < members.size():
		return members[leader_index]
	return null

func _on_downed(member: PlayerController, down: bool) -> void:
	if down and member == get_active_leader():
		_cycle_next_alive_leader()

func _available(m: PlayerController) -> bool:
	if m == get_active_leader() or (selected_mate != null and selected_mate != m):
		return false
	var ai := m.get_node("SquadMateAI") as SquadMateAI
	return m.is_combat_available() and not m.is_carrying_heavy and (selected_mate == m or ai.current_command == SquadMateAI.Command.FOLLOW)

func issue_command(cmd: SquadMateAI.Command) -> void:
	var leader := get_active_leader()
	if leader == null:
		return
	if cmd == SquadMateAI.Command.INTERACT:
		_dispatch_specialist_interact(leader)
		return
	for m in members:
		if m == leader or (selected_mate != null and m != selected_mate):
			continue
		var ai := m.get_node("SquadMateAI") as SquadMateAI
		if m.is_combat_available():
			if ai.current_command == SquadMateAI.Command.CARRY_DUO and m.is_carrying_heavy and cmd != SquadMateAI.Command.FOLLOW:
				continue
			if cmd == SquadMateAI.Command.FOLLOW:
				if ai.carrying_target != null:
					ai.drop_carried_mate()
				for cargo in get_tree().get_nodes_in_group("heavy_cargo"):
					cargo.drop_if_carrier(m)
			ai.set_command(cmd, evac_point if cmd == SquadMateAI.Command.RETREAT else m.global_position)

func _dispatch_specialist_interact(leader: PlayerController) -> void:
	if leader.is_carrying_heavy:
		var carrier := leader.get_node("SquadMateAI") as SquadMateAI
		if carrier.carrying_target != null:
			carrier.drop_carried_mate()
			return
		for node: Node in get_tree().get_nodes_in_group("heavy_cargo"):
			var cargo: HeavyCargo = node as HeavyCargo
			if cargo != null and (cargo.carrier_front == leader or cargo.carrier_rear == leader):
				if cargo.carry_type == HeavyCargo.CarryType.DUO:
					cargo.drop_cargo()
				else:
					cargo.throw_solo(-leader.visual_pivot.global_transform.basis.z)
				EconomyManager.status_message.emit("Груз оставлен.")
				return
	# 1. Приоритет: если рядом лежит раненый DOWNED, отправляем свободного напарника стабилизировать/поднять
	for m: PlayerController in members:
		var m_ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai != null and m_ai.is_downed and m_ai.being_carried_by == null:
			if members.any(func(person: PlayerController): return person.get_node("SquadMateAI").interact_target == m):
				EconomyManager.status_message.emit("К раненому уже идут.")
				return
			var rescuer := _pick_best_follower_for("carry", m.global_position)
			if rescuer != null:
				rescuer.get_node("SquadMateAI").set_command(SquadMateAI.Command.INTERACT, m.global_position, m)
			elif leader.global_position.distance_to(m.global_position) <= 2.2:
				m_ai.try_stabilize(leader)
				leader.get_node("SquadMateAI").pickup_downed_mate(m)
			else:
				EconomyManager.status_message.emit("Подойдите к раненому или освободите напарника.")
			return

	# 2. Иначе ищем ближайший интерактивный объект (тайник, щиток, лут, груз HeavyCargo)
	var target_obj: Node3D = _find_nearest_interactable(leader.global_position)
	if is_instance_valid(leader._current_target) and leader._current_target.is_in_group("interactables") and leader._current_target is HeavyCargo:
		target_obj = leader._current_target
	if target_obj == null:
		EconomyManager.status_message.emit("Рядом нет целей для приказа отряду.")
		return

	var heavy: HeavyCargo = target_obj as HeavyCargo
	if heavy != null and heavy.carry_type == HeavyCargo.CarryType.SOLO and selected_mate != null:
		if not _available(selected_mate) or (selected_mate.resident_data != null and not selected_mate.resident_data.can_carry_heavy):
			EconomyManager.status_message.emit("Этот боец не может взять груз.")
			return
		selected_mate.get_node("SquadMateAI").set_command(SquadMateAI.Command.INTERACT, heavy.global_position, heavy)
		return
	if heavy != null and leader.global_position.distance_to(heavy.global_position) > 2.5:
		EconomyManager.status_message.emit("Подойдите ближе к грузу.")
		return
	if heavy != null and heavy.carry_type == HeavyCargo.CarryType.SOLO:
		heavy.pickup_solo(leader)
		return
	if heavy != null and heavy.carry_type == HeavyCargo.CarryType.DUO:
		if members.size() < 2:
			EconomyManager.status_message.emit("Нужен напарник, чтобы поднять")
			return
		var rear: PlayerController = null
		var rear_ai: SquadMateAI = null
		for i: int in range(members.size()):
			if i == leader_index:
				continue
			var candidate: PlayerController = members[i]
			var candidate_ai: SquadMateAI = candidate.get_node_or_null("SquadMateAI") as SquadMateAI
			if candidate.resident_data != null and not candidate.resident_data.can_carry_heavy:
				continue
			if _available(candidate) and candidate.global_position.distance_to(heavy.global_position) <= 3.0:
				if rear == null or candidate.global_position.distance_to(heavy.global_position) < rear.global_position.distance_to(heavy.global_position):
					rear = candidate
					rear_ai = candidate_ai
		if rear == null or rear_ai == null:
			EconomyManager.status_message.emit("Нужен свободный напарник, чтобы поднять")
			return
		heavy.pickup_duo(leader, rear)
		return

	var task := "electric" if target_obj is TechPanel else "loot"
	var specialist := _pick_best_follower_for(task, target_obj.global_position)
	if specialist == null:
		EconomyManager.status_message.emit("Нет свободного напарника. Z — отозвать.")
		return
	specialist.get_node("SquadMateAI").set_command(SquadMateAI.Command.INTERACT, target_obj.global_position, target_obj)
	EconomyManager.status_message.emit("%s — %s" % [_get_member_name(specialist), target_obj.display_name])

func _pick_best_follower_for(task_type: String, target_pos: Vector3) -> PlayerController:
	var best: PlayerController = null
	var best_score: float = -INF

	for i: int in range(members.size()):
		if i == leader_index:
			continue
		var m: PlayerController = members[i]
		var ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai == null or not _available(m):
			continue
		if task_type == "carry" and m.resident_data != null and not m.resident_data.can_carry_heavy:
			continue

		var score: float = -m.global_position.distance_to(target_pos) * 0.5
		if m.resident_data != null:
			if task_type == "electric":
				if m.resident_data.field_skill == "electric":
					score += 30
				elif m.resident_data.field_skill == "mechanic":
					score += 15
			elif task_type == "carry":
				score += m.resident_data.raid_speed_mult * 10.0
		if score > best_score:
			best_score = score
			best = m

	return best

func search_area() -> void:
	var origin := get_active_leader().global_position
	var mate := _pick_best_follower_for("loot", origin)
	if mate == null:
		EconomyManager.status_message.emit("Нет свободного бойца для обыска.")
		return
	var ai := mate.get_node("SquadMateAI") as SquadMateAI
	ai.set_command(SquadMateAI.Command.FOLLOW)
	next_container(ai, origin)

func next_container(ai: SquadMateAI, origin: Vector3) -> void:
	var target := _find_nearest_interactable(origin, true)
	if target == null:
		ai.set_command(SquadMateAI.Command.FOLLOW)
		EconomyManager.status_message.emit("Обыск завершён. Свободных контейнеров рядом нет.")
		return
	ai.set_command(SquadMateAI.Command.INTERACT, origin, target)
	ai.search_origin = origin

func _find_nearest_interactable(origin: Vector3, containers_only := false) -> Node3D:
	var best: Node3D = null
	var best_dist: float = INTERACT_SEARCH_RADIUS
	for node: Node in get_tree().get_nodes_in_group("interactables"):
		var obj: Node3D = node as Node3D
		if obj == null or absf(obj.global_position.y - origin.y) > 2.2:
			continue
		if obj.is_queued_for_deletion():
			continue
		if containers_only and not obj is LootContainer and not obj.is_in_group("field_supplies"):
			continue
		if obj is LootContainer and obj.is_looted or obj is TechPanel and (obj.is_activated or obj.service != null) or obj is HeavyCargo and obj.carrier_front != null:
			continue
		if members.any(func(m: PlayerController): return m.get_node("SquadMateAI").interact_target == obj):
			continue
		if not obj.has_method("interact"):
			continue
		var d: float = origin.distance_to(obj.global_position)
		if d < best_dist:
			best_dist = d
			best = obj
	return best

func _unhandled_input(event: InputEvent) -> void:
	if is_queued_for_deletion() or members.is_empty() or get_tree().paused or DialogueManager.is_dialogue_active or GameManager.is_game_over:
		return
	if not is_instance_valid(get_active_leader()) or not get_active_leader().is_combat_available():
		return
	if event is InputEventKey and event.echo:
		return
	if event is InputEventKey and event.pressed and event.shift_pressed and event.physical_keycode in [KEY_1, KEY_2, KEY_3]:
		var idx: int = event.physical_keycode - KEY_1
		selected_mate = members[idx] if idx < members.size() and idx != leader_index and members[idx] != selected_mate else null
		EconomyManager.status_message.emit("Приказы: " + (_get_member_name(selected_mate) if selected_mate else "всем"))
	elif event.is_action_pressed("cmd_return_home") and ExpeditionManager.current_profile == "patrol":
		if get_active_leader().global_position.distance_to(evac_point) <= 4.0:
			ExpeditionManager.evacuate()
		else:
			EconomyManager.status_message.emit("Вернитесь к месту сбора у стола Управдома.")
	elif event.is_action_pressed("cmd_search"):
		# One context-sensitive intent. A reachable slime takes precedence even
		# when chemistry is unavailable; otherwise preserve the search binding.
		var leader := get_active_leader()
		if not ExpeditionManager.is_expedition_active or not leader._use_chemical_on_slime(false):
			search_area()
	elif event.is_action_pressed("cmd_guard"):
		issue_command(SquadMateAI.Command.GUARD)
	elif event.is_action_pressed("squad_next"):
		_cycle_next_alive_leader()
	elif event.is_action_pressed("squad_1"):
		select_leader(0)
	elif event.is_action_pressed("squad_2"):
		select_leader(1)
	elif event.is_action_pressed("squad_3"):
		select_leader(2)
	elif event.is_action_pressed("cmd_follow"):
		issue_command(SquadMateAI.Command.FOLLOW)
		EconomyManager.status_message.emit("Приказ отряду: «За мной!»")
	elif event.is_action_pressed("cmd_hold"):
		issue_command(SquadMateAI.Command.HOLD)
		EconomyManager.status_message.emit("Приказ отряду: «Держать позицию!»")
	elif event.is_action_pressed("cmd_interact"):
		issue_command(SquadMateAI.Command.INTERACT)
	elif event.is_action_pressed("cmd_retreat"):
		issue_command(SquadMateAI.Command.RETREAT)
		EconomyManager.status_message.emit("Приказ отряду: «Отход к лифту!»")
	else:
		return
	get_viewport().set_input_as_handled()

func _cycle_next_alive_leader() -> void:
	if members.size() <= 1:
		return
	for step: int in range(1, members.size() + 1):
		var next_idx: int = (leader_index + step) % members.size()
		if is_instance_valid(members[next_idx]) and members[next_idx].is_combat_available():
			select_leader(next_idx)
			return

func _on_member_died(member: PlayerController) -> void:
	if not is_instance_valid(member) or not members.has(member) or _reported_deaths.has(member.get_instance_id()): return
	# Reserve the transition before mark_dead emits a synchronous HP notification.
	var member_id := member.get_instance_id()
	_reported_deaths[member_id] = true
	# Existing Samosbor path calls this explicitly for a forced death.
	if member.get_life_state()!=PlayerController.LifeState.DEAD and not member.mark_dead():
		_reported_deaths.erase(member_id)
		return
	Armory.lose(member)
	if member.resident_data != null and member.resident_data.is_warden:
		GameManager.trigger_game_over("Командир погиб. Служба окончена." if GameManager.liquidator else "Управдом погиб в вылазке. Блок остался без хозяина.")
		return
	EconomyManager.status_message.emit("%s погиб в секторе..." % _get_member_name(member))
	var previous := get_active_leader()
	if selected_mate == member:
		selected_mate = null
	for cargo in get_tree().get_nodes_in_group("heavy_cargo"):
		cargo.drop_if_carrier(member)
	members.erase(member)
	member.remove_from_group("player")
	member.remove_from_group("squad_members")
	member.queue_free()
	squad_updated.emit(members)
	if members.is_empty():
		ExpeditionManager.abort_expedition()
	else:
		leader_index = maxi(0, members.find(previous))
		for i in range(members.size()):
			var index := (leader_index + i) % members.size()
			if is_instance_valid(members[index]) and members[index].is_combat_available():
				select_leader(index)
				break

func _get_member_name(member: PlayerController) -> String:
	if member != null and member.resident_data != null:
		return member.resident_data.resident_name
	return "Боец"
