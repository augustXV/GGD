class_name ProductionStation
extends InteractableBase

@export var action_verb: String = "Производство"
@export var input_cost: Dictionary = {"fuel": 1}
@export var output_items: Dictionary = {"food": 3}
var pending: bool = false
var worker_id: int = 0
var shift_bonus: int = 0

func _ready() -> void:
	add_to_group("production_stations")

func work_role() -> String:
	if output_items.has("food"):
		return "farm"
	if output_items.has("meds"):
		return "medbay"
	if output_items.has("parts") or output_items.has("ammo"):
		return "workshop"
	return ""

func work_position() -> Vector3:
	return global_position + global_transform.basis.z.normalized() * 1.5

func claim(worker: ResidentController) -> bool:
	var floor_node := FloorLayout.get_floor_of(self)
	if floor_node != null and not floor_node.can_dispatch_to(global_position):
		return false
	if worker_id != 0 and is_instance_id_valid(worker_id) and worker_id != worker.get_instance_id():
		return false
	if worker.data == null or worker.data.work_specialty != work_role() or BaseEventManager.is_training_busy(worker):
		return false
	worker_id = worker.get_instance_id()
	return true

func release(worker: ResidentController) -> void:
	if worker_id == worker.get_instance_id():
		worker_id = 0

func effective_input_cost() -> Dictionary:
	var cost := input_cost.duplicate()
	if work_role() == "farm" and GameManager.household_powered():
		cost.erase("fuel")
	return cost

func try_worker_shift(worker: ResidentController, planned: bool = false) -> bool:
	if worker_id != worker.get_instance_id() or worker.last_work_day == GameManager.current_day:
		return false
	if worker.on_expedition or BaseEventManager.is_training_busy(worker):
		return false
	if worker.global_position.distance_to(work_position()) > 1.6 and (not planned or not worker.can_reach_work(work_position())):
		return false
	if pending or not EconomyManager.has_resources(effective_input_cost()):
		return false
	if not _queue_shift():
		return false
	worker.last_work_day = GameManager.current_day
	var specialists: Dictionary = {"farm": ["nyura_intro", "valya_intro", "narek_intro", "zoya_intro"], "workshop": ["semyonich_intro", "zhora_intro", "palych_intro", "payalnik_intro"], "medbay": ["marina_intro", "kovalev_intro"]}
	shift_bonus = 1 if worker.skill_level(work_role()) > 0 or worker.data.default_dialogue_id in specialists.get(work_role(), []) else 0
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var peer := node as ResidentController
		if peer != null and peer != worker and not peer.on_expedition and peer.data != null and peer.data.work_specialty == worker.data.work_specialty and int(worker.relationships.get(peer.data.resident_name, 0)) >= 4:
			shift_bonus += 1
			break
	return true

func get_prompt_text() -> String:
	var worker := instance_from_id(worker_id) as ResidentController if worker_id != 0 and is_instance_id_valid(worker_id) else null
	var suffix: String = " | %s" % worker.data.resident_name if is_instance_valid(worker) and worker.data != null else ""
	if _network_factor() <= 0.0:
		suffix += " | авария: смена недоступна"
	elif _network_factor() < 1.0:
		suffix += " | авария: выход снижен"
	if pending:
		return "%s — в работе до следующего цикла%s" % [display_name, suffix]
	return "[SPACE] %s (%s → %s; 1 цикл)%s" % [
		action_verb,
		EconomyManager.format_bundle(effective_input_cost()),
		EconomyManager.format_bundle(output_items),
		suffix
	]

func interact(_actor: Node3D) -> void:
	_queue_shift()

func _network_factor() -> float:
	var floor_node := FloorLayout.get_floor_of(self)
	if floor_node == null:
		return 1.0
	if not floor_node.can_dispatch_to(global_position) or floor_node.is_system_failed("power"):
		return 0.0
	if (work_role() == "farm" and floor_node.is_system_failed("ventilation")) or (work_role() == "medbay" and floor_node.is_system_failed("pipes")):
		return 0.0
	var health: float = floor_node.get_system_value("power")
	if work_role() == "farm":
		health = minf(health, floor_node.get_system_value("ventilation"))
	elif work_role() == "medbay":
		health = minf(health, floor_node.get_system_value("pipes"))
	return 0.0 if health <= 0.0 else (0.5 if health < 35.0 else 1.0)

func _queue_shift() -> bool:
	if pending or GameManager.current_phase != GameManager.Phase.DAY:
		return false
	if _network_factor() <= 0.0:
		EconomyManager.status_message.emit(display_name + ": работа сорвана из-за коммунальной аварии.")
		return false
	if not EconomyManager.try_spend(effective_input_cost()):
		EconomyManager.status_message.emit("Не хватает ресурсов: %s" % EconomyManager.format_bundle(effective_input_cost()))
		return false
	pending = true
	if is_inside_tree():
		AudioManager.play_at("machine",global_position,-12.0,17.0)
	_notify_prompt_updated()
	EconomyManager.status_message.emit("%s: заказ принят на один цикл." % display_name)
	return true

func projected_output() -> Dictionary:
	var result: Dictionary = output_items.duplicate()
	for key: String in result:
		result[key] = floori((int(result[key]) + shift_bonus) * _network_factor())
	return result

func complete_shift() -> void:
	if not pending:
		return
	pending = false
	var result: Dictionary = projected_output()
	shift_bonus = 0
	if is_inside_tree():
		AudioManager.play_at("machine",global_position,-14.0,15.0)
	EconomyManager.add_bundle(result)
	EconomyManager.status_message.emit("%s: получено %s" % [display_name, EconomyManager.format_bundle(result)])
	_notify_prompt_updated()
