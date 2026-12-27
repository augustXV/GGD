class_name LootContainer
extends InteractableBase

@export var loot_items: Dictionary = {"parts": 3, "ammo": 2}
@export var refills_daily: bool = false
@export var bonus_find: Dictionary = {}
@export var bonus_message: String = ""
var is_looted: bool = false
var base_module_id: String = ""
var request_item_id: String = ""

func _ready() -> void:
	add_to_group("interactables")
	if refills_daily:
		GameManager.day_started.connect(_on_day_started)

func _on_day_started(_day: int) -> void:
	if is_looted:
		is_looted = false
		_notify_prompt_updated()

func get_prompt_text() -> String:
	if is_looted:
		return "%s (Пусто)" % display_name
	if has_meta("sector_crate"):
		return "[SPACE] Открыть · "+display_name
	var manifest := EconomyManager.format_bundle(loot_items)
	return "[SPACE] %s: %s" % [display_name, manifest]

func interact(_actor: Node3D) -> void:
	if is_looted:
		EconomyManager.status_message.emit("Внутри пусто.")
		return
	var total := loot_items.duplicate()
	for key: String in bonus_find:
		total[key] = int(total.get(key, 0)) + int(bonus_find[key])
	if has_meta("sector_crate") and ExpeditionManager.is_expedition_active:
		var pending := {}
		for id: String in total:
			if int(total[id])>0:
				pending["resource/"+id] = {"kind":"resource","id":id,"count":int(total[id]),"label":EconomyManager.format_bundle({id:total[id]})}
		if not base_module_id.is_empty():
			pending["module"] = {"kind":"module","id":base_module_id,"label":EconomyManager.MODULE_LABELS.get(base_module_id,base_module_id)}
		if not request_item_id.is_empty():
			pending["request"] = {"kind":"request","id":request_item_id,"label":BaseEventManager.CATALOG.ITEMS.get(request_item_id,request_item_id)}
		is_looted = true
		AudioManager.play_at("loot",global_position,-7.0,18.0)
		BaseEventManager.mark_container_taken(self,pending)
		restore_drops(pending)
		EconomyManager.status_message.emit("Контейнер открыт. Подберите вещи рядом с ним.")
		_notify_prompt_updated()
		return
	if not ExpeditionManager.can_take_cargo(total, base_module_id, request_item_id):
		EconomyManager.status_message.emit("Груз не помещается. Выбери другой контейнер или вернись на базу.")
		return
	is_looted = true
	AudioManager.play_at("loot",global_position,-7.0,18.0)
	BaseEventManager.mark_container_taken(self)
	ExpeditionManager.collect_supplies(loot_items)
	if not request_item_id.is_empty():
		if BaseEventManager.collect_item(request_item_id):
			request_item_id = ""
	if not base_module_id.is_empty():
		ExpeditionManager.collect_base_module(base_module_id)
		EconomyManager.status_message.emit("Найден модуль базы: " + str(EconomyManager.MODULE_LABELS.get(base_module_id, base_module_id)))
		base_module_id = ""
	EconomyManager.status_message.emit("Найдено: %s" % EconomyManager.format_bundle(loot_items))
	if not bonus_find.is_empty():
		ExpeditionManager.collect_supplies(bonus_find)
		if not bonus_message.is_empty():
			EconomyManager.status_message.emit(bonus_message)
	_notify_prompt_updated()

func restore_drops(pending: Dictionary) -> void:
	var i := 0
	for key: String in pending:
		var data: Dictionary = pending[key]
		if not data.has("offset"):
			# A 1.6 m box leaves a free strip down both sides of the main aisle.
			data.offset = Vector3((i%3-1)*0.62,-0.55,(1 if i<3 else -1)*(1.22+0.58*floori(i/6.0)))
		var drop := preload("res://scripts/interactables/backpack_drop.gd").new()
		drop.set_meta("crate_drop",true)
		drop.item = data
		drop.pending = pending
		drop.drop_key = key
		drop.position = position+Vector3(data.offset)
		get_parent().add_child(drop)
		i += 1
