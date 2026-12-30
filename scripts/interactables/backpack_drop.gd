extends InteractableBase

const PROP := preload("res://scripts/visual/prop_visual.gd")
const MODEL_KEYS := {"ammo":"bunker_ammo_can", "meds":"bunker_medkit", "food": "dining_canned_food", "parts": "bunker_toolbox", "fuel": "bunker_fuel_can"}
var item: Dictionary
var _taken := false
var pending: Dictionary
var drop_key := ""

func _ready() -> void:
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.45, 0.5, 0.45)
	collision.shape = box
	collision.position.y = 0.25
	add_child(collision)
	add_to_group("field_supplies")
	add_to_group("interactables")
	if PROP.mount(self, MODEL_KEYS.get(item.id, "bunker_crate"), Vector3.UP * 0.17, Vector3(0.35, 0.34, 0.35)) == null:
		var mesh := MeshInstance3D.new()
		var fallback := BoxMesh.new()
		fallback.size = Vector3(0.35, 0.34, 0.35)
		mesh.mesh = fallback
		mesh.position.y = 0.17
		add_child(mesh)

func get_prompt_text() -> String:
	return "[SPACE] Подобрать: " + str(item.label)

func interact(actor: Node3D) -> void:
	if has_meta("archive_carried"):
		return
	if _taken or not ExpeditionManager.is_expedition_active or not is_instance_valid(actor) or actor.global_position.distance_to(global_position) > 3.0:
		return
	# Cargo/resource signals are synchronous: reserve the pickup before granting.
	_taken = true
	var accepted := false
	match item.kind:
		"resource": accepted = ExpeditionManager.collect_supplies({item.id: int(item.get("count",1))})
		"module": accepted = ExpeditionManager.collect_base_module(item.id)
		"weapon": accepted = Armory.recover(int(item.id))
		"request": accepted = BaseEventManager.collect_item(item.id)
	if not accepted:
		_taken = false
		EconomyManager.status_message.emit("В рюкзаке нет свободных ячеек.")
		return
	if not drop_key.is_empty():
		pending.erase(drop_key)
	if has_meta("archive_stored"):
		get_meta("archive_stored").call(self,actor)
	remove_from_group("interactables")
	AudioManager.play_at("pickup", global_position, -9.0, 12.0)
	EconomyManager.status_message.emit("Подобрано: " + str(item.label))
	queue_free()
