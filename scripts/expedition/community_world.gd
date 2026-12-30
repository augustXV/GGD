extends RefCounted

var communities: Dictionary = {}
var labor_contracts: Dictionary = {}

func reset() -> void:
	communities.clear()
	labor_contracts.clear()

func ensure_floor(number: String, index: int, marked: bool) -> void:
	if marked:
		return
	if communities.has(number + ":1"):
		return
	if index in [0, 1]:
		var workshop := index == 0
		_create(number, 1, "Мастерская им. Резникова" if workshop else "Блок Росток", "workshop" if workshop else "farm", "food" if workshop else "parts", "friendly", "active", true)
	elif index in [2, 3]:
		_create(number, 1, "Седьмой отсек", "medbay", "food", "neutral", "quarantine", false)
		_create(number, 2, "Реквизиторы", "guard", "fuel", "hostile", "active", false)
		_create(number, 3, "Блок Н-17", "workshop", "meds", "neutral", "ruined", false)

func _create(number: String, index: int, title: String, profile: String, need: String, attitude: String, status: String, known: bool) -> void:
	var id := "%s:%d" % [number, index]
	var names := ["Лев Миронов", "Ирина Бекетова", "Марат Юдин", "Соня Зотова"] if index == 1 and profile == "farm" else ["Алексей Резников", "Вера Морозова", "Илья Рудаков", "Нина Сафонова"]
	if index > 1 or profile == "medbay":
		names = ["Савелий Крестов", "Тамара Чижова", "Игорь Лебедев", "Ольга Дронова"] if index == 2 else (["Виктор Навин", "Елена Навина"] if status == "ruined" else ["Павел Лапин", "Ада Семина", "Кирилл Фомин", "Майя Котова"])
	var professions := ["accounting", profile, "guard", "workshop"]
	var people: Array[Dictionary] = []
	for i in range(names.size()):
		people.append({"id": "%s:%d" % [id, i], "name": names[i], "profession": professions[i], "alive": true, "sick": status == "quarantine" and i == 2, "away": false})
	communities[id] = {
		"id": id, "floor_number": number, "title": title, "profile": profile, "need": need,
		"attitude": attitude, "status": status, "stock": {"food": 12, "parts": 8, "fuel": 6, "meds": 4, "ammo": 3},
		"people": people, "trust": 30 if attitude == "friendly" else (-45 if attitude == "hostile" else 0),
		"known": known, "last_day": GameManager.current_day, "systems": 70 if status == "ruined" else 85, "quota": 2,
		"route_open": true, "leader": names[0], "utilities": {}, "debt": 0, "personal_links": {}, "labor_contracts": [],
		"last_report": "", "visits": 0, "last_trade": -1, "losses": 0, "strain": 0, "rescued": false
	}

func for_floor(number: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for c: Dictionary in communities.values():
		if c.floor_number == number:
			result.append(c)
	return result

func adjust_trust(id: String, delta: int) -> void:
	if communities.has(id):
		communities[id].trust = clampi(int(communities[id].trust) + delta, -100, 100)

func admit(c: Dictionary) -> bool:
	return c.status == "active" and c.attitude == "friendly" and c.route_open and int(c.trust) >= 15

func greet(id: String) -> String:
	var c: Dictionary = communities.get(id, {})
	if c.is_empty():
		return ""
	c.known = true
	var again: bool = c.visits > 0
	c.visits += 1
	return ("%s: снова вы." if again else "%s: кто там?") % c.leader
func tick(day: int, claim: Callable) -> void:
	var start_day := day
	for c: Dictionary in communities.values():
		start_day = mini(start_day, int(c.last_day))
	for cycle: int in range(start_day + 1, day + 1):
		for c: Dictionary in communities.values():
			if int(c.last_day) >= cycle:
				continue
			_cycle(c, cycle, claim)
			c.last_day = cycle
		_trade_neighbors()

func _cycle(c: Dictionary, cycle: int, claim: Callable) -> void:
	if c.status == "ruined" or c.status == "abandoned":
		return
	var healthy := 0
	var present := 0
	for person: Dictionary in c.people:
		if not person.alive or person.away:
			continue
		present += 1
		if not person.sick:
			healthy += 1
	var stock: Dictionary = c.stock
	for key: String in c.labor_contracts:
		var contract: Dictionary = labor_contracts.get(key, {})
		if contract.is_empty() or contract.direction != "outgoing" or contract.status not in ["active", "delayed"]:
			continue
		present += 1
		if cycle <= int(contract.due_day):
			var product: String = {"farm":"food", "workshop":"parts", "medbay":"meds", "technical":"parts", "guard":"ammo"}.get(contract.profession, "parts")
			stock[product] = mini(30, int(stock.get(product, 0)) + 1)
	var demand := ceili(float(present) / 2.0)
	if not c.get("blackout",false) and bool(c.utilities.get("power", true)) and bool(c.utilities.get("water", true)):
		var output: String = {"farm":"food", "workshop":"parts", "medbay":"meds", "guard":"ammo"}.get(c.profile, "parts")
		stock[output] = mini(30, int(stock.get(output, 0)) + maxi(0, healthy - 1))
	var shortage := maxi(0, demand - int(stock.food))
	stock.food = maxi(0, int(stock.food) - demand)
	var utilities_down := 0
	for key in ["power", "water", "heat", "ventilation", "drain"]:
		if not bool(c.utilities.get(key, true)):
			utilities_down += 1
	c.systems = maxi(0, int(c.systems) - 4 - utilities_down * 3)
	var report: Array[String] = []
	if int(c.systems) < 80 and int(stock.parts) > 0 and healthy > 0:
		stock.parts -= 1
		c.systems = mini(100, int(c.systems) + 12)
		report.append("техника починена")
	var due: int = int(c.quota) if posmod(cycle, 3) == 0 else 0
	var paid := mini(due, int(stock.parts))
	stock.parts -= paid
	c.debt = maxi(0, int(c.debt) + due - paid)
	if paid == due and int(c.debt) > 0 and stock.parts > 0:
		stock.parts -= 1
		c.debt -= 1
	if shortage > 0 or utilities_down >= 2 or int(c.systems) < 35:
		c.strain += 1
		report.append("дефицит и ухудшение состояния")
		for person: Dictionary in c.people:
			if person.alive and not person.away and not person.sick:
				person.sick = true
				break
	else:
		c.strain = maxi(0, int(c.strain) - 1)
	for person: Dictionary in c.people:
		if person.alive and not person.away and person.sick and int(stock.meds) > 0:
			stock.meds -= 1
			person.sick = false
			break
	if int(c.strain) >= 3:
		for person: Dictionary in c.people:
			if person.alive and not person.away and person.sick:
				person.alive = false
				c.losses += 1
				c.strain = 1
				report.append("потеря: " + str(person.name))
				break
	if healthy >= 3 and c.route_open and c.status == "active" and int(stock.get(c.need, 0)) <= 7 and int(stock.fuel) > 0:
		var haul: Dictionary = claim.call(c)
		if not haul.is_empty():
			stock.fuel -= 1
			for key in haul:
				stock[key] = mini(30, int(stock.get(key, 0)) + int(haul[key]))
			c.last_raid = cycle
			report.append("тройка принесла " + EconomyManager.format_bundle(haul))
	c.last_report = "; ".join(report) if not report.is_empty() else "смена прошла без происшествий"

func _trade_neighbors() -> void:
	for c: Dictionary in communities.values():
		if c.status != "active" or c.attitude == "hostile" or not c.route_open:
			continue
		var need := str(c.need)
		if int(c.stock.get(need, 0)) > 5:
			continue
		var offer := str({"farm":"food", "workshop":"parts", "medbay":"meds", "guard":"ammo"}.get(c.profile, "parts"))
		if offer == need or int(c.stock.get(offer, 0)) < 5:
			continue
		for other: Dictionary in communities.values():
			if other == c or other.status != "active" or other.attitude == "hostile" or not other.route_open:
				continue
			if int(other.stock.get(need, 0)) < 7:
				continue
			c.stock[need] = int(c.stock.get(need, 0)) + 2
			c.stock[offer] -= 2
			other.stock[need] -= 2
			other.stock[offer] = mini(30, int(other.stock.get(offer, 0)) + 2)
			c.last_report += "; обмен с " + str(other.title)
			other.last_report += "; обмен с " + str(c.title)
			break
