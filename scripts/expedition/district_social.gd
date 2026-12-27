extends RefCounted

var base_id := ""
var last_day := 1
var wardens: Dictionary = {}
var pair_relations: Dictionary = {}
var maintenance: Dictionary = {}
var displaced: Dictionary = {}
var joint_shortfall := false
var assembly_pending := false
var assembly_done := false
var notices: Array[String] = []

func reset() -> void:
	base_id = ""
	last_day = 1
	wardens.clear()
	pair_relations.clear()
	maintenance.clear()
	displaced.clear()
	joint_shortfall = false
	assembly_pending = false
	assembly_done = false
	notices.clear()

func ensure(world: Dictionary, connected: Array) -> void:
	if base_id != GameManager.current_floor_id:
		reset()
		base_id = GameManager.current_floor_id
	for id: String in world:
		if not wardens.has(id):
			wardens[id] = 0
		if not world[id].has("help_debt"):
			world[id]["help_debt"] = 0
	if connected.size() < 3:
		return
	var a: Dictionary = world.get(connected[1], {})
	var b: Dictionary = world.get(connected[2], {})
	if a.is_empty() or b.is_empty():
		return
	var pair := _pair(str(a.id), str(b.id))
	if pair_relations.has(pair):
		return
	pair_relations[pair] = 0
	# A persistent kinship, separate from agreements between wardens.
	if a.people.size() > 1 and b.people.size() > 1:
		var left: Dictionary = a.people[1]
		var right: Dictionary = b.people[1]
		left["links"] = {str(right.id): "родня"}
		right["links"] = {str(left.id): "родня"}
		a.personal_links[str(left.id)] = left.links
		b.personal_links[str(right.id)] = right.links

func _pair(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a

func _note(c: Dictionary, text: String) -> void:
	c.last_report = (str(c.last_report) + "; " + text).trim_prefix("; ")
	if c.get("known", false):
		notices.push_front(str(c.title) + ": " + text)
		if notices.size() > 8:
			notices.pop_back()

func _living(c: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for person: Dictionary in c.people:
		if person.alive and not person.get("resettled", false):
			result.append(person)
	return result

func _available(c: Dictionary) -> bool:
	return c.status == "active" and c.route_open and c.attitude != "hostile"

func help(id: String, resource: String, units: int, field: bool = false) -> bool:
	var c: Dictionary = ExpeditionManager.get_community(id)
	if c.is_empty() or not c.known or not c.route_open or c.attitude == "hostile" or c.status == "ruined" or resource not in ["food","fuel","parts","meds"] or units < 1 or units > 5 or int(c.stock.get(resource, 0)) + units > 30:
		return false
	if field:
		if not ExpeditionManager.is_expedition_active or ExpeditionManager.current_destination != str(c.floor_number) or not ExpeditionManager.spend_field_resources({resource: units}):
			return false
	else:
		if ExpeditionManager.is_expedition_active or not GameManager.district.home_system_available("comms") or not EconomyManager.try_spend({resource: units}):
			return false
	c.stock[resource] += units
	c.help_debt = int(c.get("help_debt", 0)) - 1
	c.trust = mini(100, int(c.trust) + 4)
	wardens[id] = mini(100, int(wardens.get(id, 0)) + 3)
	if resource == "parts" and int(c.systems) < 50:
		c.systems = mini(100, int(c.systems) + units * 5)
	if int(c.stock.food) >= 5 and int(c.systems) >= 35:
		c.crisis_days = 0
		c.help_requested = false
		c.strain = maxi(0, int(c.strain) - 1)
	_note(c, "Получена помощь: " + EconomyManager.format_bundle({resource: units}))
	return true

func sign_maintenance(id: String) -> bool:
	var c: Dictionary = ExpeditionManager.get_community(id)
	if c.is_empty() or not c.known or not _available(c) or int(c.trust) < 15 or maintenance.has(id) or int(c.stock.parts) < 1 or not GameManager.district.connected.has(id):
		return false
	if not EconomyManager.try_spend({"parts": 1}):
		return false
	c.stock.parts -= 1
	maintenance[id] = {"last_paid": GameManager.current_day, "paid": true}
	_note(c, "Договор: по одной детали на обслуживание общей насосной каждые три цикла.")
	return true

func tick(day: int, world: Dictionary, network) -> void:
	ensure(world, network.connected)
	if day <= last_day:
		return
	last_day = day
	var linked: Array = network.connected
	for id: String in maintenance:
		if not world.has(id):
			continue
		var contract: Dictionary = maintenance[id]
		var c: Dictionary = world[id]
		if day - int(contract.last_paid) < 3:
			continue
		contract.last_paid = day
		var paid := _available(c) and int(c.stock.parts) > 0 and EconomyManager.try_spend({"parts": 1})
		contract.paid = paid
		if paid:
			c.stock.parts -= 1
			_note(c, "Общая насосная обслужена по договору.")
			if joint_shortfall and network.sites.pump.fault and network.sites.pump.known:
				network._finish_repair("pump")
		else:
			wardens[id] = maxi(-100, int(wardens.get(id, 0)) - 4)
			_note(c, "Совместная смена сорвана: нет деталей или закрыт путь.")
			if not joint_shortfall:
				joint_shortfall = network.trigger_fault("pump", world)
	if linked.size() >= 3:
		var key := _pair(str(linked[1]), str(linked[2]))
		if not network.redirected_to.is_empty() or not network.heat_transit_open:
			pair_relations[key] = maxi(-100, int(pair_relations.get(key, 0)) - 2)
	# Contention is reported by the actual shared container memory.
	for id: String in world:
		var c: Dictionary = world[id]
		var competitor := str(c.get("contested_with", ""))
		if not world.has(competitor) or int(c.get("last_contested_day", -1)) != day:
			continue
		var key := _pair(id, competitor)
		pair_relations[key] = maxi(-100, int(pair_relations.get(key, 0)) - 1)
		if world[competitor].known:
			_note(c, "За добычу спорят с " + str(world[competitor].title) + ".")
		else:
			_note(c, "Чужая тройка опередила нас у контейнеров.")
	var crises := 0
	for id: String in world.keys():
		var c: Dictionary = world[id]
		if not _available(c):
			continue
		var outages := 0
		for service: String in ["power","water","heat","ventilation","drain"]:
			if not bool(c.utilities.get(service, true)):
				outages += 1
		var crisis := int(c.stock.food) == 0 or int(c.systems) < 35 or outages >= 2
		if crisis:
			c.crisis_days = int(c.get("crisis_days", 0)) + 1
		else:
			c.crisis_days = maxi(0, int(c.get("crisis_days", 0)) - 1)
		if int(c.crisis_days) >= 2:
			if not bool(c.get("help_requested", false)):
				c.help_requested = true
				_note(c, "Просят помощи: длительный дефицит.")
			if c.known and int(c.crisis_days) >= 3:
				crises += 1
		elif int(c.crisis_days) == 0:
			c.help_requested = false
		if int(c.crisis_days) >= 3:
			if network.connected.has(id) and int(c.trust) < 10 and network.redirected_to.is_empty() and network.site_live("pump"):
				network.redirect_water(id, world)
				_note(c, "Перенаправили воду в свой контур без согласования.")
			_depart(c, world)
		if _living(c).is_empty():
			c.status = "abandoned"
			c.help_requested = false
			_note(c, "Жилой блок опустел. Сохранились вещи и записи.")
	if crises >= 2 and not assembly_done:
		assembly_pending = true

func _depart(c: Dictionary, world: Dictionary) -> void:
	for person: Dictionary in _living(c):
		if person.away or person.sick:
			continue
		var options: Array[Dictionary] = []
		for other: Dictionary in world.values():
			if other.id != c.id and _available(other) and int(other.stock.food) >= 6 and int(other.systems) >= 45 and _living(other).size() < 6:
				options.append(other)
		options.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return _kin_in(a, person) and not _kin_in(b, person))
		if not options.is_empty():
			_move(person, c, options[0])
			return
		if int(c.crisis_days) >= 5:
			_extract_person(c, person)
			displaced[str(person.id)] = {"person": person, "origin": c.id}
			_note(c, "%s ушёл искать убежище." % person.name)
			return

func _kin_in(c: Dictionary, person: Dictionary) -> bool:
	for peer: Dictionary in _living(c):
		if person.get("links", {}).has(str(peer.id)):
			return true
	return false

func _extract_person(c: Dictionary, person: Dictionary) -> void:
	if not c.has("former_residents"):
		c.former_residents = []
	if not c.former_residents.has(str(person.name)):
		c.former_residents.append(str(person.name))
	c.people.erase(person)
	c.personal_links.erase(str(person.id))

func _move(person: Dictionary, from: Dictionary, to: Dictionary) -> void:
	_extract_person(from, person)
	person["origin_block"] = person.get("origin_block", from.id)
	to.people.append(person)
	if person.has("links"):
		to.personal_links[str(person.id)] = person.links
	_note(from, "%s переехал в %s." % [person.name, to.title])
	_note(to, "Поселился %s, прежние знакомства сохранились." % person.name)

func resettle(id: String) -> bool:
	var world: Dictionary = ExpeditionManager.communities
	var block: Dictionary = world.get(id, {})
	if block.is_empty() or not block.known or block.status != "abandoned" or not block.route_open or not GameManager.district.home_system_available("comms"):
		return false
	var person: Dictionary = {}
	var donor: Dictionary = {}
	var displaced_id := ""
	for key: String in displaced:
		if str(displaced[key].origin) == id:
			person = displaced[key].person
			displaced_id = key
			break
	if person.is_empty():
		for other: Dictionary in world.values():
			if other.id == id or not _available(other) or _living(other).size() <= 3 or int(other.stock.food) < 7:
				continue
			for candidate: Dictionary in _living(other):
				if not candidate.away and not candidate.sick and candidate.profession != "accounting":
					person = candidate
					donor = other
					break
			if not person.is_empty(): break
	if person.is_empty() or not EconomyManager.try_spend({"food": 4, "parts": 3}):
		return false
	block.stock.food = mini(30, int(block.stock.food) + 4)
	block.stock.parts = mini(30, int(block.stock.parts) + 3)
	block.systems = maxi(65, int(block.systems))
	block.status = "active"
	block.attitude = "friendly"
	block.crisis_days = 0
	block.strain = 0
	if not donor.is_empty():
		_move(person, donor, block)
	else:
		displaced.erase(displaced_id)
		block.people.append(person)
		if person.has("links"): block.personal_links[str(person.id)] = person.links
	_note(block, "Блок снова жилой. Первый житель: " + str(person.name))
	return true

func convene() -> bool:
	if not assembly_pending or assembly_done or not GameManager.district.home_system_available("comms") or not EconomyManager.try_spend({"food": 1}):
		return false
	assembly_pending = false
	assembly_done = true
	for key: String in pair_relations:
		pair_relations[key] = mini(100, int(pair_relations[key]) + 5)
	notices.push_front("Редкое собрание Управдомов: общая беда, договорились не перекрывать транзит.")
	GameManager.district.set_heat_transit(true, ExpeditionManager.communities)
	GameManager.district.redirect_water("", ExpeditionManager.communities)
	return true

func household_powered(network) -> bool:
	if maintenance.is_empty() or not network.raw_supply("home", "power") or not network.raw_supply("home", "heat") or not network.raw_supply("home", "water"):
		return false
	for contract: Dictionary in maintenance.values():
		if contract.paid:
			return true
	return false

func describe(id: String) -> String:
	var c: Dictionary = ExpeditionManager.get_community(id)
	if c.is_empty():
		return ""
	var relations := "Управдом: %d; долг за помощь: %+d." % [int(wardens.get(id, 0)), int(c.get("help_debt", 0))]
	for other: String in ExpeditionManager.communities:
		if other != id and bool(ExpeditionManager.communities[other].known) and pair_relations.has(_pair(id, other)):
			relations += "\nМежду управдомами (%s): %+d." % [ExpeditionManager.communities[other].title, pair_relations[_pair(id, other)]]
	for person: Dictionary in _living(c):
		for peer_id: String in person.get("links", {}):
			for other: Dictionary in ExpeditionManager.communities.values():
				if not other.known:
					continue
				for peer: Dictionary in _living(other):
					if peer.id == peer_id:
						relations += "\n%s и %s — %s." % [person.name, peer.name, person.links[peer_id]]
	if c.get("help_requested", false):
		relations += "\nПросят помощи: пайки и детали."
	if c.status == "abandoned":
		relations += "\nБывшие жильцы: " + ", ".join(c.get("former_residents", []))
	return relations
