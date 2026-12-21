class_name TechPanel
extends InteractableBase

var is_activated: bool = false

func get_prompt_text() -> String:
	if is_activated:
		return "Аварийный свет включён"
	return "[SPACE] Аварийный свет (%d Дет.) — эта и соседние комнаты" % ExpeditionManager.config.tech_light_parts_cost

func interact(_actor: Node3D) -> void:
	if is_activated:
		EconomyManager.status_message.emit("Аварийный свет уже горит.")
		return
	var cost: Dictionary = {"parts": ExpeditionManager.config.tech_light_parts_cost}
	if not EconomyManager.try_spend(cost):
		EconomyManager.status_message.emit("Нужна %d Деталь для запуска аварийного света!" % ExpeditionManager.config.tech_light_parts_cost)
		return
	is_activated = true
	var sector: ExpeditionSector = ExpeditionManager.active_sector
	var cluster: ExpeditionCluster = _get_own_cluster()
	if sector != null and cluster != null:
		sector.light_cluster(cluster)
	else:
		var room: ExpeditionRoom = _get_own_room()
		if sector != null and room != null:
			sector.light_room_and_neighbors(room)
	EconomyManager.status_message.emit("Аварийный свет залил отсек. Одержимые щурятся и медленнее.")
	_notify_prompt_updated()

func _get_own_cluster() -> ExpeditionCluster:
	var p: Node = get_parent()
	while p != null:
		if p is ExpeditionCluster:
			return p as ExpeditionCluster
		p = p.get_parent()
	return null

func _get_own_room() -> ExpeditionRoom:
	var p: Node = get_parent()
	while p != null:
		if p is ExpeditionRoom:
			return p as ExpeditionRoom
		p = p.get_parent()
	return null
