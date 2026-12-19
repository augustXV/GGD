extends Node

signal dialogue_opened(card_data: Dictionary, resident: ResidentController)
signal dialogue_closed

const DIALOGUES_PATH := "res://data/dialogues.json"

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

func start_dialogue(dialogue_id: String, resident: ResidentController = null) -> void:
	if not _dialogues.has(dialogue_id):
		push_warning("Диалог не найден: " + dialogue_id)
		return
	_active_resident = resident
	is_dialogue_active = true
	dialogue_opened.emit(_dialogues[dialogue_id] as Dictionary, _active_resident)

func select_choice(choice: Dictionary) -> void:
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

	var msg: String = str(choice.get("result_message", ""))
	if not msg.is_empty():
		EconomyManager.status_message.emit(msg)

	var next_id: String = str(choice.get("next_dialogue", ""))
	if not next_id.is_empty() and _dialogues.has(next_id):
		if is_instance_valid(_active_resident):
			_active_resident.current_dialogue_id = next_id
		dialogue_opened.emit(_dialogues[next_id] as Dictionary, _active_resident)
	else:
		close_dialogue()

func close_dialogue() -> void:
	is_dialogue_active = false
	_active_resident = null
	dialogue_closed.emit()
