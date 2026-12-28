extends RefCounted

const DATA := preload("res://data/biome_catalog_data.tres")

static var ORDINARY: Array = DATA.ordinary
static var SPECIAL: Array = DATA.special
static var TITLES: Dictionary = DATA.titles
static var STYLES: Dictionary = DATA.styles
static var STYLE_TITLES: Dictionary = DATA.style_titles
static var LOOT: Dictionary = DATA.loot

static func biome_for(number: String, special: bool) -> String:
	var pool: Array = SPECIAL if special else ORDINARY
	return pool[posmod(int(number), pool.size())]

static func style_for(biome: String, rng: RandomNumberGenerator, role: String = "passage") -> String:
	var pool: Array = STYLES.get(biome, STYLES.RESIDENTIAL)
	if role == "arrival":
		return "gallery" if rng.randf() < 0.75 else "service"
	if role == "junction" and rng.randf() < 0.70:
		return "gallery"
	if role == "branch":
		pool = pool.filter(func(style: String) -> bool: return style != "gallery")
	return str(pool[rng.randi_range(0, pool.size() - 1)])

# Galleries and plant rooms connect incompatible sections of the building.
static var NEIGHBORS: Dictionary = DATA.neighbors

static func compatible(a: String, b: String) -> bool:
	return not NEIGHBORS.has(a) or not NEIGHBORS.has(b) or b in NEIGHBORS[a]

static func is_quiet(biome: String) -> bool:
	return biome in DATA.quiet
