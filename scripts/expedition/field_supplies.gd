extends LootContainer

const P := preload("res://scripts/expedition/interior_parts.gd")
const PROP := preload("res://scripts/visual/prop_visual.gd")
const STOCK := {
	"meds":["Аптечка","bunker_medkit",Vector3(0.54,0.29,0.36)],
	"ammo":["Патронная коробка","bunker_ammo_can",Vector3(0.48,0.32,0.27)],
	"parts":["Инструменты","bunker_toolbox",Vector3(0.62,0.32,0.34)],
	"food":["Консервы","dining_canned_food",Vector3(0.33,0.34,0.33)],
	"fuel":["Канистра","bunker_fuel_can",Vector3(0.45,0.66,0.29)]
}
var taken: Dictionary
var key: String

static func place(parent: Node3D, at: Vector3, kind: String, id: String, memory: Dictionary) -> void:
	if not memory.has("small_finds"):
		memory.small_finds = {}
	if memory.small_finds.has(id):
		return
	var info: Array = STOCK[kind]
	var size: Vector3 = info[2]
	var item = new()
	item.key = id
	item.taken = memory.small_finds
	item.set_meta("optional_drawer",true)
	item.display_name = info[0]
	item.loot_items = {kind: 3 if kind == "ammo" else 1}
	item.position = at
	item.collision_layer = PhysicsManager.TRIGGER_LAYER
	item.collision_mask = 0
	P.collision(item,Vector3(0.7,0.65,0.65)).position.y = 0.31
	parent.add_child(item)
	item.add_to_group("field_supplies")
	if PROP.mount(item,info[1],Vector3.UP * size.y/2,size) == null:
		P.part(item,Vector3.UP * size.y/2,size,P.IVORY)
	P.label(item,Vector3.UP * (size.y+0.22),info[0],5.5)

func interact(_actor: Node3D) -> void:
	if has_meta("archive_carried"):
		return
	if is_looted or not ExpeditionManager.is_expedition_active:
		return
	# The grant emits signals before returning; mark first, roll back on rejection.
	is_looted = true
	if not ExpeditionManager.collect_supplies(loot_items):
		is_looted = false
		EconomyManager.status_message.emit("Нет места в рюкзаке")
		return
	if has_meta("archive_stored"):
		get_meta("archive_stored").call(self,_actor)
	taken[key] = true
	AudioManager.play_at("pickup",global_position,-9.0,12.0)
	EconomyManager.status_message.emit("Взято · " + EconomyManager.format_bundle(loot_items))
	hide()
	collision_layer = 0
	queue_free()

