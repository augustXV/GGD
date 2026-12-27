class_name MedCleanse
extends InteractableBase

const CONFIG_PATH := "res://data/default_apartment_config.tres"

var config: ApartmentConfig
var _cooldown: float = 0.0
var _floor: BuildingFloor = null

func _ready() -> void:
	config = load(CONFIG_PATH) as ApartmentConfig
	assert(config != null, "Не найден ApartmentConfig: " + CONFIG_PATH)
	_floor = FloorLayout.get_floor_of(self)

func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)

func get_prompt_text() -> String:
	if _cooldown > 0.0:
		return "Очистка перезаряжается (%.0f с)" % _cooldown
	return "[SPACE] Обработать заражение (1 химия)"

func interact(_actor: Node3D) -> void:
	if _cooldown > 0.0:
		return
	var worst: ResidentController = null
	for node: Node in get_tree().get_nodes_in_group("residents"):
		var resident := node as ResidentController
		if resident == null or resident.on_expedition or resident.get_floor_index() != FloorLayout.get_floor_index_of(self):
			continue
		if resident.contamination > 0 and (worst == null or resident.contamination > worst.contamination):
			worst = resident
	var player := get_tree().get_first_node_in_group("player") as PlayerController
	var treat_player: bool = player != null and player.contamination > 0 and player.get_floor_index() == FloorLayout.get_floor_index_of(self) and (worst == null or player.contamination >= worst.contamination)
	if not treat_player and worst == null:
		EconomyManager.status_message.emit("Лечение не требуется.")
		return
	if not EconomyManager.try_spend({"meds": 1}):
		EconomyManager.status_message.emit("Для обработки нужна 1 химия.")
		return
	if treat_player:
		player.cleanse_contamination(config.medbay_cleanse_amount)
	else:
		worst.apply_social_deltas(0, 0, -config.medbay_cleanse_amount)
	_cooldown = config.medbay_cleanse_cooldown
	EconomyManager.status_message.emit("Медпункт: обработка завершена.")
	_notify_prompt_updated()