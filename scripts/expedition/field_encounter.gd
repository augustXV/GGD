extends InteractableBase

var kind: String = "clue"
var memory: Dictionary = {}
var memory_key: String = ""
var faction: String = ""
var reward: Dictionary = {}
var resolved: bool = false

func _ready() -> void:
	add_to_group("field_encounters")
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	resolved = bool(memory.get("used", {}).get(memory_key, false))
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 1.2, 1.0)
	shape.shape = box
	shape.position.y = 0.6
	add_child(shape)
	var mesh_node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.7, 0.85 if kind == "trade" else 0.35, 0.7)
	mesh_node.mesh = mesh
	mesh_node.position.y = mesh.size.y * 0.5
	if kind == "trade":
		var coat := CapsuleMesh.new()
		coat.radius = 0.33
		coat.height = 1.6
		mesh_node.mesh = coat
		mesh_node.position.y = 0.80
		var head := MeshInstance3D.new()
		var sphere := SphereMesh.new()
		sphere.radius = 0.21
		sphere.height = 0.42
		head.mesh = sphere
		head.position.y = 1.64
		var skin := StandardMaterial3D.new()
		skin.albedo_color = Color(0.64, 0.57, 0.48)
		head.material_override = skin
		add_child(head)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.65, 0.52) if kind == "trade" else Color(0.62, 0.49, 0.21)
	mesh_node.material_override = mat
	add_child(mesh_node)
	if kind != "trade":
		var key := "bunker_papers" if kind == "clue" else ("custom_bench" if kind == "rest" else "bunker_footlocker")
		if preload("res://scripts/visual/prop_visual.gd").mount(self, key, mesh_node.position, mesh.size) != null:
			mesh_node.hide()
	if kind == "trade":
		var appearance: Array = ["scavenger", Color("#a1a38c"), 1.75]
		if faction == "santekh":
			appearance = ["worker", Color("#777b6d"), 1.76]
		elif faction == "liquidators":
			appearance = ["hazmat", Color("#b0b9a0"), 1.84]
		var skin = preload("res://scripts/visual/actor_visual.gd").mount(self, self, appearance, false)
		if skin != null:
			mesh_node.hide()
			for child in get_children():
				if child is MeshInstance3D and child != mesh_node:
					child.hide()
	var label := Label3D.new()
	label.text = display_name
	label.position.y = 2.1 if kind == "trade" else 1.15
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 26
	label.pixel_size = 0.012
	add_child(label)
	if resolved:
		_finish_visual()

func get_prompt_text() -> String:
	if resolved:
		return display_name + " (уже осмотрено)"
	match kind:
		"trade":
			return "[SPACE] Обмен: 2 детали из груза → " + EconomyManager.format_bundle(reward)
		"stash":
			return "[SPACE] Тайник: " + EconomyManager.format_bundle(reward) + " (шум)"
		"clue":
			return "[SPACE] Изучить след: " + display_name
	return "[SPACE] " + display_name

func interact(_actor: Node3D) -> void:
	if resolved or not ExpeditionManager.is_expedition_active:
		return
	if kind == "rest":
		ExpeditionManager.adjust_raid_sanity(3)
		EconomyManager.status_message.emit("Смена оставила сухую лежанку. Жильцы отряда восстановили 3 рассудка.")
	elif kind == "clue":
		if not BaseEventManager.collect_item("memory_box"):
			EconomyManager.status_message.emit("Нет свободного места для находки.")
			return
		EconomyManager.status_message.emit("Следы прежней бригады. Запись доставим в блок.")
	elif kind == "trade":
		if not ExpeditionManager.field_has_resources({"parts": 2}):
			EconomyManager.status_message.emit("Торговец просит две детали из вашего груза.")
			return
		if ExpeditionManager.carried_weight() - 2 + ExpeditionManager.cargo_weight(reward) > ExpeditionManager.cargo_capacity:
			EconomyManager.status_message.emit("Нет места для обмена.")
			return
		ExpeditionManager.spend_field_resources({"parts": 2})
		ExpeditionManager.collect_supplies(reward)
		ExpeditionManager.faction_relations[faction] = mini(100, int(ExpeditionManager.faction_relations.get(faction, 0)) + 5)
		ExpeditionManager.raid_trade_count += 1
		EconomyManager.status_message.emit("Обмен состоялся. Фракция запомнит отряд.")
	else:
		if not ExpeditionManager.collect_supplies(reward):
			EconomyManager.status_message.emit("Нет места для содержимого тайника.")
			return
		GameManager.emit_noise(global_position, 24.0)
		GameManager.emit_noise(global_position, 24.0)
		EconomyManager.status_message.emit("Тайник вскрыт. Шум разнесся по сектору.")
	resolved = true
	AudioManager.play_at("clue" if kind=="clue" else ("loot" if kind in ["stash","trade"] else "pickup"),global_position,-9.0,15.0)
	if memory.has("used"):
		memory.used[memory_key] = true
	_finish_visual()
	_notify_prompt_updated()

func _finish_visual() -> void:
	visible = false
	collision_layer = 0
