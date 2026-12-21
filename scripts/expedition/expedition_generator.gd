class_name ExpeditionGenerator
extends RefCounted

const DIRS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

var _rng := RandomNumberGenerator.new()

func generate(min_rooms: int, max_rooms: int, config: ExpeditionConfig) -> Dictionary:
	_rng.randomize()
	var target: int = _rng.randi_range(min_rooms, max_rooms)
	var cells: Dictionary = {Vector2i.ZERO: "ENTRY"}
	var frontier: Array[Vector2i] = _get_frontier(cells)
	while cells.size() < target and not frontier.is_empty():
		var idx: int = _rng.randi_range(0, frontier.size() - 1)
		var cell: Vector2i = frontier[idx]
		frontier.remove_at(idx)
		if cells.has(cell):
			continue
		cells[cell] = _roll_type(config)
		frontier = _get_frontier(cells)
	_guarantee_room_types(cells)
	return cells

func _get_frontier(cells: Dictionary) -> Array[Vector2i]:
	var frontier: Array[Vector2i] = []
	for cell: Vector2i in cells.keys():
		for dir: Vector2i in DIRS:
			var neighbor: Vector2i = cell + dir
			if not cells.has(neighbor) and not frontier.has(neighbor):
				frontier.append(neighbor)
	return frontier

func _roll_type(config: ExpeditionConfig) -> String:
	var weights: Dictionary = {
		"EMPTY": config.weight_empty,
		"LOOT": config.weight_loot,
		"DANGER": config.weight_danger,
		"ANOMALY": config.weight_anomaly,
		"SECRET_VENT": config.weight_secret_vent,
		"TECH": config.weight_tech,
		"BARRICADE": config.weight_barricade,
	}
	var total: float = 0.0
	for w: float in weights.values():
		total += w
	var roll: float = _rng.randf_range(0.0, total)
	var acc: float = 0.0
	for type_name: String in weights.keys():
		acc += float(weights[type_name])
		if roll <= acc:
			return type_name
	return "EMPTY"

func _guarantee_room_types(cells: Dictionary) -> void:
	var types: Array[String] = []
	for cell: Vector2i in cells.keys():
		if cell != Vector2i.ZERO:
			types.append(str(cells[cell]))
	if not types.has("LOOT") and not types.is_empty():
		_force_type(cells, "LOOT")
	if not types.has("DANGER") and not types.is_empty():
		_force_type(cells, "DANGER")

func _force_type(cells: Dictionary, type_name: String) -> void:
	var candidates: Array[Vector2i] = []
	for cell: Vector2i in cells.keys():
		if cell != Vector2i.ZERO and str(cells[cell]) == "EMPTY":
			candidates.append(cell)
	if candidates.is_empty():
		for cell: Vector2i in cells.keys():
			if cell != Vector2i.ZERO:
				candidates.append(cell)
	if not candidates.is_empty():
		cells[candidates[_rng.randi_range(0, candidates.size() - 1)]] = type_name
