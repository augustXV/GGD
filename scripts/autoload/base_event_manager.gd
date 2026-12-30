extends Node

signal changed
const CATALOG := preload("res://scripts/building/base_event_catalog.gd")
const MARKER := preload("res://scripts/interactables/base_event_marker.gd")
const MAX_ACTIVE: int = 4
const MAX_HISTORY: int = 24
const RATION_POLICIES := {"need": "Самым голодным", "work": "Рабочим нарядам", "rotation": "По очереди"}
const ROLE_NAMES := {"none": "без наряда", "farm": "грибница", "workshop": "мастерская", "medbay": "медицина", "technical": "техслужба", "accounting": "учёт", "hall": "дежурство"}
func role_name(role: String) -> String:
	return str(ROLE_NAMES.get(role, role))

var active_events: Array[Dictionary] = []
var history: Array[String] = []
var request_stock: Dictionary = {}
var carried_items: Dictionary = {}
var _looted_floor_containers: Dictionary = {}
var training: Array[Dictionary] = []
var party_trust: int = 50
var resident_trust: int = 50
var neighbor_trust: int = 50
var ration_policy: String = "need"
var return_report: String = ""
var return_count: int = 0
var household_feedback := ""
var _seen: Dictionary = {}
var _markers: Dictionary = {}
var _next_id: int = 1
var _last_event: String = ""
var _seed: String = ""
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	ExpeditionManager.expedition_started.connect(_on_raid_started)
	ExpeditionManager.expedition_ended.connect(_on_raid_ended)
	GameManager.day_started.connect(_on_day_started)

func reset_run() -> void:
	for id: Variant in _markers.keys():
		_clear_markers(int(id))
	active_events.clear()
	history.clear()
	request_stock.clear()
	carried_items.clear()
	_looted_floor_containers.clear()
	training.clear()
	_seen.clear()
	party_trust = 50
	resident_trust = 50
	neighbor_trust = 50
	ration_policy = "need"
	return_report = ""
	return_count = 0
	household_feedback = ""
	_next_id = 1
	_last_event = ""
	_seed = ""
	changed.emit()

func _ensure_seed() -> void:
	if _seed != GameManager.current_floor_id:
		_seed = GameManager.current_floor_id
		_rng.seed = int(_seed) + 701873

func has_room(kind: String) -> bool:
	for node: Node in get_tree().get_nodes_in_group("convertible_rooms"):
		if node is ApartmentSlot and node.built_type == kind and node.room_is_safe():
			return true
	return false

func residents(include_guests: bool = false) -> Array[ResidentController]:
	var result: Array[ResidentController] = []
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var person := node as ResidentController
		if is_instance_valid(person) and not person.is_queued_for_deletion() and not person.on_expedition and person.data != null and (include_guests or not bool(person.get_meta("guest_worker", false))):
			var floor_node := FloorLayout.get_floor_of(person)
			if not floor_node is ExpeditionSector:
				result.append(person)
	return result

func base_floor() -> BuildingFloor:
	var scene := get_tree().current_scene
	if scene == null:
		return null
	var manager: Node = scene.get_node_or_null("BuildingManager")
	if manager != null:
		for node: Node in manager.get_children():
			if node is BuildingFloor and not node is ExpeditionSector:
				return node as BuildingFloor
	return null

func _person(id: int) -> ResidentController:
	return instance_from_id(id) as ResidentController if is_instance_id_valid(id) else null

func _log(message: String) -> void:
	history.push_front("День %d • %s" % [GameManager.current_day, message])
	if history.size() > MAX_HISTORY:
		history.pop_back()
	EconomyManager.status_message.emit(message)
	changed.emit()

func get_event(id: int) -> Dictionary:
	for event: Dictionary in active_events:
		if int(event.id) == id:
			return event
	return {}

func available_kinds() -> Array[String]:
	var result: Array[String] = []
	for key: String in CATALOG.EVENTS:
		var spec: Dictionary = CATALOG.EVENTS[key]
		if bool(spec.get("followup_only", false)) or (bool(spec.get("requires_low_trust", false)) and resident_trust >= 40):
			continue
		if not _has_required_residents(spec):
			continue
		if key == _last_event or (bool(spec.get("once", false)) and _seen.has(key)):
			continue
		var already_active: bool = false
		for event: Dictionary in active_events:
			if event.kind == key:
				already_active = true
				break
		if already_active or (int(spec.duration) > 0 and active_events.size() >= MAX_ACTIVE):
			continue
		if key == "inspection" and EconomyManager.quota_failures == 0 and party_trust > 35:
			continue
		if str(spec.get("system", "")) != "" and base_floor() == null:
			continue
		if key in ["shared_meal", "medical_request", "missing_box", "sealed_door", "voices"] and residents().is_empty():
			continue
		result.append(key)
	return result

func _has_required_residents(spec: Dictionary) -> bool:
	for required: String in spec.get("requires", []):
		var found: bool = false
		for person: ResidentController in residents():
			if person.data.default_dialogue_id == required:
				found = true
				break
		if not found:
			return false
	return true

func open_event(kind: String, actor_override: int = 0) -> int:
	if not CATALOG.EVENTS.has(kind):
		return 0
	_ensure_seed()
	var spec: Dictionary = CATALOG.EVENTS[kind]
	if bool(spec.get("once", false)) and _seen.has(kind):
		return 0
	for current: Dictionary in active_events:
		if current.kind == kind:
			return 0
	if int(spec.duration) > 0 and active_events.size() >= MAX_ACTIVE:
		return 0
	var people := residents()
	var actor: ResidentController = null
	if actor_override != 0:
		actor = _person(actor_override)
	elif not people.is_empty():
		actor = people[_rng.randi_range(0, people.size() - 1)]
		for person: ResidentController in people:
			if person.data.default_dialogue_id == str(spec.get("actor", "")):
				actor = person
				break
	var peer: ResidentController = null
	for person: ResidentController in people:
		if person == actor:
			continue
		if peer == null or person.data.default_dialogue_id in spec.get("requires", []):
			peer = person
		if person.data.default_dialogue_id in spec.get("requires", []):
			break
	var id: int = _next_id
	_next_id += 1
	var event: Dictionary = {"id": id, "kind": kind, "remaining": int(spec.duration), "actor": actor.get_instance_id() if actor != null else 0, "actor_name": actor.data.resident_name if actor != null else "Дежурный", "clues": [], "truth": _rng.randi_range(0, 1), "started": GameManager.current_day}
	if spec.has("item"):
		var destinations: Array[Dictionary] = ExpeditionManager.get_floor_destinations()
		destinations = destinations.filter(func(d: Dictionary) -> bool: return ExpeditionManager.has_loot_at(str(d.floor_number)))
		if not destinations.is_empty():
			event["target_floor"] = str(destinations[_rng.randi_range(0, destinations.size() - 1)].get("floor_number", ""))
	event["peer"] = peer.get_instance_id() if peer != null else 0
	_last_event = kind
	_seen[kind] = true
	if int(spec.duration) == 0:
		EconomyManager.add_bundle(spec.get("instant_reward", {}))
		_apply_effects(event, spec)
		_log(str(spec.title) + ". " + str(spec.description))
		return id
	active_events.append(event)
	var floor_node := base_floor()
	if floor_node != null and spec.has("system"):
		floor_node.damage_system(str(spec.system), float(spec.get("start_damage", 0.0)))
	if int(spec.get("clues", 0)) > 0:
		_spawn_clues(event)
	_log("Новое дело: " + str(spec.title))
	return id

func _roll_event() -> String:
	_ensure_seed()
	var options := available_kinds()
	if options.is_empty():
		return "quiet"
	# Conditions change the odds, without making outcomes predictable.
	var weights := PackedFloat32Array()
	for key: String in options:
		var weight: float = 1.0
		if key in ["sealed_door", "voices", "party_order", "neighbor_trade"]:
			weight = 1.5
		if key == "inspection" and party_trust < 40:
			weight = 2.5
		if key == "medical_request" and resident_trust < 40:
			weight = 2.0
		var spec: Dictionary = CATALOG.EVENTS[key]
		var floor_node := base_floor()
		if floor_node != null and spec.has("system") and floor_node.get_system_value(str(spec.system)) < 50.0:
			weight += 1.0
		if spec.has("item") and int(request_stock.get(spec.item, 0)) > 0:
			weight += 0.5
		weights.append(weight)
	return options[_rng.rand_weighted(weights)]

func _on_raid_started(_name: String) -> void:
	if GameManager.liquidator: return
	_ensure_seed()
	carried_items.clear()
	var sector := ExpeditionManager.active_sector
	if not is_instance_valid(sector):
		return
	var crates: Array[Node] = sector.find_children("*", "LootContainer", true, false)
	var candidates: Array[LootContainer] = []
	for node: Node in crates:
		var crate := node as LootContainer
		if crate != null and not crate.has_meta("optional_drawer"):
			if not ExpeditionManager.current_destination.is_empty() and _looted_floor_containers.has(_container_key(crate)):
				crate.is_looted = true
				var remaining = _looted_floor_containers[_container_key(crate)]
				if remaining is Dictionary:
					crate.restore_drops(remaining)
			if not crate.is_looted:
				candidates.append(crate)
	if candidates.is_empty():
		return
	var sought: Array[String] = []
	for event: Dictionary in active_events:
		var item: String = str(CATALOG.EVENTS[event.kind].get("item", ""))
		var destination: String = str(event.get("target_floor", ""))
		if not item.is_empty() and not sought.has(item) and int(request_stock.get(item, 0)) == 0 and (destination.is_empty() or ExpeditionManager.current_destination.is_empty() or destination == ExpeditionManager.current_destination or has_room("radio")):
			sought.append(item)
	if sought.is_empty():
		var ordinary := CATALOG.ITEMS.keys().filter(func(id: String) -> bool: return not id.begins_with("archive_") and id not in ["betonvorot_plumb","bath_smokes"])
		sought.append(str(ordinary[_rng.randi_range(0,ordinary.size()-1)]))
	# One item per matching crate, and at least one request opportunity when possible.
	for item: String in sought:
		if candidates.is_empty():
			break
		var index: int = _rng.randi_range(0, candidates.size() - 1)
		var crate: LootContainer = candidates[index]
		candidates.remove_at(index)
		crate.request_item_id = item
		crate.display_name += " • " + str(CATALOG.ITEMS[item])

func _container_key(crate: Node3D) -> String:
	var p: Vector3 = crate.global_position
	return "%s:%d:%d:%d" % [ExpeditionManager.current_destination, roundi(p.x * 100), roundi(p.y * 100), roundi(p.z * 100)]

func mark_container_taken(crate: Node3D, remaining: Dictionary = {}) -> void:
	if ExpeditionManager.is_expedition_active and not ExpeditionManager.current_destination.is_empty():
		_looted_floor_containers[_container_key(crate)] = remaining

func discard_raid_cargo() -> void:
	carried_items.clear()
	changed.emit()

func collect_item(item: String) -> bool:
	if not ExpeditionManager.is_expedition_active or not CATALOG.ITEMS.has(item) or not ExpeditionManager.can_take_cargo({}, "", item):
		return false
	carried_items[item] = int(carried_items.get(item, 0)) + 1
	ExpeditionManager.cargo_changed.emit()
	_log("Найдено: " + str(CATALOG.ITEMS[item]) + ". Доставить домой.")
	return true

func record_party_return(lost: Array[String], wounded: Array[String], posts: Array[String]) -> void:
	var news: Array[String] = []
	if not posts.is_empty():
		news.append("Во время отсутствия пустовали посты: " + ", ".join(posts) + ".")
	for resident: ResidentController in residents():
		for name: String in lost:
			if resident.data.paired_with != name and int(resident.relationships.get(name, 0)) < 3:
				continue
			resident.apply_social_deltas(0, -4, 0)
			var line := "%s вспоминает %s; дома осталось пустое место." % [resident.data.resident_name, name]
			resident.recent_social_events.push_front(line)
			if resident.recent_social_events.size() > 3: resident.recent_social_events.pop_back()
			news.append(line)
		for name: String in wounded:
			if resident.data.paired_with == name or int(resident.relationships.get(name, 0)) >= 4:
				resident.remember_social_event(name, "support", "%s ждёт возвращения %s к прежнему наряду." % [resident.data.resident_name, name])
	household_feedback = " ".join(news)

func _on_raid_ended() -> void:
	_ensure_seed()
	return_count += 1
	var arrived: PackedStringArray = []
	for item: String in carried_items:
		request_stock[item] = int(request_stock.get(item, 0)) + int(carried_items[item])
		arrived.append("%s ×%d" % [CATALOG.ITEMS[item], carried_items[item]])
	carried_items.clear()
	if GameManager.liquidator: return
	var kind: String = _roll_event()
	open_event(kind)
	return_report = "Возвращение №%d: %s" % [return_count, CATALOG.EVENTS[kind].title]
	if not arrived.is_empty():
		return_report += ". Доставлено: " + ", ".join(arrived)
	if not household_feedback.is_empty():
		return_report += " " + household_feedback
	_log(return_report)
	# The expedition manager emits its own message immediately after this signal.
	call_deferred("_announce_return")

func _announce_return() -> void:
	EconomyManager.status_message.emit(return_report)

func _on_day_started(_day: int) -> void:
	if GameManager.liquidator: return
	_ensure_seed()
	var expired: Array[int] = []
	for event: Dictionary in active_events:
		var spec: Dictionary = CATALOG.EVENTS[event.kind]
		event.remaining = int(event.remaining) - 1
		var floor_node := base_floor()
		if floor_node != null and spec.has("system"):
			floor_node.damage_system(str(spec.system), float(spec.get("daily_damage", 0.0)))
		if int(event.remaining) <= 0:
			_apply_effects(event, {"party": int(spec.get("expiry_party", 0)), "actor_sanity": int(spec.get("expiry_sanity", 0)), "actor_contamination": int(spec.get("expiry_contamination", 0)), "trust": -2})
			if floor_node != null and spec.has("system"):
				floor_node.damage_system(str(spec.system), float(spec.get("expiry_damage", 0.0)))
			_log("Срок дела истёк: " + str(spec.title) + ". Последствия наступили.")
			expired.append(int(event.id))
	for id: int in expired:
		_remove_event(id)
	_advance_training()
	if GameManager.current_day >= 3 and GameManager.current_day % 2 == 1 and active_events.size() < MAX_ACTIVE:
		open_event(_roll_event())
	changed.emit()

func _spawn_clues(event: Dictionary) -> void:
	var floor_node := base_floor()
	if floor_node == null:
		return
	var positions: Array[Vector3] = [floor_node.to_global(Vector3(-2.5, 0.0, 2.5)), floor_node.to_global(Vector3(3.2, 0.0, 3.0))]
	var labels: Array[String] = ["Холл", "Второй участок холла"]
	for node: Node in get_tree().get_nodes_in_group("apartment_slots"):
		var slot := node as ApartmentSlot
		if slot != null and slot.get_floor() == floor_node and slot.room_is_safe():
			positions[1] = slot.global_position + slot.global_transform.basis.z.normalized() * 1.1
			labels[1] = slot.display_name
			break
	event["clue_locations"] = labels.slice(0, int(CATALOG.EVENTS[event.kind].get("clues", 2)))
	var map: RID = floor_node.get_world_3d().navigation_map
	var ids: Array[int] = []
	for index in range(int(CATALOG.EVENTS[event.kind].get("clues", 2))):
		var marker := MARKER.new()
		marker.event_id = int(event.id)
		marker.clue_index = index
		marker.display_name = "показания дежурного" if index == 0 else "след у квартиры"
		floor_node.add_child(marker)
		var nav: Vector3 = NavigationServer3D.map_get_closest_point(map, positions[index])
		marker.global_position = nav if NavigationServer3D.map_get_iteration_id(map) > 0 else positions[index]
		ids.append(marker.get_instance_id())
	_markers[event.id] = ids

func inspect_clue(id: int, index: int) -> bool:
	var event := get_event(id)
	if event.is_empty() or index < 0 or index >= int(CATALOG.EVENTS[event.kind].get("clues", 0)) or index in event.clues:
		return false
	event.clues.append(index)
	_log("Улика: " + clue_text(event, index))
	return true

func clue_text(event: Dictionary, index: int) -> String:
	if event.kind == "inspection":
		return "Капсула опечатана. Сверка назначена через два цикла."
	if event.kind == "party_order":
		return "В описи указан журнал со старым ведомственным штампом."
	if event.kind == "sealed_door":
		if index == 0:
			return "Дежурный сверил ведомость: номер квартиры не существует."
		return "Порог сухой, слышно тихое дыхание." if int(event.truth) == 0 else "На пороге свежий чёрный налёт, голос повторяет одни слова."
	if index == 0:
		return "Дежурные помнят разные голоса и время."
	return "Вещи на месте, гермодверь не повреждена." if int(event.truth) == 0 else "Под плинтусом свежие следы слизи."
	
func can_resolve(id: int, choice: Dictionary) -> bool:
	var event := get_event(id)
	if event.is_empty() or GameManager.current_phase != GameManager.Phase.DAY or ExpeditionManager.is_expedition_active:
		return false
	var spec: Dictionary = CATALOG.EVENTS[event.kind]
	return event.clues.size() >= int(spec.get("clues", 0)) and EconomyManager.has_resources(choice.get("cost", {})) and (not choice.has("item") or int(request_stock.get(choice.item, 0)) > 0)

func resolve_event(id: int, choice_id: String) -> bool:
	var event := get_event(id)
	if event.is_empty():
		return false
	var spec: Dictionary = CATALOG.EVENTS[event.kind]
	for choice: Dictionary in spec.get("choices", []):
		if choice.id != choice_id or not can_resolve(id, choice):
			continue
		if not EconomyManager.try_spend(choice.get("cost", {})):
			return false
		if choice.has("item"):
			request_stock[choice.item] = int(request_stock[choice.item]) - 1
		_apply_effects(event, choice)
		_remove_event(id)
		if choice.get("special", "") == "quarantine":
			open_event("observation", int(event.actor))
		_log("Дело закрыто: %s — %s" % [spec.title, choice.label])
		return true
	return false

func preview_reward(event: Dictionary, effect: Dictionary) -> Dictionary:
	var reward: Dictionary = effect.get("reward", {}).duplicate()
	if event.kind == "neighbor_trade" and effect.get("id", "") == "trade":
		var trust: int = neighbor_trust + int(effect.get("neighbors", 0))
		reward["fuel"] = (4 if trust >= 65 else (2 if trust < 30 else 3)) + (1 if has_room("trade") else 0)
	if event.kind == "party_order" and effect.get("id", "") == "submit" and party_trust + int(effect.get("party", 0)) >= 65:
		reward["parts"] = 1
	return reward

func _apply_effects(event: Dictionary, effect: Dictionary) -> void:
	var reward: Dictionary = preview_reward(event, effect)
	party_trust = clampi(party_trust + int(effect.get("party", 0)), 0, 100)
	resident_trust = clampi(resident_trust + int(effect.get("trust", 0)), 0, 100)
	neighbor_trust = clampi(neighbor_trust + int(effect.get("neighbors", 0)), 0, 100)
	EconomyManager.add_bundle(reward)
	var person := _person(int(event.actor))
	if is_instance_valid(person) and not person.is_queued_for_deletion():
		var isolation_bonus: int = -6 if event.kind == "voices" and effect.get("id", "") == "treat" and has_room("isolation") else 0
		person.apply_social_deltas(0, int(effect.get("actor_sanity", 0)), int(effect.get("actor_contamination", 0)) + isolation_bonus)
		person.recent_social_events.push_front("Управдом: " + str(effect.get("label", CATALOG.EVENTS[event.kind].title)))
		if person.recent_social_events.size() > 3:
			person.recent_social_events.pop_back()
	for other: ResidentController in residents():
		if int(effect.get("group_sanity", 0)) != 0:
			other.apply_social_deltas(0, int(effect.group_sanity), 0)
		if is_instance_valid(person) and other.get_instance_id() == int(event.get("peer", 0)) and int(effect.get("bond", 0)) > 0:
			person.relationships[other.data.resident_name] = clampi(int(person.relationships.get(other.data.resident_name, 0)) + int(effect.bond), -10, 10)
			other.relationships[person.data.resident_name] = clampi(int(other.relationships.get(person.data.resident_name, 0)) + int(effect.bond), -10, 10)
	var floor_node := base_floor()
	var spec: Dictionary = CATALOG.EVENTS[event.kind]
	if floor_node != null and spec.has("system") and effect.has("repair"):
		floor_node.repair_system(str(spec.system), float(effect.repair))
	if effect.get("special", "") == "investigate":
		if int(event.truth) == 0:
			EconomyManager.add_bundle({"food": 2, "parts": 1})
			_log("След оказался безопасным: найден запас, жильцы успокоились.")
			if is_instance_valid(person):
				person.apply_social_deltas(0, 6, 0)
		else:
			_log("Из комнаты потянуло фоном. Осмотрщик заражён, помещение закрыто.")
			if is_instance_valid(person):
				person.apply_social_deltas(0, -8, 4 if has_room("relic_storage") else 12)
			if floor_node != null:
				floor_node.damage_system("ventilation", 5.0 if has_room("relic_storage") else 12.0)

func _remove_event(id: int) -> void:
	for i in range(active_events.size() - 1, -1, -1):
		if int(active_events[i].id) == id:
			active_events.remove_at(i)
	_clear_markers(id)
	changed.emit()

func _clear_markers(id: int) -> void:
	for marker_id: int in _markers.get(id, []):
		if is_instance_id_valid(marker_id):
			instance_from_id(marker_id).queue_free()
	_markers.erase(id)

func record_quota(success: bool) -> void:
	party_trust = clampi(party_trust + (4 if success else -6), 0, 100)
	changed.emit()

func set_ration_policy(policy: String) -> void:
	if RATION_POLICIES.has(policy):
		ration_policy = policy
		changed.emit()

func order_rations(people: Array[ResidentController]) -> void:
	match ration_policy:
		"work":
			people.sort_custom(func(a: ResidentController, b: ResidentController) -> bool:
				var aw: bool = a.data.work_specialty != "none"
				var bw: bool = b.data.work_specialty != "none"
				return aw if aw != bw else a.hunger < b.hunger)
		"rotation":
			people.sort_custom(func(a: ResidentController, b: ResidentController) -> bool: return a.data.resident_name < b.data.resident_name)
			if not people.is_empty():
				for i in range(GameManager.current_day % people.size()):
					people.push_back(people.pop_front())
		_:
			people.sort_custom(func(a: ResidentController, b: ResidentController) -> bool: return a.hunger < b.hunger)

func carried_text() -> String:
	var entries: PackedStringArray = []
	for item: String in carried_items:
		entries.append("%s ×%d" % [CATALOG.ITEMS[item], carried_items[item]])
	return ", ".join(entries)

func stock_text() -> String:
	var entries: PackedStringArray = []
	for item: String in request_stock:
		if int(request_stock[item]) > 0:
			entries.append("%s ×%d" % [CATALOG.ITEMS[item], request_stock[item]])
	return ", ".join(entries) if not entries.is_empty() else "нет"

func restricted_reason(person: ResidentController) -> String:
	for event: Dictionary in active_events:
		if int(event.actor) == person.get_instance_id():
			if event.kind == "observation":
				return "Карантин"
			if event.kind == "refusal":
				return "Отказ от наряда"
	return ""

func is_training_busy(person: ResidentController) -> bool:
	for lesson: Dictionary in training:
		if person.get_instance_id() in [int(lesson.student), int(lesson.mentor)]:
			return true
	return false

func training_partner(person: ResidentController) -> ResidentController:
	for lesson: Dictionary in training:
		if int(lesson.student) == person.get_instance_id():
			return _person(int(lesson.mentor))
		if int(lesson.mentor) == person.get_instance_id():
			return person
	return null

func start_training(student: ResidentController) -> bool:
	if GameManager.current_phase != GameManager.Phase.DAY or ExpeditionManager.is_expedition_active or not is_instance_valid(student) or student.data == null or student.on_expedition or is_training_busy(student):
		return false
	var role: String = student.data.work_specialty
	if role not in ["farm", "workshop", "medbay", "technical", "accounting"] or student.skill_level(role) >= 2:
		_log("Выбери наряд, которому жилец ещё не обучен.")
		return false
	for mentor: ResidentController in residents():
		if mentor != student and mentor.skill_level(role) > student.skill_level(role) and mentor.can_join_expedition() and mentor.sanity >= 50:
			var cycles: int = 1 if has_room("school") else 2
			training.append({"student": student.get_instance_id(), "mentor": mentor.get_instance_id(), "role": role, "remaining": cycles})
			_log("%s учит %s: %s, %d цикл(а) без обычного наряда." % [mentor.data.resident_name, student.data.resident_name, role_name(role), cycles])
			return true
	_log("Нет свободного наставника для этого наряда.")
	return false

func cancel_training(person: ResidentController) -> void:
	for i in range(training.size() - 1, -1, -1):
		if person.get_instance_id() in [int(training[i].student), int(training[i].mentor)]:
			training.remove_at(i)
			_log("Обучение прекращено.")
			return

func _advance_training() -> void:
	for i in range(training.size() - 1, -1, -1):
		var lesson: Dictionary = training[i]
		var student := _person(int(lesson.student))
		var mentor := _person(int(lesson.mentor))
		if not is_instance_valid(student) or not is_instance_valid(mentor) or student.is_queued_for_deletion() or mentor.is_queued_for_deletion():
			training.remove_at(i)
			_log("Занятие сорвалось: один из участников отсутствует.")
			continue
		if student.on_expedition or mentor.on_expedition or not restricted_reason(student).is_empty() or not restricted_reason(mentor).is_empty() or student.sanity < 35 or mentor.sanity < 35 or student.last_work_day == GameManager.current_day - 1 or mentor.last_work_day == GameManager.current_day - 1:
			continue
		lesson.remaining = int(lesson.remaining) - 1
		if int(lesson.remaining) <= 0:
			student.learned_skills[lesson.role] = mini(2, student.skill_level(str(lesson.role)) + 1)
			student.remember_social_event(mentor.data.resident_name, "teamwork", "Успешно закончили обучение.")
			training.remove_at(i)
			_log("%s освоил навык: %s." % [student.data.resident_name, role_name(str(lesson.role))])
