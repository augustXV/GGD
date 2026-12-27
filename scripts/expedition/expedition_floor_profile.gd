extends RefCounted

const ORDINARY := ["RESIDENTIAL", "ABANDONED", "OCCUPIED", "INDUSTRIAL", "CONTAMINATED"]
const SPECIAL := ["BETONVOROT_BIOME", "FROST_CONDENSER_BIOME", "LIFT_SHAFT_BIOME", "SANTEKH_BIOME", "GREENHOUSE", "QUIET_DEN"]
const TITLES := {
	"RESIDENTIAL": "Жилой блок", "ABANDONED": "Заброшенный блок", "OCCUPIED": "Обитаемый блок",
	"INDUSTRIAL": "Технический ярус", "CONTAMINATED": "Заражённый сектор",
	"BETONVOROT_BIOME": "Бетонворот", "FROST_CONDENSER_BIOME": "Шахтный Мороз",
	"LIFT_SHAFT_BIOME": "Шахтный Переход", "SANTEKH_BIOME": "Теплотрасса",
	"GREENHOUSE": "Заброшенная оранжерея", "QUIET_DEN": "Тихий Омут",
	"DEFAULT": "Неизвестный блок",
}
const STYLES := {
	"RESIDENTIAL": ["apartments", "apartments", "storage", "gallery", "service", "apartments", "workshop"],
	"ABANDONED": ["apartments", "ruins", "storage", "gallery", "service"],
	"OCCUPIED": ["apartments", "apartments", "service", "storage", "gallery"],
	"INDUSTRIAL": ["service", "workshop", "storage", "gallery", "workshop"],
	"CONTAMINATED": ["ruins", "mold", "mold", "service", "gallery"],
	"BETONVOROT_BIOME": ["ruins", "service", "ruins", "gallery", "storage"],
	"FROST_CONDENSER_BIOME": ["service", "workshop", "storage", "gallery", "cold"],
	"LIFT_SHAFT_BIOME": ["gallery", "service", "workshop", "storage", "gallery"],
	"SANTEKH_BIOME": ["service", "workshop", "storage", "gallery", "service"],
	"GREENHOUSE": ["mold", "storage", "ruins", "gallery", "mold"],
	"QUIET_DEN": ["apartments", "gallery", "storage", "service", "apartments"],
}
const STYLE_TITLES := {
	"apartments": "Жилые квартиры", "storage": "Кладовые", "gallery": "Переход",
	"service": "Инженерный узел", "workshop": "Мастерская", "ruins": "Разгромленный блок",
	"mold": "Споровый очаг", "cold": "Обледенелый участок", "atrium": "Общий зал",
}
const LOOT := {
	"apartments": {"food": 3, "meds": 1}, "storage": {"food": 2, "parts": 2},
	"gallery": {"food": 1, "parts": 1}, "service": {"parts": 3, "fuel": 2},
	"workshop": {"parts": 4, "ammo": 1}, "ruins": {"parts": 2, "meds": 1},
	"mold": {"meds": 2, "food": 1}, "cold": {"fuel": 2, "parts": 2},
	"atrium": {"food": 2, "fuel": 1, "parts": 2},
}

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
const NEIGHBORS := {
	"apartments": ["apartments","ruins","storage"],
	"storage": ["apartments","storage","ruins","workshop","cold"],
	"ruins": ["apartments","storage","ruins","mold","workshop"],
	"mold": ["ruins","mold"],
	"workshop": ["workshop","storage","ruins","cold"],
	"cold": ["cold","workshop","storage"]
}

static func compatible(a: String, b: String) -> bool:
	return not NEIGHBORS.has(a) or not NEIGHBORS.has(b) or b in NEIGHBORS[a]

static func is_quiet(biome: String) -> bool:
	return biome in ["RESIDENTIAL", "OCCUPIED", "SANTEKH_BIOME", "QUIET_DEN"]
