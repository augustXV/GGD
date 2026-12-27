extends RefCounted

func offers(c: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not ExpeditionManager.community_world.admit(c):
		return result
	for node in ExpeditionManager.get_tree().get_nodes_in_group("residents"):
		var person := node as ResidentController
		if is_instance_valid(person) and person.data != null and person.data.roster_category == "base" and person.can_join_expedition():
			result.append({"id": str(person.get_instance_id()), "name": person.data.resident_name, "profession": person.data.work_specialty, "direction": "outgoing", "post": person.work_status(), "available": true})
	for person: Dictionary in c.people:
		if person.alive and not person.away and not person.sick and str(person.profession) in ["farm", "workshop", "medbay"]:
			var station := _vacant_station(str(person.profession))
			result.append({"id": str(person.id), "name": str(person.name), "profession": str(person.profession), "direction": "incoming", "post": str(station.display_name) if station != null else "нет свободного поста", "available": station != null})
	return result

func sign(id: String, person_id: String, direction: String, duration: int, payment: String) -> bool:
	var c := ExpeditionManager.get_community(id)
	if c.is_empty() or not ExpeditionManager.community_world.admit(c) or duration not in [1, 3] or payment not in ["resource", "service"] or GameManager.current_phase != GameManager.Phase.DAY:
		return false
	var candidate: Dictionary = {}
	for offer: Dictionary in offers(c):
		if offer.id == person_id and offer.direction == direction and offer.available:
			candidate = offer
			break
	if candidate.is_empty():
		return false
	var key := id + "/" + direction + "/" + person_id
	var contracts: Dictionary = ExpeditionManager.community_world.labor_contracts
	if contracts.has(key) and contracts[key].status not in ["complete", "lost"]:
		return false
	var stock_item := str({"workshop": "parts", "farm": "food", "medbay": "meds", "guard": "ammo"}.get(c.profile, "parts"))
	var cost: Dictionary = {stock_item: 2 * duration} if payment == "resource" else {"parts": duration}
	var worker: ResidentController
	var remote: Dictionary = {}
	var station: ProductionStation
	if direction == "outgoing":
		worker = instance_from_id(int(person_id)) as ResidentController if person_id.is_valid_int() and is_instance_id_valid(int(person_id)) else null
		if not is_instance_valid(worker) or not worker.can_join_expedition():
			return false
		if payment == "resource":
			for item in cost:
				if int(c.stock.get(item, 0)) < int(cost[item]):
					return false
			for item in cost:
				c.stock[item] -= cost[item]
		worker.set_meta("neighbor_contract", key)
		worker.set_on_expedition(true)
	elif direction == "incoming":
		for person: Dictionary in c.people:
			if person.id == person_id:
				remote = person
				break
		if remote.is_empty():
			return false
		station = _vacant_station(str(remote.profession))
		if station == null or not EconomyManager.try_spend(cost):
			return false
		remote.away = true
		worker = _spawn_guest(c, remote, station, key)
		if worker == null:
			remote.away = false
			EconomyManager.add_bundle(cost)
			return false
	else:
		return false
	var record := {"id": key, "community_id": id, "person_id": person_id, "direction": direction, "duration": duration, "due_day": GameManager.current_day + duration, "payment": payment, "bundle": cost, "status": "active", "paid": false, "worker_id": worker.get_instance_id(), "worker_name": candidate.name, "profession": candidate.profession, "post": candidate.post}
	contracts[key] = record
	if not c.labor_contracts.has(key):
		c.labor_contracts.append(key)
	EconomyManager.status_message.emit("Договор заключён: " + str(candidate.name))
	return true

func tick(day: int) -> void:
	var contracts: Dictionary = ExpeditionManager.community_world.labor_contracts
	for contract: Dictionary in contracts.values():
		if contract.status in ["complete", "lost"] or int(contract.due_day) > day:
			continue
		var c := ExpeditionManager.get_community(str(contract.community_id))
		if c.is_empty():
			continue
		if int(contract.get("checked_day", -1)) == day:
			continue
		contract.checked_day = day
		if not c.route_open or c.status == "quarantine":
			contract.status = "delayed"
			continue
		var worker := instance_from_id(int(contract.worker_id)) as ResidentController if is_instance_id_valid(int(contract.worker_id)) else null
		if not is_instance_valid(worker) or worker.is_queued_for_deletion():
			contract.status = "lost"
			if contract.direction == "incoming":
				for person: Dictionary in c.people:
					if person.id == contract.person_id:
						person.alive = false
						person.away = false
			continue
		if contract.direction == "outgoing":
			worker.remove_meta("neighbor_contract")
			worker.set_on_expedition(false)
			if not contract.paid:
				if contract.payment == "resource":
					EconomyManager.add_bundle(contract.bundle)
				else:
					var floor := FloorLayout.get_floor_of(worker)
					if floor != null:
						floor.repair_system("power", 10.0 * int(contract.duration))
		else:
			for person: Dictionary in c.people:
				if person.id == contract.person_id:
					person.away = false
			if not contract.paid:
				if contract.payment == "resource":
					for item in contract.bundle:
						c.stock[item] = int(c.stock.get(item, 0)) + int(contract.bundle[item])
				else:
					c.systems = mini(100, int(c.systems) + int(contract.duration) * 10)
			worker._release_work_station()
			worker.queue_free()
		contract.paid = true
		contract.status = "complete"
		ExpeditionManager.adjust_community_trust(str(c.id), 2)
		EconomyManager.status_message.emit("Договор завершён: " + str(contract.worker_name))

func _vacant_station(profession: String) -> ProductionStation:
	for node in ExpeditionManager.get_tree().get_nodes_in_group("production_stations"):
		var station := node as ProductionStation
		if station == null or station.work_role() != profession or (station.worker_id != 0 and is_instance_id_valid(station.worker_id)):
			continue
		var floor := FloorLayout.get_floor_of(station)
		if floor != null and not floor is ExpeditionSector and floor.can_dispatch_to(station.global_position):
			return station
	return null

func _spawn_guest(c: Dictionary, person: Dictionary, station: ProductionStation, key: String) -> ResidentController:
	var floor := FloorLayout.get_floor_of(station)
	if floor == null:
		return null
	var guest := load("res://scenes/resident.tscn").instantiate() as ResidentController
	var data := ResidentData.new()
	data.resident_name = str(person.name)
	data.role_title = "Гость: " + str(c.title)
	data.work_specialty = str(person.profession)
	data.roster_category = "guest_worker"
	guest.data = data
	guest.set_meta("guest_worker", true)
	guest.set_meta("neighbor_contract", key)
	guest.set_meta("community_person_id", person.id)
	floor.add_child(guest)
	guest.global_position = station.work_position() + Vector3(1.2, 0.15, 0)
	guest.set_home(guest.global_position)
	if station.claim(guest):
		guest.work_station = station
	if is_instance_valid(ExpeditionManager.active_sector):
		for npc in ExpeditionManager.active_sector.find_children("*", "Node3D", true, false):
			if npc.get_meta("community_person_id", "") == person.id:
				npc.queue_free()
	return guest
