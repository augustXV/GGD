class_name TechPanel
extends InteractableBase

var is_activated: bool = false
var memory: Dictionary = {}
var memory_key: String = ""

var network: Node
var repaired := false
var room_count := 1
var diagnosed := false
var service: Node3D

func _ready() -> void:
	add_to_group("interactables")

func repair_cost(data: ResidentData) -> int:
	return ExpeditionManager.config.tech_light_parts_cost + (0 if diagnosed or (data != null and data.field_skill == "electric") else 1)

func get_prompt_text() -> String:
	if service != null:
		return "[SPACE] " + service.prompt("power")
	if repaired:
		return "[SPACE] %s свет · отсеков %d" % ["Выключить" if is_activated else "Включить",room_count]
	var leader := get_tree().get_first_node_in_group("player") as PlayerController
	var data := leader.resident_data if leader != null else null
	if not diagnosed and data != null and data.field_skill == "mechanic":
		return "[SPACE] Диагностика щитка · ключ"
	return "[SPACE] Аварийный свет (%d дет.)" % repair_cost(data)

func interact(_actor: Node3D) -> void:
	if service != null:
		service.operate("power", _actor)
		return
	if repaired:
		set_power(not is_activated)
		return
	var actor := _actor as PlayerController
	var data := actor.resident_data if actor != null else null
	if not diagnosed and data != null and data.field_skill == "mechanic":
		diagnosed = true
		EconomyManager.status_message.emit("Слесарь нашёл обрыв. Ремонт теперь стоит %d дет." % repair_cost(data))
		_notify_prompt_updated()
		return
	var cost: Dictionary = {"parts": repair_cost(data)}
	if not ExpeditionManager.spend_field_resources(cost):
		EconomyManager.status_message.emit("В грузе нужно %d дет. для ремонта." % cost.parts)
		return
	set_power(true)

func set_power(power: bool) -> void:
	repaired = true
	is_activated = power
	memory.get_or_add("switches",{})[memory_key] = power
	if memory.has("used"): memory.used[memory_key] = true
	if network:
		network.switch(self,power)
	AudioManager.play_at("machine",global_position,-13,11)
	EconomyManager.status_message.emit("Освещение %s · отсеков %d" % ["включено" if power else "отключено",room_count])
	_notify_prompt_updated()
