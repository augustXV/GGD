extends Control

func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("101917")
	add_child(bg)
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var v := VBoxContainer.new()
	center.add_child(v)
	v.add_theme_constant_override("separation",14)
	for line in [["Г И Г А Х Р У Щ     /     Л И Ч Н О Е   Д Е Л О",14],["БЛОК-УПРАВЛЕНИЕ",37],["Выберите роль для нового прохождения",17]]:
		var label := Label.new()
		label.text = line[0]
		label.add_theme_font_size_override("font_size",line[1])
		label.modulate = Color("dec596")
		v.add_child(label)
	for i in 2:
		var b := Button.new()
		b.name = "Liquidator" if i else "Warden"
		b.custom_minimum_size = Vector2(520,84)
		b.text = "02    ЛИКВИДАТОР\nУчастковый пост · призывники · наряды" if i else "01    УПРАВДОМ\nЖилой блок · жильцы · Квота"
		b.add_theme_font_size_override("font_size",18)
		for style in ["normal","hover","focus","pressed"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color("23332e" if style=="normal" else "37493e")
			box.border_width_left = 5
			box.border_color = Color("c39251" if i else "89a28e")
			b.add_theme_stylebox_override(style,box)
		b.pressed.connect(start.bind(i==1))
		v.add_child(b)
		if i==0: b.grab_focus()

func start(service: bool) -> void:
	if not visible: return
	hide()
	GameManager.liquidator = service
	Armory.reset()
	var main: Node = load("res://scenes/main_test.tscn").instantiate()
	if service:
		var manager := main.get_node("BuildingManager")
		var old := manager.get_node("Floor_Base")
		var post = load("res://scripts/building/liquidator_post.gd").new()
		post.building_config = old.building_config
		old.free()
		manager.add_child(post)
		main.get_node("WardenOverlay").free()
		var player := main.get_node("Player") as PlayerController
		player.resident_data = ResidentData.new()
		player.resident_data.is_warden = true
		player.resident_data.resident_name = "Командир"
		player.resident_data.role_title = "Участковый ликвидатор"
		player.position = Vector3(-2,0.4,0)
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	queue_free()
