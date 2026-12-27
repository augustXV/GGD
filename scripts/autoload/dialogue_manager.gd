extends Node

signal dialogue_opened(card_data: Dictionary, resident: ResidentController)
signal dialogue_closed

const DIALOGUES_PATH := "res://data/dialogues.json"


# These cards contain concrete requests or leads, unlike routine trade and greetings.
const QUEST_TOPICS := {
	"semyonich_intro": "Авария в стояке",
	"semyonich_thanks": "Забрать клапаны",
	"valya_intro": "Помощь травнице",
	"valya_hint": "Тайник в вентиляции",
	"anya_intro": "Питание рации",
	"anya_forecast": "Предупреждение о Самосборе",
	"borya_intro": "Секретный лаз",
	"kovalev_intro": "Помощь хирургу",
	"nyura_intro": "Недостача пайков",
	"nyura_rat": "Расследование недостачи",
	"payalnik_intro": "Ремонт систем",
	"lyokha_intro": "Судьба Лёхи",
	"marina_intro": "Просьба Марины",
}
const QUEST_DONE_FLAGS := {
	"valya_hint": ["valya_hint"],
	"anya_forecast": ["anya_forewarned"],
	"borya_intro": ["secret_vent_unlocked"],
	"lyokha_intro": ["lyokha_equipped", "lyokha_held"],
	"marina_intro": ["marina_asked_hold", "lyokha_equipped", "lyokha_held"],
}

func quest_topics(resident: ResidentController) -> Array[String]:
	var topics: Array[String] = []
	if not is_instance_valid(resident) or resident.data == null or resident.on_expedition or resident.is_queued_for_deletion():
		return topics
	if bool(resident.get_meta("recruitable", false)):
		topics.append("Сопроводить выжившего к лифту" if bool(resident.get_meta("recruit_accepted", false)) else "Вывести выжившего к лифту")
		return topics
	var id := resident.current_dialogue_id
	if QUEST_TOPICS.has(id) and not bool(resident.get_meta("quest_done_" + id, false)):
		var resolved := false
		for flag: String in QUEST_DONE_FLAGS.get(id, []):
			resolved = resolved or GameManager.has_flag(flag)
		if not resolved:
			topics.append(str(QUEST_TOPICS[id]))
	var resident_id := resident.get_instance_id()
	for event: Dictionary in BaseEventManager.active_events:
		var spec: Dictionary = BaseEventManager.CATALOG.EVENTS[event.kind]
		var participant := int(event.get("actor", 0)) == resident_id
		if int(event.get("peer", 0)) == resident_id:
			# The director stores a spare peer even for single-person cases.
			participant = participant or resident.data.default_dialogue_id in spec.get("requires", [])
			for choice: Dictionary in spec.get("choices", []):
				participant = participant or int(choice.get("bond", 0)) > 0
		if participant:
			topics.append(str(spec.title))
	return topics

var _dialogues: Dictionary = {}
var _active_resident: ResidentController = null
var is_dialogue_active: bool = false

func _ready() -> void:
	_load_dialogues()

func _load_dialogues() -> void:
	if not FileAccess.file_exists(DIALOGUES_PATH):
		push_warning("Файл диалогов не найден: " + DIALOGUES_PATH)
		return
	var file := FileAccess.open(DIALOGUES_PATH, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed is Dictionary:
		_dialogues = parsed as Dictionary

func has_dialogue(dialogue_id: String) -> bool:
	return not dialogue_id.is_empty() and _dialogues.has(dialogue_id)

func start_dialogue(dialogue_id: String, resident: ResidentController = null) -> void:
	if not _dialogues.has(dialogue_id):
		push_warning("Диалог не найден: " + dialogue_id)
		return
	_active_resident = resident
	is_dialogue_active = true
	dialogue_opened.emit(_dialogues[dialogue_id] as Dictionary, _active_resident)

func select_choice(choice: Dictionary) -> void:
	if not is_dialogue_active:
		return
	if not is_choice_available(choice):
		EconomyManager.status_message.emit("Условия этого решения пока не выполнены.")
		return
	var cost: Dictionary = choice.get("cost", {})
	if not cost.is_empty() and not EconomyManager.try_spend(cost):
		EconomyManager.status_message.emit("Не хватает ресурсов: %s" % EconomyManager.format_bundle(cost))
		return

	var reward: Dictionary = choice.get("reward", {})
	if not reward.is_empty():
		EconomyManager.add_bundle(reward)

	if is_instance_valid(_active_resident):
		_active_resident.apply_social_deltas(
			int(choice.get("hunger_delta", 0)),
			int(choice.get("sanity_delta", 0)),
			int(choice.get("contamination_delta", 0))
		)

	var flags_to_set: Array = choice.get("set_flags", [])
	for flag: Variant in flags_to_set:
		GameManager.set_flag(str(flag))

	var heal_amount: int = int(choice.get("heal_player", 0))
	if heal_amount > 0:
		var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
		if player != null:
			player.heal(heal_amount)

	var repair_amount: int = int(choice.get("repair_floor_systems", 0))
	if repair_amount > 0 and is_instance_valid(_active_resident):
		var floor_node: BuildingFloor = _get_resident_floor(_active_resident)
		if floor_node != null:
			for system_id: String in ["power", "ventilation", "pipes"]:
				floor_node.repair_system(system_id, float(repair_amount))

	var msg: String = str(choice.get("result_message", ""))
	if not msg.is_empty():
		EconomyManager.status_message.emit(msg)

	var next_id: String = str(choice.get("next_dialogue", ""))
	if not next_id.is_empty() and _dialogues.has(next_id):
		if is_instance_valid(_active_resident):
			_active_resident.current_dialogue_id = next_id
		dialogue_opened.emit(_dialogues[next_id] as Dictionary, _active_resident)
	else:
		if is_instance_valid(_active_resident) and not msg.is_empty() and _active_resident.current_dialogue_id in ["nyura_rat", "kovalev_intro", "semyonich_thanks"]:
			_active_resident.set_meta("quest_done_" + _active_resident.current_dialogue_id, true)
		close_dialogue()

func is_choice_available(choice: Dictionary) -> bool:
	var req_flag: String = str(choice.get("require_flag", ""))
	if not req_flag.is_empty() and not GameManager.has_flag(req_flag):
		return false
	var req_sanity: int = int(choice.get("require_sanity_min", -1))
	if req_sanity >= 0:
		if not is_instance_valid(_active_resident) or _active_resident.sanity < req_sanity:
			return false
	return true

func _get_resident_floor(resident: ResidentController) -> BuildingFloor:
	var p: Node = resident.get_parent()
	while p != null:
		if p is BuildingFloor:
			return p as BuildingFloor
		p = p.get_parent()
	return null

func close_dialogue() -> void:
	is_dialogue_active = false
	_active_resident = null
	dialogue_closed.emit()
