extends LootContainer

const P := preload("res://scripts/expedition/interior_parts.gd")
const TRACES := ["На полке записаны смены соседей.", "Под бельём лежит забытый эвакуационный талон.", "Вынуты даже полки.", "В блокноте остались имена дежуривших у двери.", "Вещи отсырели после аварии.", "Кто-то оставил сухую подстилку. Можно перевести дух.", "Судя по следам когтей, баррикада не удержала тварей."]
var history: Dictionary
var key: String
var incident: int

func configure(memory: Dictionary, address: String, event: int) -> void:
	if not memory.has("cupboards"):
		memory.cupboards = {}
	set_meta("optional_drawer",true)
	history = memory.cupboards
	key = address
	incident = event
	display_name = "Шкаф · " + address
	is_looted = history.has(key)
	loot_items = [{"parts": 1}, {"meds": 1}, {}, {"ammo": 2, "parts": 1}, {}, {"food": 1}, {"meds": 1, "ammo": 2, "parts": 1}][event].duplicate()
	P.collision(self,Vector3(0.98,1.88,0.78)).position.y = 0.94

func interact(actor: Node3D) -> void:
	if is_looted:
		return
	super.interact(actor)
	if not is_looted:
		return
	history[key] = true
	var change := -4 if incident in [3,6] else (3 if incident == 5 else 0)
	ExpeditionManager.adjust_raid_sanity(change)
	EconomyManager.status_message.emit(TRACES[incident] + (" Рассудок %d." % change if change else "") + " " + EconomyManager.format_bundle(loot_items))

