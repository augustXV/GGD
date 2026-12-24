class_name SquadManager
extends Node

## Координатор отряда вылазки (1–3 бойца, канон v19.0):
## Переключение Лидера (Tab / 1-3), единый отрядный приказ (Z / X / C / V) с сохранением при смене Лидера,
## пересчёт слотов формации и назначение профильного специалиста.

signal leader_changed(new_leader: PlayerController, index: int)
signal squad_updated(members: Array[PlayerController])

const MAX_SQUAD_SIZE: int = 3
const INTERACT_SEARCH_RADIUS: float = 12.0

var members: Array[PlayerController] = []
var leader_index: int = 0
var camera_rig: IsoCameraRig = null
var evac_point: Vector3 = Vector3.ZERO

var active_command: SquadMateAI.Command = SquadMateAI.Command.FOLLOW
var active_hold_pos: Vector3 = Vector3.ZERO
var active_interact_target: Node3D = null

func _ready() -> void:
	_ensure_squad_actions()

func _ensure_squad_actions() -> void:
	var bindings: Dictionary = {
		"squad_next": KEY_TAB,
		"squad_1": KEY_1,
		"squad_2": KEY_2,
		"squad_3": KEY_3,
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
	camera_rig = rig
	evac_point = entry_evac_pos
	active_command = SquadMateAI.Command.FOLLOW
	active_hold_pos = Vector3.ZERO
	active_interact_target = null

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
		members.append(m)

	if not members.is_empty():
		select_leader(0)
	squad_updated.emit(members)

func select_leader(index: int) -> void:
	if index < 0 or index >= members.size():
		return
	var target: PlayerController = members[index]
	var ai: SquadMateAI = target.get_node_or_null("SquadMateAI") as SquadMateAI
	if ai != null and ai.is_downed:
		EconomyManager.status_message.emit("Боец без сознания — нельзя передать управление!")
		return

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
				_apply_shared_command_to(m_ai)

	if camera_rig != null:
		camera_rig.target = target
	leader_changed.emit(target, leader_index)

func get_active_leader() -> PlayerController:
	if leader_index >= 0 and leader_index < members.size():
		return members[leader_index]
	return null

func _apply_shared_command_to(ai: SquadMateAI) -> void:
	if ai == null or ai.is_downed:
		return
	match active_command:
		SquadMateAI.Command.RETREAT:
			ai.set_command(SquadMateAI.Command.RETREAT, evac_point)
		SquadMateAI.Command.HOLD:
			ai.set_command(SquadMateAI.Command.HOLD, active_hold_pos)
		SquadMateAI.Command.INTERACT:
			if is_instance_valid(active_interact_target):
				ai.set_command(SquadMateAI.Command.INTERACT, active_interact_target.global_position, active_interact_target)
			else:
				active_command = SquadMateAI.Command.FOLLOW
				ai.set_command(SquadMateAI.Command.FOLLOW)
		_:
			ai.set_command(SquadMateAI.Command.FOLLOW)
func issue_command(cmd: SquadMateAI.Command) -> void:
	var leader: PlayerController = get_active_leader()
	if leader == null:
		return

	active_command = cmd
	if cmd == SquadMateAI.Command.HOLD:
		active_hold_pos = leader.global_position
		active_interact_target = null
	elif cmd == SquadMateAI.Command.INTERACT:
		_dispatch_specialist_interact(leader)
		return
	else:
		active_interact_target = null

	for i: int in range(members.size()):
		if i == leader_index:
			continue
		var m_ai: SquadMateAI = members[i].get_node_or_null("SquadMateAI") as SquadMateAI
		_apply_shared_command_to(m_ai)

func _dispatch_specialist_interact(leader: PlayerController) -> void:
	if leader.is_carrying_heavy:
		for node: Node in get_tree().get_nodes_in_group("heavy_cargo"):
			var cargo: HeavyCargo = node as HeavyCargo
			if cargo != null and cargo.carrier_front == leader:
				cargo.throw_solo(-leader.visual_pivot.global_transform.basis.z)
				active_command = SquadMateAI.Command.FOLLOW
				EconomyManager.status_message.emit("Груз брошен.")
				return
	# 1. Приоритет: если рядом лежит раненый DOWNED, отправляем свободного напарника стабилизировать/поднять
	for m: PlayerController in members:
		var m_ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai != null and m_ai.is_downed:
			var rescuer: PlayerController = _pick_best_follower_for("carry", m.global_position)
			if rescuer != null:
				active_interact_target = m
				for i: int in range(members.size()):
					if i == leader_index:
						continue
					var r_ai: SquadMateAI = members[i].get_node_or_null("SquadMateAI") as SquadMateAI
					if r_ai != null and not r_ai.is_downed:
						r_ai.set_command(SquadMateAI.Command.INTERACT, m.global_position, m)
				EconomyManager.status_message.emit("Приказ отряду: спасти раненого (%s)!" % _get_member_name(m))
				return

	# 2. Иначе ищем ближайший интерактивный объект (тайник, щиток, лут, груз HeavyCargo)
	var target_obj: Node3D = _find_nearest_interactable(leader.global_position)
	if target_obj == null:
		active_command = SquadMateAI.Command.FOLLOW
		active_interact_target = null
		EconomyManager.status_message.emit("Рядом нет целей для приказа отряду.")
		return

	var heavy: HeavyCargo = target_obj as HeavyCargo
	if heavy != null and heavy.carry_type == HeavyCargo.CarryType.SOLO:
		heavy.pickup_solo(leader)
		return
	if heavy != null and heavy.carry_type == HeavyCargo.CarryType.DUO:
		if members.size() < 2:
			active_command = SquadMateAI.Command.FOLLOW
			EconomyManager.status_message.emit("Нужен напарник, чтобы поднять")
			return
		var rear: PlayerController = null
		var rear_ai: SquadMateAI = null
		for i: int in range(members.size()):
			if i == leader_index:
				continue
			var candidate: PlayerController = members[i]
			var candidate_ai: SquadMateAI = candidate.get_node_or_null("SquadMateAI") as SquadMateAI
			if candidate_ai != null and not candidate_ai.is_downed and not candidate.is_carrying_heavy:
				if rear == null or candidate.global_position.distance_to(heavy.global_position) < rear.global_position.distance_to(heavy.global_position):
					rear = candidate
					rear_ai = candidate_ai
		if rear == null or rear_ai == null:
			active_command = SquadMateAI.Command.FOLLOW
			EconomyManager.status_message.emit("Нужен свободный напарник, чтобы поднять")
			return
		if heavy.pickup_duo(leader, rear):
			rear_ai.set_command(SquadMateAI.Command.CARRY_DUO, heavy.global_position)
			active_command = SquadMateAI.Command.CARRY_DUO
			active_interact_target = heavy
		return

	var task_type: String = "carry" if target_obj.is_in_group("heavy_cargo") else "hack"
	var specialist: PlayerController = _pick_best_follower_for(task_type, target_obj.global_position)
	if specialist == null:
		active_command = SquadMateAI.Command.FOLLOW
		active_interact_target = null
		return

	active_interact_target = target_obj
	for i: int in range(members.size()):
		if i == leader_index:
			continue
		var m_ai: SquadMateAI = members[i].get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai != null and not m_ai.is_downed:
			m_ai.set_command(SquadMateAI.Command.INTERACT, target_obj.global_position, target_obj)
	EconomyManager.status_message.emit("Приказ отряду: к объекту!")

func _pick_best_follower_for(task_type: String, target_pos: Vector3) -> PlayerController:
	var best: PlayerController = null
	var best_score: float = -INF

	for i: int in range(members.size()):
		if i == leader_index:
			continue
		var m: PlayerController = members[i]
		var ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai == null or ai.is_downed or m.is_carrying_heavy:
			continue
		if task_type == "carry" and m.resident_data != null and not m.resident_data.can_carry_heavy:
			continue

		var score: float = -m.global_position.distance_to(target_pos) * 0.5
		if m.resident_data != null:
			if task_type == "hack":
				score += m.resident_data.raid_hack_speed_mult * 15.0
			elif task_type == "carry":
				score += m.resident_data.raid_speed_mult * 10.0
		if score > best_score:
			best_score = score
			best = m

	return best

func _find_nearest_interactable(origin: Vector3) -> Node3D:
	var best: Node3D = null
	var best_dist: float = INTERACT_SEARCH_RADIUS
	for node: Node in get_tree().get_nodes_in_group("interactables"):
		var obj: Node3D = node as Node3D
		if obj == null or absf(obj.global_position.y - origin.y) > 2.2:
			continue
		if not obj.has_method("interact"):
			continue
		var d: float = origin.distance_to(obj.global_position)
		if d < best_dist:
			best_dist = d
			best = obj
	return best

func _unhandled_input(event: InputEvent) -> void:
	if members.is_empty() or DialogueManager.is_dialogue_active or GameManager.is_game_over:
		return
	if event.is_action_pressed("squad_next"):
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

func _cycle_next_alive_leader() -> void:
	if members.size() <= 1:
		return
	for step: int in range(1, members.size() + 1):
		var next_idx: int = (leader_index + step) % members.size()
		var ai: SquadMateAI = members[next_idx].get_node_or_null("SquadMateAI") as SquadMateAI
		if ai == null or not ai.is_downed:
			select_leader(next_idx)
			return

func _on_member_died(member: PlayerController) -> void:
	if member.resident_data != null and member.resident_data.is_warden:
		GameManager.trigger_game_over("Управдом погиб в вылазке. Блок остался без хозяина.")
		return
	EconomyManager.status_message.emit("%s погиб в секторе..." % _get_member_name(member))
	members.erase(member)
	member.queue_free()
	squad_updated.emit(members)
	if members.is_empty():
		ExpeditionManager.evacuate()
	else:
		select_leader(0)

func _get_member_name(member: PlayerController) -> String:
	if member != null and member.resident_data != null:
		return member.resident_data.resident_name
	return "Боец"
