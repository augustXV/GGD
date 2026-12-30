extends Node

const ITEMS := preload("res://scripts/expedition/household_item.gd")
var preview: Node3D
var index := 0
var tint := StandardMaterial3D.new()

func _ready() -> void:
	add_to_group("home_furnishing")
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	GameManager.day_started.connect(_comfort)

func _room() -> ApartmentSlot:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if not player or ExpeditionManager.is_expedition_active:
		return null
	for slot: ApartmentSlot in get_tree().get_nodes_in_group("convertible_rooms"):
		var p := slot.to_local(player.global_position)
		if absf(p.y) < 1.5 and absf(p.x) < slot.facility_size.x/2 and absf(p.z) < slot.facility_size.y/2 and slot.room_is_safe() and slot.built_type in ["","occupied"]:
			return slot
	return null

func _process(_delta: float) -> void:
	if is_instance_valid(preview) and _room() != preview.get_parent():
		_cancel()

func _cancel() -> void:
	if is_instance_valid(preview):
		var slot := preview.get_parent() as ApartmentSlot
		if slot:
			slot.refresh_dressing()
		preview.queue_free()
	preview = null

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or ExpeditionManager.is_expedition_active:
		return
	var key := (event as InputEventKey).physical_keycode
	if not is_instance_valid(preview) and key not in [KEY_J,KEY_U,KEY_H,KEY_Y]:
		return
	var slot := _room()
	if not slot:
		if key == KEY_J:
			EconomyManager.status_message.emit("Войдите в свободную комнату квартиры")
		return
	if is_instance_valid(preview) and preview.get_parent() != slot:
		_cancel()
	var stock := ExpeditionManager.furniture_stock
	match key:
		KEY_U, KEY_H, KEY_Y:
			_cancel()
			_manage(slot,key)
		KEY_J, KEY_K:
			if stock.is_empty():
				EconomyManager.status_message.emit("Нет привезённой мебели")
				return
			index = (index + (1 if is_instance_valid(preview) else 0)) % stock.size()
			_cancel()
			preview = Node3D.new()
			slot.add_child(preview)
			if slot.has_node("Unpacked"):
				slot.get_node("Unpacked").hide()
			ITEMS.draw(preview,stock[index])
			for part: MeshInstance3D in preview.find_children("*", "MeshInstance3D", true, false):
				part.material_override = tint
			preview.position.z = snappedf(slot.facility_size.y/2 - 0.75,0.2)
		KEY_ESCAPE:
			AudioManager.play_sfx("ui_cancel",-9.0)
			_cancel()
		KEY_R: preview.rotate_y(PI/2)
		KEY_LEFT: preview.position.x -= 0.2
		KEY_RIGHT: preview.position.x += 0.2
		KEY_UP: preview.position.z -= 0.2
		KEY_DOWN: preview.position.z += 0.2
		KEY_ENTER:
			if _valid(slot):
				var data: Dictionary = stock.pop_at(index)
				var placed := Node3D.new()
				slot.add_child(placed)
				placed.transform = preview.transform
				placed.set_meta("furnishing",data)
				placed.add_to_group("home_items")
				ITEMS.draw(placed,data)
				AudioManager.play_at("pickup",placed.global_position,-8.0,16.0)
				AudioManager.play_sfx("ui_confirm",-9.0)
				_cancel()
				EconomyManager.status_message.emit("[U] Убрать   [H] Починить за деталь   [Y] Подарить жильцу")
		_: return
	get_viewport().set_input_as_handled()
	if is_instance_valid(preview):
		tint.albedo_color = Color(0.3,1,0.5,0.6) if _valid(slot) else Color(1,0.2,0.1,0.6)
		var data := stock[index]
		EconomyManager.status_message.emit("%s · %s · [J] След.  [R] Повернуть  [←↑↓→] Сдвиг  [Enter] Поставить  [Esc] Отмена" % [ITEMS.LABELS[data.kind],data.source])

func _bounds(item: Node3D, data: Dictionary) -> Rect2:
	var dim: Vector3 = (item.basis * ITEMS.SIZES[data.kind]).abs()
	var size := Vector2(dim.x,dim.z)
	return Rect2(Vector2(item.position.x,item.position.z)-size/2,size).grow(0.08)

func _valid(slot: ApartmentSlot) -> bool:
	var box := _bounds(preview,ExpeditionManager.furniture_stock[index])
	if not Rect2(-slot.facility_size/2,slot.facility_size).encloses(box) or box.intersects(Rect2(-0.62,-slot.facility_size.y/2,1.24,slot.facility_size.y/2+0.35)):
		return false
	for item in slot.get_children():
		if item.has_meta("furnishing") and box.intersects(_bounds(item,item.get_meta("furnishing"))):
			return false
	return true

func _tenants(slot: ApartmentSlot) -> Array[ResidentController]:
	var result: Array[ResidentController] = []
	var bed: Vector3 = slot.get_parent().get_meta("fixed_bedroom",Vector3.INF)
	for person: ResidentController in get_tree().get_nodes_in_group("residents"):
		if person.data and person.home_position.distance_to(bed) < 1.8:
			result.append(person)
	return result

func _manage(slot: ApartmentSlot, key: Key) -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	var nearest: Node3D
	for item in slot.get_children():
		if item.has_meta("furnishing") and (not nearest or player.global_position.distance_to(item.global_position) < player.global_position.distance_to(nearest.global_position)):
			nearest = item
	if not nearest:
		return
	var data: Dictionary = nearest.get_meta("furnishing")
	match key:
		KEY_U:
			ExpeditionManager.furniture_stock.append(data)
			slot.remove_child(nearest)
			slot.refresh_dressing()
			nearest.queue_free()
			EconomyManager.status_message.emit("Убрано на склад · [J] Расставить")
		KEY_H:
			if data.wear > 1 and EconomyManager.try_spend({"parts":1}):
				data.wear -= 1
				EconomyManager.status_message.emit("Износ %d/4" % data.wear)
			else:
				EconomyManager.status_message.emit("Ремонт не нужен или нет деталей")
		KEY_Y:
			var tenants := _tenants(slot)
			if tenants.is_empty() or data.has("recipient"):
				EconomyManager.status_message.emit("Нет жильца или вещь уже подарена")
				return
			var person := tenants[0]
			data.recipient = person.data.resident_name
			person.apply_social_deltas(0,5,0)
			EconomyManager.status_message.emit("Подарок получил " + data.recipient)

func _comfort(_day: int) -> void:
	var helped := {}
	for item in get_tree().get_nodes_in_group("home_items"):
		var slot := item.get_parent() as ApartmentSlot
		var data: Dictionary = item.get_meta("furnishing")
		if not slot.room_is_safe() or data.wear == 4:
			continue
		if data.kind in ["radio","fridge"] and slot.get_floor().is_system_failed("power"):
			continue
		for person in _tenants(slot):
			if person not in helped:
				person.apply_social_deltas(0,1,0)
				helped[person] = true

