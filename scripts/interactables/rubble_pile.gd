class_name RubblePile
extends InteractableBase

signal cleared

@export var cost_parts: int = 1

var target_slot: ApartmentSlot = null
var anomalous: bool = false
var anomaly_kind: String = "supplies"
var hidden_vent: SecretVentEntry = null

func _ready() -> void:
	WallMaterialLibrary.paint(self, "wall_shared_concrete_panel")
	for node in find_children("*", "CSGBox3D", true, false):
		preload("res://scripts/visual/prop_visual.gd").replace_csg(node, "custom_debris")

func get_prompt_text() -> String:
	if anomalous:
		return "[SPACE] Исследовать изменившуюся квартиру"
	return "[SPACE] Расчистить завал (%d Дет.)" % cost_parts


func _release_anomaly() -> void:
	if not is_instance_valid(target_slot):
		return
	var slot: ApartmentSlot = target_slot
	if anomaly_kind == "stranger":
		var cfg: FloorLayoutConfig = load("res://data/default_floor_layout_config.tres")
		var present: Array[String] = []
		for node: Node in get_tree().get_nodes_in_group("residents"):
			var person := node as ResidentController
			if person != null and person.data != null:
				present.append(person.data.default_dialogue_id)
		for resource: Resource in cfg.resident_pool:
			var candidate := resource as ResidentData
			if candidate != null and not present.has(candidate.default_dialogue_id):
				var stranger := (load("res://scenes/resident.tscn") as PackedScene).instantiate() as ResidentController
				stranger.data = candidate
				slot.add_child(stranger)
				stranger.position = slot.home_spawn(0)
				stranger.set_home(stranger.global_position)
				slot.mark_occupied("occupied")
				slot.decorate_resident(stranger)
				EconomyManager.status_message.emit("За новой дверью оказался жилец: " + stranger.data.resident_name)
				return
	if anomaly_kind == "threat":
		var enemy := (load("res://scenes/enemy_possessed.tscn") as PackedScene).instantiate() as Node3D
		slot.add_child(enemy)
		enemy.position = Vector3(0, 0.1, 1.1)
		slot.mark_occupied("")
		EconomyManager.status_message.emit("Из изменившейся комнаты вышла тварь! Зачистите помещение.")
		return
	EconomyManager.add_bundle({"parts": 2, "food": 1})
	EconomyManager.status_message.emit("За дверью незнакомая квартира. Нашлись старые припасы.")
	slot.mark_occupied("")

func interact(_actor: Node3D) -> void:
	if is_queued_for_deletion():
		return
	if anomalous:
		AudioManager.play_at("rubble",global_position,-6.0,22.0)
		_release_anomaly()
		cleared.emit()
		queue_free()
		return
	if not EconomyManager.try_spend({"parts": cost_parts}):
		EconomyManager.status_message.emit("Нужно %d Деталей для расчистки завала." % cost_parts)
		return
	if hidden_vent != null:
		hidden_vent.visible = true
		EconomyManager.status_message.emit("Под завалом — вентиляционная решётка! Секретный лаз Бори «Крота» открыт.")
	else:
		EconomyManager.status_message.emit("Завал расчищен. Квартиру можно оборудовать или оставить под заселение.")
	if target_slot != null:
		target_slot.mark_occupied("")
	cleared.emit()
	AudioManager.play_at("rubble",global_position,-4.0,28.0)
	PhysicsManager.spawn_debris(get_parent(), global_position, 6, 15.0, 7.0)
	queue_free()
