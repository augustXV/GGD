extends RefCounted

static func resolve_community(residents: Array[ResidentController], shortage: bool, day: int) -> int:
	# Each resident participates in at most one event per day; rotate who gets priority.
	var remaining := residents.duplicate()
	if remaining.size() < 2:
		return 0
	for i in range(day % remaining.size()):
		remaining.push_back(remaining.pop_front())
	var events: int = 0
	while remaining.size() >= 2:
		var a: ResidentController = remaining.pop_front()
		var best: ResidentController = remaining[0]
		var best_score: int = -1000
		for b: ResidentController in remaining:
			var score: int = int(a.relationships.get(b.data.resident_name, 0))
			if a.hunger <= 40 and b.hunger >= 70 or b.hunger <= 40 and a.hunger >= 70:
				score += 30
			elif a.sanity <= 50 and b.sanity >= 65 or b.sanity <= 50 and a.sanity >= 65:
				score += 25
			elif a.data.work_specialty != "none" and a.data.work_specialty == b.data.work_specialty:
				score += 8
			if a.data.paired_with == b.data.resident_name or b.data.paired_with == a.data.resident_name:
				score += 15
			if score > best_score:
				best_score = score
				best = b
		remaining.erase(best)
		var pair: Array[ResidentController] = [a, best]
		if not resolve_day(pair, shortage).is_empty():
			events += 1
	return events

static func resolve_day(residents: Array[ResidentController], shortage: bool) -> String:
	for a in residents:
		for b in residents:
			if a == b:
				continue
			if a.hunger <= 40 and b.hunger >= 70:
				a.apply_social_deltas(10, 2, 0)
				b.apply_social_deltas(-10, 0, 0)
				return _record(a, b, "ration", "%s поделился пайком с %s." % [b.data.resident_name, a.data.resident_name])
			if a.sanity <= 50 and b.sanity >= 65:
				var bonus: int = 2 if a.social_links.get(b.data.resident_name, "") == "support" else 0
				a.apply_social_deltas(0, 8 + bonus, 0)
				b.apply_social_deltas(0, -2, 0)
				return _record(a, b, "support", "%s успокоил %s после тяжёлого дня." % [b.data.resident_name, a.data.resident_name])
	for i in range(residents.size()):
		var a: ResidentController = residents[i]
		for j in range(i + 1, residents.size()):
			var b: ResidentController = residents[j]
			if shortage and a.hunger <= 55 and b.hunger <= 55:
				a.apply_social_deltas(0, -5, 0)
				b.apply_social_deltas(0, -5, 0)
				return _record(a, b, "conflict", "%s и %s поссорились из-за нехватки пайков." % [a.data.resident_name, b.data.resident_name])
			if a.data.work_specialty != "none" and a.data.work_specialty == b.data.work_specialty and a.sanity >= 50 and b.sanity >= 50 and a.social_links.get(b.data.resident_name, "") != "teamwork":
				a.apply_social_deltas(0, 3, 0)
				b.apply_social_deltas(0, 3, 0)
				return _record(a, b, "teamwork", "%s и %s обсудили наряд и помогли друг другу." % [a.data.resident_name, b.data.resident_name])
	if residents.size() >= 2:
		for i in range(residents.size()):
			var a: ResidentController = residents[i]
			for j in range(i + 1, residents.size()):
				var b: ResidentController = residents[j]
				if int(a.relationships.get(b.data.resident_name, 0)) >= 10:
					continue
				a.apply_social_deltas(0, 2, 0)
				b.apply_social_deltas(0, 2, 0)
				return _record(a, b, "talk", "%s и %s поговорили о пережитом Самосборе." % [a.data.resident_name, b.data.resident_name])
	return ""

static func _record(a: ResidentController, b: ResidentController, kind: String, message: String) -> String:
	a.remember_social_event(b.data.resident_name, kind, message)
	b.remember_social_event(a.data.resident_name, kind, message)
	EconomyManager.status_message.emit(message)
	return kind
