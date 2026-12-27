extends RefCounted

const CREATURE := preload("res://scripts/npc/floor_creature.gd")
const NEST := preload("res://scripts/expedition/worker_nest.gd")
const KINDS := ["lift","lost","workers","woodlouse"]
# One independent roll per floor, in percent. A nest contains two workers.
const CHANCES := {
	"RESIDENTIAL":[4,16,30,36],
	"OCCUPIED":[2,10,25,24],
	"ABANDONED":[10,40,40,48],
	"INDUSTRIAL":[22,34,55,42],
	"CONTAMINATED":[6,46,16,20],
	"BETONVOROT_BIOME":[0,12,20,78],
	"FROST_CONDENSER_BIOME":[8,36,15,14],
	"LIFT_SHAFT_BIOME":[65,28,35,28],
	"SANTEKH_BIOME":[10,15,44,35],
	"GREENHOUSE":[0,18,12,10],
	"QUIET_DEN":[0,0,14,18],
}
const STYLES := {
	"lift":["service","workshop","gallery"],
	"lost":["ruins","service","storage","cold","gallery","workshop"],
	"workers":["storage","workshop","service","gallery"],
	"woodlouse":["ruins","gallery","service","storage","workshop","apartments"],
}

static func rolls(biome: String, floor_seed: int, archive: bool) -> Array[String]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([floor_seed,"floor_fauna"])
	var rates: Array = CHANCES.get(biome,CHANCES.RESIDENTIAL)
	var result: Array[String] = []
	for i in KINDS.size():
		if rng.randi_range(0,99) < rates[i] and not (archive and KINDS[i] in ["lift","workers"]):
			result.append(KINDS[i])
	return result

static func populate(sector: ExpeditionSector, sites: Array[ModularRoom], floor_seed: int, budget: int) -> int:
	var used := 0
	var memory := sector.floor_memory
	var created: Array[String] = []
	for kind in rolls(sector.biome_id,floor_seed,memory.get("has_archive",false)):
		var cost := 1 if kind in ["lift","lost"] else 0
		if cost and budget-used <= 4 and not memory.has(kind+"_dead"):
			continue
		for room in sites:
			if room.get_meta("room_style","") not in STYLES[kind]:
				continue
			var points: Array = room.get_meta("patrol_sites",[])
			if points.is_empty() and room.get_meta("room_style","") != "gallery":
				continue
			var local: Vector3 = points[0].position if not points.is_empty() else Vector3(4,0,4)
			var at := room.to_global(local)
			at.y = room.global_position.y + 0.08
			if memory.get(kind+"_dead",false):
				var pending: Dictionary = memory.get(kind+"_loot",{})
				for id in pending:
					var drop := CREATURE.DROP.new()
					drop.item = pending[id]
					drop.pending = pending
					drop.drop_key = id
					sector.add_child(drop)
					drop.global_position = at
			elif kind == "workers":
				NEST.new().place(sector,at)
				created.append(kind)
			else:
				var mob := CREATURE.new()
				mob.kind = kind
				mob.memory = memory
				sector._add_field_enemy(mob)
				mob.global_position = at
				created.append(kind)
			sites.erase(room)
			used += cost
			break
	sector.generation_stats["floor_fauna"] = created
	return used

