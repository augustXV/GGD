class_name SquadManager
extends Node

## Координатор отряда вылазки (1–3 бойца): переключение Лидера (Tab / 1-3) и приказы (Z / X / C / V).

signal leader_changed(new_leader: PlayerController, index: int)
signal squad_updated(members: Array[PlayerController])

const MAX_SQUAD_SIZE: int = 3

var members: Array[PlayerController] = []
var leader_index: int = 0
var camera_rig: IsoCameraRig = null
var evac_point: Vector3 = Vector3.ZERO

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

	for i: int in range(mini(MAX_SQUAD_SIZE, squad_bodies.size())):
		var m: PlayerController = squad_bodies[i]
		if m == null:
			continue
		var ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		if ai == null:
			ai = SquadMateAI.new()
			ai.name = "SquadMateAI"
			m.add_child(ai)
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
	for i: int in range(members.size()):
		var m: PlayerController = members[i]
		var m_ai: SquadMateAI = m.get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai != null:
			m_ai.set_leader_mode(i == leader_index)

	if camera_rig != null:
		camera_rig.target = target
	leader_changed.emit(target, leader_index)

func get_active_leader() -> PlayerController:
	if leader_index >= 0 and leader_index < members.size():
		return members[leader_index]
	return null

func issue_command(cmd: SquadMateAI.Command) -> void:
	var leader: PlayerController = get_active_leader()
	for i: int in range(members.size()):
		if i == leader_index:
			continue
		var m_ai: SquadMateAI = members[i].get_node_or_null("SquadMateAI") as SquadMateAI
		if m_ai == null or m_ai.is_downed:
			continue
		if cmd == SquadMateAI.Command.RETREAT:
			m_ai.set_command(cmd, evac_point)
		elif cmd == SquadMateAI.Command.HOLD and leader != null:
			m_ai.set_command(cmd, leader.global_position)
		else:
			m_ai.set_command(cmd)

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
		EconomyManager.status_message.emit("Приказ отряду: «Взаимодействовать / Тащить!»")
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
	var name_str: String = member.resident_data.resident_name if member.resident_data != null else "Боец"
	EconomyManager.status_message.emit("%s погиб в секторе..." % name_str)
	members.erase(member)
	member.queue_free()
	squad_updated.emit(members)
	if members.is_empty():
		ExpeditionManager.evacuate()
	else:
		select_leader(0)
