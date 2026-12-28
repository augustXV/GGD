extends RefCounted

const PLANNER := preload("res://scripts/expedition/expedition_planner.gd")

static func bundle(value: Variant, where: String, errors: Array[String]) -> void:
	if not value is Dictionary:
		errors.append(where + ": expected resource bundle")
		return
	for key in value:
		var amount: Variant = value[key]
		if not EconomyManager.RESOURCE_NAMES.has(key) or not (amount is int or amount is float) or float(amount) < 0 or float(amount) != floorf(float(amount)):
			errors.append(where + ": invalid resource/amount " + str(key))

static func unique_ids(ids: Array, where: String, errors: Array[String]) -> void:
	var seen := {}
	for id in ids:
		if not id is String or str(id).is_empty() or seen.has(id):
			errors.append(where + ": empty or duplicate ID " + str(id))
		seen[id] = true

static func text_fields(row: Dictionary, fields: Array, where: String, errors: Array[String]) -> void:
	for field in fields:
		if not row.get(field) is String or str(row.get(field)).strip_edges().is_empty():
			errors.append(where + ": missing text " + field)

static func biomes(data: Resource, errors: Array[String]) -> void:
	var ids: Array = data.ordinary + data.special
	unique_ids(ids, "biomes", errors)
	if data.ordinary.is_empty() or data.special.is_empty():
		errors.append("biomes: empty pool")
	for id in ids + ["DEFAULT"]:
		if not data.titles.get(id) is String or str(data.titles.get(id)).is_empty():
			errors.append("biomes: missing title " + str(id))
		if id == "DEFAULT":
			continue
		var pool: Variant = data.styles.get(id)
		if not pool is Array or pool.is_empty():
			errors.append("biomes: missing styles " + str(id))
			continue
		if pool.all(func(style): return style == "gallery"):
			errors.append("biomes: branch has no non-gallery style " + id)
		for style in pool:
			if not data.style_titles.has(style) or not data.loot.has(style):
				errors.append("biomes: unknown room style " + str(style))
	for id in data.titles:
		if id not in ids + ["DEFAULT"]:
			errors.append("biomes: unused title " + str(id))
	for id in data.styles.keys() + data.quiet:
		if id not in ids:
			errors.append("biomes: unknown ID " + str(id))
	for style in data.style_titles:
		if not data.loot.has(style):
			errors.append("rooms: missing loot " + style)
	for style in data.loot:
		if not data.style_titles.has(style):
			errors.append("rooms: missing title " + style)
		bundle(data.loot[style], "room " + style, errors)
	for style in data.neighbors:
		if not data.style_titles.has(style) or not data.neighbors[style] is Array:
			errors.append("rooms: invalid neighbors " + style)
			continue
		for neighbor in data.neighbors[style]:
			if not data.style_titles.has(neighbor):
				errors.append("rooms: unknown neighbor " + str(neighbor))

	for id in data.require_flats + data.landmark_styles.keys() + data.patrol_limits.keys() + data.patrol_special.keys() + data.patrol_special_chance.keys():
		if id not in ids:
			errors.append("biomes: unknown rule ID " + str(id))
	for id in data.special:
		if not data.style_titles.has(data.landmark_styles.get(id)):
			errors.append("biomes: invalid landmark " + id)
	for id in data.patrol_limits:
		if not data.patrol_limits[id] is int or int(data.patrol_limits[id]) < 0:
			errors.append("biomes: invalid patrol limit " + id)
	if not data.recruit_chances.has("DEFAULT"):
		errors.append("biomes: missing default recruit chance")
	for id in data.recruit_chances.keys() + data.patrol_special_chance.keys():
		var value: Variant = data.recruit_chances.get(id,data.patrol_special_chance.get(id))
		if id not in ids + ["DEFAULT"] or not (value is int or value is float) or float(value) < 0 or float(value) > 1:
			errors.append("biomes: invalid probability " + id)
	for id in ids:
		var rates: Variant = data.fauna_chances.get(id)
		if not rates is Array or rates.size() != 4:
			errors.append("biomes: invalid fauna rates " + id)
		else:
			for rate in rates:
				if not rate is int or int(rate) < 0 or int(rate) > 100:
					errors.append("biomes: invalid fauna probability " + id)
	for kind in ["lift","lost","workers","woodlouse"]:
		if not data.fauna_styles.get(kind) is Array:
			errors.append("biomes: missing fauna styles " + kind)
	for kind in ["lamp","slime","fused","mushroom"]:
		if not data.patrol_special_styles.get(kind) is Array:
			errors.append("biomes: missing patrol styles " + kind)
	for pool in data.fauna_styles.values() + data.patrol_special_styles.values():
		if not pool is Array or pool.is_empty():
			errors.append("biomes: invalid creature room pool")
		else:
			for style in pool:
				if not data.style_titles.has(style):
					errors.append("biomes: unknown creature room style " + str(style))
	for id in data.patrol_special:
		if not data.patrol_special[id] is Array:
			errors.append("biomes: invalid patrol pool " + id)
			continue
		for kind in data.patrol_special[id]:
			if kind not in ["lamp","slime","fused","mushroom"]:
				errors.append("biomes: unknown patrol kind " + str(kind))

static func base_rooms(data: Resource, errors: Array[String]) -> void:
	for id in data.rooms:
		var row: Variant = data.rooms[id]
		if not row is Dictionary or str(id).is_empty():
			errors.append("base room: invalid record " + str(id))
			continue
		text_fields(row,["title","module"],"base room " + id,errors)
		bundle(row.get("cost"),"base room " + id,errors)
		if not EconomyManager.MODULE_LABELS.has(row.get("module")):
			errors.append("base room: unknown module " + id)

static func event_catalog(data: Resource, residents: Array, errors: Array[String]) -> void:
	for id in data.items:
		if str(id).is_empty() or not data.items[id] is String or str(data.items[id]).is_empty():
			errors.append("items: invalid " + str(id))
	for id in data.events:
		var row: Variant = data.events[id]
		if not row is Dictionary or str(id).is_empty():
			errors.append("events: invalid " + str(id))
			continue
		var where := "event " + str(id)
		text_fields(row,["title","category","description"],where,errors)
		var duration: Variant = row.get("duration")
		if not duration is int or int(duration) < 0:
			errors.append(where + ": invalid duration")
		if row.has("system") and row.system not in ["power","pipes","ventilation"]:
			errors.append(where + ": unknown system")
		var required: Variant = row.get("requires", [])
		if not required is Array:
			errors.append(where + ": invalid requires")
		else:
			for actor in required + ([row.actor] if row.has("actor") else []):
				if actor not in residents:
					errors.append(where + ": unknown resident " + str(actor))
		if row.has("item") and not data.items.has(row.item):
			errors.append(where + ": unknown item " + str(row.item))
		if row.has("instant_reward"):
			bundle(row.instant_reward, where, errors)
		var choices: Variant = row.get("choices", [])
		if not choices is Array or (duration is int and duration > 0 and choices.is_empty()):
			errors.append(where + ": missing choices")
			continue
		var ids := []
		for choice in choices:
			if not choice is Dictionary:
				errors.append(where + ": invalid choice")
				continue
			text_fields(choice,["id","label"],where,errors)
			ids.append(choice.get("id", ""))
			if choice.has("item") and not data.items.has(choice.item):
				errors.append(where + ": unknown choice item " + str(choice.item))
			for key in ["cost","reward"]:
				if choice.has(key):
					bundle(choice[key],where,errors)
		unique_ids(ids,where + " choices",errors)

static func dialogues(data: Variant, errors: Array[String]) -> void:
	if not data is Dictionary or data.is_empty():
		errors.append("dialogues: expected nonempty map")
		return
	for id in data:
		var row: Variant = data[id]
		if not row is Dictionary or str(id).is_empty():
			errors.append("dialogue: invalid " + str(id))
			continue
		text_fields(row,["speaker","text"],"dialogue " + id,errors)
		if not row.get("choices") is Array or row.choices.is_empty():
			errors.append("dialogue: missing choices " + id)
			continue
		for choice in row.choices:
			if not choice is Dictionary:
				errors.append("dialogue: invalid choice " + id)
				continue
			text_fields(choice,["label"],"dialogue " + id,errors)
			if not str(choice.get("next_dialogue", "")).is_empty() and not data.has(choice.next_dialogue):
				errors.append("dialogue: unknown next " + str(choice.next_dialogue))
			for key in ["cost","reward"]:
				if choice.has(key):
					bundle(choice[key],"dialogue " + id,errors)

static func resident(data: ResidentData, dialogue_ids: Array, where: String, errors: Array[String]) -> void:
	if data == null:
		errors.append("resident: invalid reference " + where)
		return
	if data.resident_name.strip_edges().is_empty() or data.role_title.strip_edges().is_empty() or data.default_dialogue_id not in dialogue_ids:
		errors.append("resident: missing name/role/dialogue " + where)
	if data.raid_max_hp <= 0 or data.raid_speed_mult <= 0 or data.start_hunger not in range(101) or data.start_sanity not in range(101) or data.start_contamination not in range(101):
		errors.append("resident: invalid values " + where)

static func expedition(cfg: ExpeditionConfig, biome_ids: Array, errors: Array[String]) -> void:
	var paths: Array = [cfg.entry_room_path] + Array(cfg.standard_room_paths) + Array(cfg.unique_room_paths)
	unique_ids(paths,"room paths",errors)
	var ids := []
	var planner := PLANNER.new()
	if cfg.standard_room_paths.is_empty() or cfg.base_target_cells < 10 or cfg.size_variance < 0 or cfg.size_variance >= 1:
		errors.append("expedition: invalid room pool/size")
	for path in paths:
		if not ResourceLoader.exists(path,"PackedScene"):
			errors.append("room: missing scene " + path)
			continue
		var scene := load(path) as PackedScene
		var spec: Dictionary = planner.spec_for(scene)
		if spec.is_empty():
			errors.append("room: missing planner metadata " + path)
		var node := scene.instantiate() if scene != null else null
		if not node is ModularRoom:
			errors.append("room: wrong scene type " + path)
		else:
			ids.append(node.room_id)
			if not spec.is_empty() and spec.sockets.size() != node.get_sockets().size():
				errors.append("room: authored socket metadata mismatch " + path)
			if node.grid_size.x < 1 or node.grid_size.y < 1:
				errors.append("room: invalid grid " + path)
			for biome in node.allowed_biomes:
				if biome not in biome_ids:
					errors.append("room: unknown biome " + biome)
		if node != null:
			node.free()
	unique_ids(ids,"room IDs",errors)
	unique_ids(Array(cfg.recruit_data_pool) + [cfg.nina_data_path],"recruit paths",errors)
	for path in Array(cfg.recruit_data_pool) + [cfg.nina_data_path]:
		if not ResourceLoader.exists(path) or not load(path) is ResidentData:
			errors.append("recruit: unknown ResidentData " + path)
	for key in ["loot_common","loot_rare","loot_secret","story_find_reward","mold_loot","barricade_loot"]:
		bundle(cfg.get(key),"expedition " + key,errors)

static func economy(cfg: EconomyConfig, errors: Array[String]) -> void:
	if cfg.base_storage_cap < 1 or cfg.start_quota_target < 1 or cfg.quota_cycle_day < 1 or cfg.quota_failure_sanity_per_cycle < 0 or cfg.quota_failure_sanity_cap < 0:
		errors.append("economy: invalid limits")
	for id in EconomyManager.RESOURCE_NAMES:
		if int(cfg.get("start_" + id)) < 0 or int(cfg.get("start_" + id)) > cfg.base_storage_cap:
			errors.append("economy: invalid start " + id)
	bundle(cfg.quota_success_reward,"economy quota reward",errors)
