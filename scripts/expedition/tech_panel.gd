class_name TechPanel
extends InteractableBase

var is_activated: bool = false
var memory: Dictionary = {}
var memory_key: String = ""

var diagnosed := false
var service: Node3D

func _ready() -> void:
	add_to_group("interactables")

func repair_cost(data: ResidentData) -> int:
	return ExpeditionManager.config.tech_light_parts_cost + (0 if diagnosed or (data != null and data.field_skill == "electric") else 1)

func get_prompt_text() -> String:
	if service != null:
		return "[SPACE] " + service.prompt("power")
	if is_activated:
		return "Аварийный свет включён"
	var leader := get_tree().get_first_node_in_group("player") as PlayerController
	var data := leader.resident_data if leader != null else null
	if not diagnosed and data != null and data.field_skill == "mechanic":
		return "[SPACE] Диагностика щитка · ключ"
	return "[SPACE] Аварийный свет (%d дет.)" % repair_cost(data)

func interact(_actor: Node3D) -> void:
	if service != null:
		service.operate("power", _actor)
		return
	if is_activated:
		EconomyManager.status_message.emit("Аварийный свет уже горит.")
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
	is_activated = true
	if memory.has("used"):
		memory.used[memory_key] = true
	var sector: ExpeditionSector = ExpeditionManager.active_sector
	var room: ModularRoom = _get_own_room()
	if sector != null and room != null:
		sector.light_room_and_neighbors(room)
	EconomyManager.status_message.emit("Аварийный свет залил отсек. Одержимые щурятся и медленнее.")
	_notify_prompt_updated()

func _get_own_room() -> ModularRoom:
	var p: Node = get_parent()
	while p != null:
		if p is ModularRoom:
			return p as ModularRoom
		p = p.get_parent()
	return null

