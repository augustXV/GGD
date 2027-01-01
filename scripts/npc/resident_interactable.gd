class_name ResidentInteractable
extends Area3D

signal prompt_changed(new_prompt: String)

@export var display_name: String = "Жилец"
@export var resident: ResidentController


var _quest_marker: Label3D
var _quest_refresh_left: float = 0.0

func _ready() -> void:
	_quest_marker = Label3D.new()
	_quest_marker.name = "QuestMarker"
	_quest_marker.text = "!"
	_quest_marker.font_size = 64
	_quest_marker.outline_size = 12
	_quest_marker.pixel_size = 0.006
	_quest_marker.modulate = Color("#e7c37e")
	_quest_marker.outline_modulate = Color("#171715")
	_quest_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_quest_marker.position.y = 2.10
	_quest_marker.visibility_range_end = 40.0
	_quest_marker.hide()
	add_child(_quest_marker)

func _process(delta: float) -> void:
	_quest_refresh_left -= delta
	if _quest_refresh_left <= 0.0:
		refresh_quest_marker()
		_quest_refresh_left = 0.25

func refresh_quest_marker() -> void:
	if not is_instance_valid(_quest_marker):
		return
	_quest_marker.visible = is_instance_valid(resident) and is_instance_valid(resident.visual_mesh) and resident.visual_mesh.is_visible_in_tree() and not DialogueManager.quest_topics(resident).is_empty()

func get_prompt_text() -> String:
	if resident and resident.has_meta("service_follower"):
		return "[Space] "+resident.data.resident_name+(" · ждать" if resident.get_meta("recruit_accepted",false) else " · за мной")
	if resident and resident.has_meta("conscript"): return "[SPACE] Карточка · "+resident.data.resident_name
	if resident != null and resident.data != null:
		if bool(resident.get_meta("recruitable", false)):
			if resident.data.default_dialogue_id=="demid_intro":
				return "Демид идёт с отрядом" if resident.get_meta("recruit_accepted",false) else "[Space] Нанять Монолит-Демида · сопровождение 5"
			return "Следует к лифту: " + resident.data.resident_name if bool(resident.get_meta("recruit_accepted", false)) else "[SPACE] Спасти: " + resident.data.resident_name
		if not resident.current_dialogue_id.is_empty() and DialogueManager.has_dialogue(resident.current_dialogue_id):
			return "[SPACE] Поговорить: %s (Рассудок: %d%% | Фон: %d%%)" % [
				resident.data.resident_name,
				resident.sanity,
				resident.contamination
			]
		return ""
	return "[SPACE] Поговорить с жильцом"

func interact(_actor: Node3D) -> void:
	if resident and resident.has_meta("service_follower"):
		resident.set_meta("recruit_accepted",not resident.get_meta("recruit_accepted",false))
		_notify_prompt_updated()
		return
	if resident and resident.has_meta("conscript"):
		if is_instance_valid(GameManager.service_post):
			GameManager.service_post.open_person(resident)
		return
	if resident != null:
		if bool(resident.get_meta("recruitable", false)):
			if ExpeditionManager.accept_recruit(resident) and resident.data.default_dialogue_id=="demid_intro":
				EconomyManager.status_message.emit("Демид: «Иду. Только шагом. В Купальне дай мне с ними поговорить».")
			return
		resident.open_conversation()

func _notify_prompt_updated() -> void:
	refresh_quest_marker()
	prompt_changed.emit(get_prompt_text())
