extends InteractableBase
var site := ""
var mode := ""

func _ready() -> void:
	add_to_group("interactables")
	add_to_group("district_posts")
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.8, 1.3, 0.8)
	shape.shape = box
	shape.position.y = 0.65
	add_child(shape)
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = box.size
	visual.mesh = mesh
	visual.position = shape.position
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("4f8293") if mode == "inspect" else Color("ca8738")
	visual.material_override = material
	add_child(visual)
	if preload("res://scripts/visual/prop_visual.gd").mount(self, "custom_console", shape.position, box.size) != null:
		visual.hide()
	var label := Label3D.new()
	label.text = GameManager.district.site_title(site) + "\n" + {"inspect": "Манометр", "isolate": "Отсечной привод", "repair": "Ремонтный пост"}[mode]
	label.position.y = 1.9
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 26
	label.pixel_size = 0.008
	label.visibility_range_end = 12
	add_child(label)

func get_prompt_text() -> String:
	var node: Dictionary = GameManager.district.sites.get(site, {})
	if node.is_empty():
		return ""
	match mode:
		"inspect": return "[SPACE] Проверить " + GameManager.district.site_title(site)
		"isolate": return "[SPACE] " + ("Подключить ветку" if node.isolated else "Изолировать ветку")
		"repair":
			if not node.fault: return "Узел исправен"
			if not node.isolated: return "Сначала изолируй ветку"
			return "[SPACE] Ремонт: 2 детали из груза (специалист — 1)"
	return ""

func interact(actor: Node3D) -> void:
	var network = GameManager.district
	match mode:
		"inspect":
			var source: String = network.source_fault(site)
			if source.is_empty():
				EconomyManager.status_message.emit("Приборы в норме.")
			else:
				var floor_number: String = network.discover(source)
				EconomyManager.status_message.emit("Источник: %s, этаж №%s." % [network.site_title(source), floor_number])
		"isolate": network.toggle_isolation(site)
		"repair":
			if not network.repair_site(site, actor):
				EconomyManager.status_message.emit("Нужны изоляция, неисправность и детали в грузе.")
	if not network.last_report.is_empty():
		EconomyManager.status_message.emit(network.last_report)
	_notify_prompt_updated()
