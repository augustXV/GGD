class_name FactionManager
extends RefCounted

const STANDING_HOSTILE: int = -100
const STANDING_CAUTIOUS: int = 0
const STANDING_NEUTRAL: int = 15

static func get_standing(faction_id: String) -> int:
	match faction_id:
		"liquidators":
			return STANDING_CAUTIOUS
		"skvoznyaki", "santekh":
			return STANDING_NEUTRAL
		_:
			return STANDING_HOSTILE

static func build_matrix(factions: Array[String]) -> Dictionary:
	var matrix: Dictionary = {}
	for faction: String in factions:
		matrix[faction] = get_standing(faction)
	matrix["player"] = STANDING_NEUTRAL
	return matrix
