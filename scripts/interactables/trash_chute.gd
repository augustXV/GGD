class_name TrashChute
extends InteractableBase

const CONFIG_PATH := "res://data/default_apartment_config.tres"

var config: ApartmentConfig
var current_hp: int = 5
var is_broken: bool = false

func _ready() -> void:
	add_to_group("trash_chutes")
	config = load(CONFIG_PATH) as ApartmentConfig
	assert(config != null, "Не найден ApartmentConfig: " + CONFIG_PATH)
	current_hp = config.chute_max_hp
	WallMaterialLibrary.paint(self, "wall_shared_utility_pipes")
	preload("res://scripts/visual/prop_visual.gd").replace_csg(get_node_or_null("CSGBox3D"), "bunker_dustbin")

func get_prompt_text() -> String:
	if is_broken:
		return "[SPACE] Починить мусоропровод (%d Дет.)" % config.chute_repair_cost
	return "[SPACE] Мусоропровод: сбросить хлам (%d/%d)" % [current_hp, config.chute_max_hp]

func interact(_actor: Node3D) -> void:
	if is_broken:
		if EconomyManager.try_spend({"parts": config.chute_repair_cost}):
			is_broken = false
			AudioManager.play_at("repair",global_position,-9.0,16.0)
			current_hp = config.chute_max_hp
			EconomyManager.status_message.emit("Мусоропровод прочищен и починен.")
			_notify_prompt_updated()
		else:
			EconomyManager.status_message.emit("Нужно %d Деталей для ремонта мусоропровода!" % config.chute_repair_cost)
		return
	current_hp -= 1
	AudioManager.play_at("metal_prop",global_position,-11.0,16.0)
	if randf() < config.chute_find_chance:
		EconomyManager.add_resource("parts", config.chute_parts_reward)
		EconomyManager.status_message.emit("В мусоропроводе блеснули детали. Получено: Детали: %d" % config.chute_parts_reward)
	else:
		EconomyManager.status_message.emit("Хлам сброшен. Ничего полезного.")
	if current_hp <= 0:
		is_broken = true
		EconomyManager.status_message.emit("Мусоропровод засорился и сломан! Фон ползёт по этажу.")
	_notify_prompt_updated()
