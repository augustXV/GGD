class_name ExpeditionClusterGenerator
extends RefCounted

const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
const GAP: float = 2.0
const MAX_ATTEMPTS: int = 40

var _rng := RandomNumberGenerator.new()

func generate(config: ExpeditionConfig, defs: Dictionary, kind: String, depth: int = 0) -> Array[Dictionary]:
	_rng.randomize()
	var target: int = _rng.randi_range(config.cluster_min, config.cluster_max)
	if kind == "secret":
		target = maxi(3, target - 1)
	var placements: Array[Dictionary] = []
	var entry: ExpeditionClusterDef = defs["entry"] as ExpeditionClusterDef
	placements.append({"def": entry, "center": Vector2.ZERO, "links": [] as Array[Dictionary]})
	var attempts: int = 0
	while placements.size() < target and attempts < MAX_ATTEMPTS:
		attempts += 1
		var parent_idx: int = _rng.randi_range(0, placements.size() - 1)
		var parent: Dictionary = placements[parent_idx]
		var parent_def: ExpeditionClusterDef = parent["def"]
		if parent_def.is_dead_end:
			continue
		var dir: Vector2i = DIRS[_rng.randi_range(0, DIRS.size() - 1)]
		if not parent_def.has_exit(dir) or _has_link(parent, dir):
			continue
		var child_def: ExpeditionClusterDef = _roll_def(config, defs)
		var opposite: Vector2i = -dir
		if not child_def.has_exit(opposite):
			continue
		var parent_rect: Rect2 = parent_def.rect_at(parent["center"])
		var child_center: Vector2 = _attach_center(parent_rect, child_def.size, dir)
		var child_rect: Rect2 = child_def.rect_at(child_center)
		if _overlaps_any(child_rect, placements):
			continue
		var child_idx: int = placements.size()
		var mid: Vector2 = _passage_mid(parent_rect, child_rect, dir)
		var parent_links: Array[Dictionary] = parent["links"]
		parent_links.append({"dir": dir, "other": child_idx, "mid": mid})
		placements.append({"def": child_def, "center": child_center, "links": [{"dir": opposite, "other": parent_idx, "mid": mid}] as Array[Dictionary]})
	if placements.size() < 3 and depth < 8:
		return generate(config, defs, kind, depth + 1)
	return placements

func _attach_center(parent_rect: Rect2, child_size: Vector2, dir: Vector2i) -> Vector2:
	var center: Vector2 = parent_rect.get_center()
	if dir == Vector2i.UP:
		return Vector2(center.x, parent_rect.position.y - GAP - child_size.y * 0.5)
	if dir == Vector2i.DOWN:
		return Vector2(center.x, parent_rect.end.y + GAP + child_size.y * 0.5)
	if dir == Vector2i.RIGHT:
		return Vector2(parent_rect.end.x + GAP + child_size.x * 0.5, center.y)
	return Vector2(parent_rect.position.x - GAP - child_size.x * 0.5, center.y)

func _passage_mid(parent_rect: Rect2, child_rect: Rect2, dir: Vector2i) -> Vector2:
	if dir == Vector2i.UP or dir == Vector2i.DOWN:
		var z: float = (parent_rect.position.y + child_rect.end.y) * 0.5 if dir == Vector2i.UP else (parent_rect.end.y + child_rect.position.y) * 0.5
		return Vector2(parent_rect.get_center().x, z)
	var x: float = (parent_rect.end.x + child_rect.position.x) * 0.5 if dir == Vector2i.RIGHT else (parent_rect.position.x + child_rect.end.x) * 0.5
	return Vector2(x, parent_rect.get_center().y)

func _overlaps_any(rect: Rect2, placements: Array[Dictionary]) -> bool:
	var grown := Rect2(rect.position - Vector2(0.5, 0.5), rect.size + Vector2(1.0, 1.0))
	for p: Dictionary in placements:
		var other: Rect2 = (p["def"] as ExpeditionClusterDef).rect_at(p["center"])
		if grown.intersects(other):
			return true
	return false

func _has_link(placement: Dictionary, dir: Vector2i) -> bool:
	for link: Dictionary in placement["links"]:
		if link["dir"] == dir:
			return true
	return false

func _roll_def(config: ExpeditionConfig, defs: Dictionary) -> ExpeditionClusterDef:
	var weights: Dictionary = {
		"section": config.weight_section,
		"hangar": config.weight_hangar,
		"tech": config.weight_tech_cluster,
		"anomaly": config.weight_anomaly_cluster,
	}
	var total: float = 0.0
	for w: float in weights.values():
		total += w
	var roll: float = _rng.randf_range(0.0, total)
	var acc: float = 0.0
	for key: String in weights.keys():
		acc += float(weights[key])
		if roll <= acc:
			return defs[key] as ExpeditionClusterDef
	return defs["section"] as ExpeditionClusterDef
