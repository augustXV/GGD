extends RefCounted

const POST := preload("res://scripts/expedition/district_site_post.gd")
const TITLES := {"pump": "Районная насосная", "substation": "Подстанция", "boiler": "Тепловой узел", "vent": "Вентиляционный узел", "collector": "Коллектор", "relay": "Узел связи", "mail": "Пневмопочта"}
const SERVICES := {"power": "substation", "water": "pump", "heat": "boiler", "ventilation": "vent", "drain": "collector", "comms": "relay", "mail": "mail"}
const LABELS := {"power": "свет", "water": "вода", "heat": "тепло", "ventilation": "воздух", "drain": "стоки", "comms": "связь", "mail": "почта"}
const PARENTS := {"pump": ["substation"], "boiler": ["substation", "pump"], "vent": ["substation"], "collector": ["substation"], "relay": ["substation"], "mail": ["relay", "substation"]}
const DAYS := {"pump": 4, "substation": 8, "boiler": 12, "vent": 16, "collector": 20, "relay": 24, "mail": 28}
const HOME := "home"
var sites: Dictionary = {}
var connected: Array[String] = []
var home_status: Dictionary = {}
var water_reserve: Dictionary = {}
var redirected_to := ""
var heat_transit_open := true
var reserve_until := 0
var last_day := 1
var last_report := ""
var base_id := ""

func reset() -> void:
	sites.clear()
	connected.clear()
	water_reserve.clear()
	home_status.clear()
	redirected_to = ""
	heat_transit_open = true
	reserve_until = 0
	last_day = 1
	last_report = ""
	base_id = ""

func ensure(communities: Dictionary) -> void:
	if base_id != GameManager.current_floor_id:
		reset()
		base_id = GameManager.current_floor_id
	for site: String in TITLES:
		if not sites.has(site):
			sites[site] = {"fault": false, "isolated": false, "known": false, "floor_number": "", "occurred": false}
	connected = [HOME]
	var initial: Array[String] = []
	for id: String in communities:
		var c: Dictionary = communities[id]
		if c.get("district_connected", c.attitude == "friendly" and c.get("known", false)):
			c["district_connected"] = true
			initial.append(id)
	initial.sort()
	for id: String in initial:
		if connected.size() < 3:
			connected.append(id)
	for id: String in connected:
		if not water_reserve.has(id):
			water_reserve[id] = 1
	_refresh(communities)

func site_title(site: String) -> String:
	return str(TITLES.get(site, "Узел"))

func site_live(site: String) -> bool:
	if not sites.has(site):
		return true
	var node: Dictionary = sites[site]
	if node.fault or node.isolated:
		return false
	for parent: String in PARENTS.get(site, []):
		if not site_live(parent):
			return false
	return true

func source_fault(site: String) -> String:
	if sites.has(site) and (sites[site].fault or sites[site].isolated):
		return site
	for parent: String in PARENTS.get(site, []):
		var failure := source_fault(parent)
		if not failure.is_empty():
			return failure
	return ""

func raw_supply(id: String, service: String) -> bool:
	if not connected.has(id):
		return true
	if service == "water" and not redirected_to.is_empty() and redirected_to != id:
		return false
	if service == "heat" and id != HOME and not heat_transit_open:
		return false
	return site_live(str(SERVICES.get(service, "")))

func supply(id: String, service: String) -> bool:
	if raw_supply(id, service):
		return true
	if service == "water":
		return int(water_reserve.get(id, 0)) > 0
	if service == "power" and id == HOME:
		return reserve_until > last_day
	return false

func _refresh(communities: Dictionary) -> void:
	for service: String in SERVICES:
		home_status[service] = supply(HOME, service)
	for id: String in connected:
		if id == HOME or not communities.has(id):
			continue
		var utilities: Dictionary = communities[id].get("utilities", {})
		for service: String in SERVICES:
			utilities[service] = supply(id, service)
		communities[id]["utilities"] = utilities

func home_system_available(system_id: String) -> bool:
	match system_id:
		"pipes": return bool(home_status.get("water", true)) and bool(home_status.get("drain", true))
		"power", "ventilation", "heat", "comms", "mail": return bool(home_status.get(system_id, true))
	return true

func tick(day: int, communities: Dictionary) -> void:
	ensure(communities)
	if day <= last_day:
		return
	while last_day < day:
		last_day += 1
		var engaged := false
		for id: String in connected:
			if id != HOME and int(communities.get(id, {}).get("visits", 0)) > 0:
				engaged = true
		var unresolved := false
		for site: String in sites:
			unresolved = unresolved or bool(sites[site].fault)
		for id: String in connected:
			if raw_supply(id, "water"):
				water_reserve[id] = 1
			else:
				water_reserve[id] = maxi(0, int(water_reserve.get(id, 0)) - 1)
		# First day on a failed supply is covered by the preexisting reserve.
		if engaged and not unresolved:
			for site: String in DAYS:
				if last_day >= int(DAYS[site]) and not sites[site].occurred:
					trigger_fault(site, communities)
					break
		_refresh(communities)
	_notify_home()

func trigger_fault(site: String, communities: Dictionary) -> bool:
	if not sites.has(site) or sites[site].fault:
		return false
	sites[site].fault = true
	sites[site].occurred = true
	_refresh(communities)
	last_report = "Соседи по стояку сообщают о перебоях. Сверь местные приборы и выясни источник." if home_system_available("comms") else "Приборы показывают перебои, районный домофон молчит."
	_notify_home()
	return true

func _notify_home() -> void:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null:
		return
	for floor in loop.get_nodes_in_group("building_floors"):
		if floor is BuildingFloor and floor.procedural_base:
			floor._update_lights()
			for key: String in ["power", "pipes", "ventilation"]:
				var external_available := home_system_available(key)
				var previous := bool(floor.get_meta("external_" + key, true))
				floor.set_meta("external_" + key, external_available)
				if previous and not external_available:
					floor.system_failed.emit(key)
				floor.system_changed.emit(key, floor.get_system_value(key))

func discover(site: String) -> String:
	if not sites.has(site):
		return ""
	var node: Dictionary = sites[site]
	if node.known:
		return str(node.floor_number)
	var used: Dictionary = {}
	for destination in ExpeditionManager.get_floor_destinations():
		used[str(destination.floor_number)] = true
	var offset: int = 57 + TITLES.keys().find(site) * 3
	var number := str(10000 + posmod(int(GameManager.current_floor_id) - 10000 + offset, 90000))
	while used.has(number):
		offset += 1
		number = str(10000 + posmod(int(GameManager.current_floor_id) - 10000 + offset, 90000))
	if not ExpeditionManager.add_discovered_floor(number):
		return ""
	ExpeditionManager.get_floor_state(number)["network_site"] = site
	node.known = true
	node.floor_number = number
	return number

func diagnose_home(system_id: String) -> String:
	ExpeditionManager.community_ids()
	ensure(ExpeditionManager.communities)
	var service := "water" if system_id == "pipes" else system_id
	var target := str(SERVICES.get(service, ""))
	if system_id == "pipes" and raw_supply(HOME, "water") and not raw_supply(HOME, "drain"):
		target = "collector"
	if service == "water" and not redirected_to.is_empty() and redirected_to != HOME:
		return "Местный стояк исправен: поток перенаправлен соседним блоком."
	var culprit := source_fault(target)
	if culprit.is_empty():
		return "Внешняя магистраль в норме; проверяй местное оборудование."
	var number := discover(culprit)
	last_report = "Диагностика: %s — этаж №%s. Местный ремонт не восстановит внешнюю подачу." % [site_title(culprit), number]
	return last_report

func reserve_power() -> bool:
	if raw_supply(HOME, "power") or reserve_until > last_day or not EconomyManager.try_spend({"fuel": 1}):
		return false
	reserve_until = last_day + 1
	_refresh(ExpeditionManager.communities)
	_notify_home()
	last_report = "Резервный генератор запитан до следующего цикла."
	return true

func set_heat_transit(open: bool, communities: Dictionary) -> void:
	if heat_transit_open == open:
		return
	heat_transit_open = open
	_refresh(communities)
	last_report = "Тепло снова проходит к соседям." if open else "Транзит перекрыт: два подключённых блока теряют тепло."
	for id: String in connected:
		if id != HOME and communities.has(id) and not open:
			communities[id].trust = maxi(-100, int(communities[id].trust) - 3)

func redirect_water(id: String, communities: Dictionary) -> bool:
	if not id.is_empty() and not connected.has(id):
		return false
	redirected_to = id
	_refresh(communities)
	_notify_home()
	last_report = "Поток вновь делится между блоками." if id.is_empty() else "Поток направлен одному потребителю; у остальных только резерв."
	return true

func toggle_isolation(site: String) -> bool:
	if not sites.has(site) or not sites[site].known:
		return false
	sites[site].isolated = not sites[site].isolated
	_refresh(ExpeditionManager.communities)
	_notify_home()
	last_report = site_title(site) + (": ветка изолирована." if sites[site].isolated else ": ветка подключена.")
	return true

func repair_site(site: String, actor: Node3D) -> bool:
	if not sites.has(site) or not sites[site].known or not sites[site].fault or not sites[site].isolated:
		return false
	if not ExpeditionManager.is_expedition_active or ExpeditionManager.active_sector == null or ExpeditionManager.active_sector.floor_memory.get("network_site", "") != site:
		return false
	var cost := 2
	if actor is PlayerController and actor.resident_data != null and actor.resident_data.field_skill in ["mechanic", "electric"]:
		cost = 1
	if not ExpeditionManager.spend_field_resources({"parts": cost}):
		return false
	_finish_repair(site)
	return true

func ask_repair(site: String, id: String) -> bool:
	var c: Dictionary = ExpeditionManager.get_community(id)
	if c.is_empty() or c.attitude != "friendly" or c.status != "active" or not c.route_open or int(c.stock.get("parts", 0)) < 2 or not sites.has(site) or not sites[site].known or not sites[site].fault:
		return false
	if not EconomyManager.try_spend({"food": 2}):
		return false
	c.stock.parts -= 2
	c.stock.food += 2
	c.help_debt = int(c.get("help_debt", 0)) + 1
	_finish_repair(site)
	last_report = "%s устранил неисправность по договору." % c.title
	return true

func _finish_repair(site: String) -> void:
	sites[site].fault = false
	sites[site].isolated = false
	_refresh(ExpeditionManager.communities)
	_notify_home()
	last_report = site_title(site) + ": подача восстановлена."

func summary() -> String:
	var available: Array[String] = []
	for service: String in LABELS:
		available.append("%s: %s (резерв)" % [LABELS[service], "есть"] if service == "water" and not raw_supply(HOME, service) and supply(HOME, service) else "%s: %s" % [LABELS[service], "есть" if bool(home_status.get(service, true)) else "нет"])
	return ", ".join(available) + "\n" + last_report

func install_posts(sector: Node3D) -> void:
	var site := str(sector.floor_memory.get("network_site", ""))
	if not TITLES.has(site):
		return
	ensure(ExpeditionManager.communities)
	var entry: Node3D = sector._entry_room
	for i: int in range(3):
		var post := POST.new()
		post.site = site
		post.mode = ["inspect", "isolate", "repair"][i]
		post.position = Vector3(16, 0, -15.5 + i * 2.5)
		entry.add_child(post)
		var cable := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.08, 0.06, 2.5)
		cable.mesh = mesh
		cable.position = Vector3(16, 0.07, -16.8 + i * 2.5)
		entry.add_child(cable)
