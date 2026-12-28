extends RefCounted

# Each entry is one unit; its footprint is the existing cargo capacity cost.
const RESOURCE_SHORT := {"food": "ПАЁК", "fuel": "ГСМ", "parts": "ДЕТ"}
const RESOURCE_LABELS := {"food": "Паёк", "fuel": "Канистра топлива", "parts": "Комплект деталей"}
const REQUESTS := preload("res://scripts/building/base_event_catalog.gd")

static func entries(supplies: Dictionary, modules: Array[String], requests: Dictionary, rescue_load: int, pocket_load: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in supplies:
		if id in ["ammo", "meds"]:
			continue
		for unit in maxi(0, int(supplies[id])):
			result.append({"kind": "resource", "id": id, "label": str(RESOURCE_LABELS.get(id, EconomyManager.RESOURCE_NAMES.get(id, id))), "short": str(RESOURCE_SHORT.get(id, "ГРУЗ")), "cells": 2 if id == "fuel" else 1})
	for id: String in modules:
		result.append({"kind": "module", "id": id, "label": str(EconomyManager.MODULE_LABELS.get(id, id)), "short": "МОД", "cells": 5})
	for id: String in requests:
		for unit in maxi(0, int(requests[id])):
			var entry := {"kind": "request", "id": id, "label": str(REQUESTS.ITEMS.get(id, id)), "short": "СХЕМА" if str(id).begins_with("bp_") else "ЗАД", "cells": 1}
			if id=="betonvorot_plumb":
				entry.item_tags = ["betonvorot"]
			result.append(entry)
	for person in range(0, rescue_load, 5):
		result.append({"kind": "reserved", "id": "rescue", "label": "Место для эвакуации", "short": "РЕЗ", "cells": mini(5, rescue_load - person)})
	for unit in maxi(0, pocket_load):
		result.append({"kind": "reserved", "id": "pocket", "label": "Упакованный радиоприёмник", "short": "РАД", "cells": 1})
	return result
