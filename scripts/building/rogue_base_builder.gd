extends RefCounted

# Game-adapted typical Khrushchev sections: Gosstroy 1998, 1-464, 1-335, 1-447.
# https://files.stroyinf.ru/Data2/1/4294845/4294845934.pdf (pp. 11, 18, 21).
const SERIES: Array[Dictionary] = [
	{"code": "1-464", "service": 3.35, "living": 3.35, "bedroom": 3.15, "depth": 6.45, "kitchen": 2.55},
	{"code": "1-335", "service": 3.30, "living": 3.55, "bedroom": 3.10, "depth": 6.55, "kitchen": 2.45},
	{"code": "1-447", "service": 3.45, "living": 3.45, "bedroom": 3.20, "depth": 6.35, "kitchen": 2.50},
]
const WALL_H: float = 2.5
const WALL_T: float = 0.15
const DOOR: float = 1.45
const INSET: float = 0.38
const CORRIDOR: float = 3.4
const INNER_HALL: float = 1.75
const VESTIBULE: float = 3.2
const SURFACE := preload("res://scripts/building/base_surface.gd")
const GATE := preload("res://scripts/interactables/base_expansion_gate.gd")
const DRESSING := preload("res://scripts/building/room_dressing.gd")
var sight_rects: Array[Rect2] = []
var _regions: Array[Rect2] = []
var _rng := RandomNumberGenerator.new()
var _index: int = 0
var _floor: Node3D
var _mirror_width: float = 0.0
var _wall_texture: String = "wall_base_apartment_wallpaper"
var _wing_lengths: Dictionary = {}
var _outer_spans: Dictionary = {}
var _hidden_rows: Dictionary = {}

func build(floor_node: Node3D, seed_value: int) -> Array[Rect2]:
	_floor = floor_node
	_rng.seed = seed_value
	_hidden_rows[-1] = -1 if posmod(seed_value, 2) == 0 else 1
	_hidden_rows[1] = -1 if posmod(seed_value >> 1, 2) == 0 else 1
	_regions.append(Rect2(-1.35, -10.5, 6.9, 21.0))
	_regions.append(Rect2(-5.55, -3.75, 11.1, 7.4))
	_regions.append(Rect2(-5.35, -7.55, 3.1, 2.95))
	_regions.append(Rect2(-2.65, -6.4, 1.6, 0.8))
	_regions.append(Rect2(-5.25, 4.55, 3.0, 4.85))
	_regions.append(Rect2(-2.7, 6.45, 1.65, 0.8))
	_build_technical_bay()
	for side: int in [-1, 1]:
		_build_wing(side)
	return _regions

func _build_technical_bay() -> void:
	_box(_floor, Vector3(-5.65, WALL_H * 0.5, 7), Vector3(WALL_T, WALL_H, 5.8), "wall_shared_concrete_panel")
	_wall_h(_floor, -5.65, -1.85, 4.1, -1, DOOR, "wall_glass_block")
	_wall_h(_floor, -5.65, -1.85, 9.9, -1, DOOR, "wall_shared_concrete_panel")
	_wall_v(_floor, 4.1, 9.9, -1.85, 6.85, DOOR, "wall_shared_concrete_panel")
	var slot := ApartmentSlot.new()
	slot.name = "TechnicalServiceSlot"
	slot.is_technical_bay = true
	slot.display_name = "Щитовая секции"
	slot.facility_size = Vector2(3.8, 5.8)
	slot.position = Vector3(-3.75, 0, 7.0)
	_add_slot_shape(slot)
	_floor.add_child(slot)

func _build_wing(side: int) -> void:
	var length: float = 0.0
	var count: int = 1 if side < 0 else 2
	for i: int in range(count):
		if i > 0:
			_build_vestibule(side, length)
			length += VESTIBULE
		length += _build_pair(side, length)
	_wing_lengths[side] = length
	_add_gate(side, 1, side * (6.0 + length))

func _build_vestibule(side: int, length: float, through_flat: bool = false) -> void:
	var x0: float = 6.0 + length if side > 0 else -6.0 - length - VESTIBULE
	var rect := Rect2(x0, -3.0, VESTIBULE, 6.0)
	_floor_box(_floor, rect, "wall_base_hallway_teal")
	var details := preload("res://scripts/expedition/interior_parts.gd")
	var aging := RandomNumberGenerator.new()
	aging.seed = hash([side,length])
	details.scuff(_floor,Vector3(x0 + VESTIBULE * 0.5,0.025,0),aging,2)
	_regions.append(rect.grow(-INSET))
	if not through_flat:
		_regions.append(Rect2(x0 - 0.5, -1.0, VESTIBULE + 1.0, 2.0))
	for row: int in [-1, 1]:
		_wall_h(_floor, x0, x0 + VESTIBULE, row * 3.0, -1, DOOR, "wall_base_hallway_teal")
		for edge in [x0, x0 + VESTIBULE]:
			if through_flat and is_equal_approx(edge, side * (6.0 + length)):
				continue
			_wall_v(_floor, minf(row * 3.0, row * CORRIDOR * 0.5), maxf(row * 3.0, row * CORRIDOR * 0.5), edge, -1, DOOR, "wall_base_hallway_teal")
	details.mailboxes(_floor, Vector3(x0 + VESTIBULE * 0.5,1.46,2.79),_index)
	DRESSING.wall_prop(_floor,Vector3(x0+VESTIBULE*0.5,2.02,-2.91),Vector3.BACK,"bunker_fusebox",Vector3(0.36,0.46,0.14))
	details.plaque(_floor,Vector3(x0+VESTIBULE*0.5,1.32,-2.91),Vector3.BACK,"СИРЕНА: ЗАКРОЙ ГЕРМОДВЕРЬ",2.35)
	_fixture(_floor, Vector3(x0 + VESTIBULE * 0.5, 0.26, -float(_hidden_rows.get(side, 1)) * 2.65 if through_flat else 2.65), Vector3(1.7, 0.52, 0.45), Color(0.48, 0.34, 0.22), "custom_bench")
	_add_light(_floor, Vector3(x0 + VESTIBULE * 0.5, 2.25, 0.0), 7.5, 1.2)

func _build_pair(side: int, length: float, slots: Array[ApartmentSlot] = [], hidden_exit: bool = false) -> float:
	var lengths: Array[float] = []
	for row: int in [-1, 1]:
		var profile: Dictionary = SERIES[_rng.randi_range(0, SERIES.size() - 1)]
		var rooms: int = 2 if _rng.randf() < 0.62 else 3
		if _index < 2:
			rooms = 3
		if hidden_exit:
			# Both flats end flush with the vestibule behind the hidden door.
			profile = SERIES[0]
			rooms = 2
		var width: float = float(profile.service) + float(profile.living) + float(rooms - 1) * float(profile.bedroom)
		var x0: float = 6.0 + length if side > 0 else -6.0 - length - width
		var origin := Vector3(x0 if row > 0 else x0 + width, 0.0, row * CORRIDOR * 0.5)
		slots.append(_build_apartment(origin, row, profile, rooms, width, hidden_exit and row == int(_hidden_rows.get(side, 1)), side))
		lengths.append(width)
	var extra: float = maxf(lengths[0], lengths[1])
	var corridor := Rect2(6.0 + length if side > 0 else -6.0 - length - extra, -CORRIDOR * 0.5, extra, CORRIDOR)
	_floor_box(_floor, corridor, "wall_base_hallway_teal")
	_regions.append(corridor.grow(-INSET))
	var seam := side * (6.0 + length)
	_regions.append(Rect2(seam - 0.85, -1.0, 1.7, 2.0))
	for idx: int in range(2):
		if extra - lengths[idx] > 0.1:
			var row: int = -1 if idx == 0 else 1
			var x: float = 6.0 + length + lengths[idx] if side > 0 else -6.0 - length - extra
			_box(_floor, Vector3(x + (extra - lengths[idx]) * 0.5, WALL_H * 0.5, row * CORRIDOR * 0.5), Vector3(extra - lengths[idx], WALL_H, WALL_T), "wall_shared_concrete_panel")
	_add_light(_floor, Vector3(side * (6.0 + length + extra * 0.5), 2.2, 0.0), extra * 0.75, 1.15)
	return extra

func _add_gate(side: int, stage: int, x: float) -> void:
	var gate = GATE.new()
	gate.side = side
	gate.stage = stage
	gate.target_floor = _floor
	gate.corridor_width = CORRIDOR if stage == 1 else 1.25
	gate.position = Vector3(x, 0, 0 if stage == 1 else float(_hidden_rows.get(side, 1)) * 2.575)
	_floor.add_child(gate)

func expand(side: int, stage: int) -> Array[ApartmentSlot]:
	var slots: Array[ApartmentSlot] = []
	var previous: float = float(_wing_lengths.get(side, 0.0))
	if previous <= 0.0:
		return slots
	_build_vestibule(side, previous, stage == 2)
	if stage == 2:
		var seam := side * (6.0 + previous)
		_regions.append(Rect2(seam - 0.85, 2.3 if int(_hidden_rows.get(side, 1)) > 0 else -2.75, 1.7, 0.45))
	previous += VESTIBULE
	_wing_lengths[side] = previous + _build_pair(side, previous, slots, stage == 1)
	var end_x: float = side * (6.0 + float(_wing_lengths[side]))
	if stage < 2:
		_add_gate(side, stage + 1, end_x)
	_box(_floor, Vector3(end_x, WALL_H * 0.5, 0), Vector3(WALL_T, WALL_H, CORRIDOR), "wall_shared_concrete_panel")
	return slots

func get_regions() -> Array[Rect2]:
	return _regions

func _build_apartment(origin: Vector3, row: int, profile: Dictionary, rooms: int, width: float, hidden_exit: bool, side: int) -> ApartmentSlot:
	var module := Node3D.new()
	module.name = "ApartmentModule_%02d" % _index
	module.position = origin
	module.rotation.y = 0.0 if row > 0 else PI
	_floor.add_child(module)
	var decoration := DRESSING.rng_for(_rng.seed,module.name)
	var d: float = profile.depth
	var s: float = profile.service
	var living: float = profile.living
	var bed: float = profile.bedroom
	var kitchen_start: float = d - float(profile.kitchen)
	var bath: float = 1.55
	var entry: float = (bath + s) * 0.5
	var variant: int = _rng.randi_range(0, 1)
	var spans: Array[float] = [living, bed]
	if rooms == 3:
		spans.append(bed)
	var bedroom_index: int = 0 if variant == 0 else rooms - 1
	_mirror_width = width if _rng.randi_range(0, 1) == 1 else 0.0
	if hidden_exit:
		_mirror_width = width if side * row < 0 else 0.0
	_wall_texture = "wall_base_apartment_wallpaper_1" if _rng.randi_range(0, 1) == 1 else "wall_base_apartment_wallpaper"
	_floor_box(module, Rect2(0, 0, width, d), "wall_base_apartment_wallpaper")
	_wall_h(module, 0, width, 0, entry, DOOR, "wall_base_hallway_teal")
	_wall_h(module, 0, width, d, -1, DOOR, "wall_shared_concrete_panel")
	_outer_wall(module, d, 0)
	if hidden_exit:
		_wall_v(module, 0.075, d - 0.075, width, 0.875, 1.25, "wall_shared_concrete_panel")
	else:
		_outer_wall(module, d, width)
	_wall_v(module, 0, 2.3, bath, 1.15, 1.1, "wall_base_medbay_mint")
	_wall_h(module, 0, bath, 2.3, -1, DOOR, "wall_base_medbay_mint")
	_wall_h(module, 0, s, kitchen_start, entry, DOOR, "wall_base_mushroom_tile")
	_wall_v(module, 0, d, s, INNER_HALL * 0.5, DOOR)
	_add_room(module, origin, row, Rect2(0, 0, bath, 2.3), "wall_base_medbay_mint")
	_add_room(module, origin, row, Rect2(bath, 0, s - bath, 2.3), "wall_base_hallway_teal")
	_add_room(module, origin, row, Rect2(0, 2.3, s, kitchen_start - 2.3), "wall_base_hallway_teal")
	_add_room(module, origin, row, Rect2(0, kitchen_start, s, d - kitchen_start), "wall_base_mushroom_tile")
	_add_room(module, origin, row, Rect2(s, 0, width - s, INNER_HALL), "wall_base_hallway_teal")
	_add_nav(origin, row, Rect2(entry - 0.27, -INSET - 0.15, 0.54, INSET * 2.0 + 0.25))
	_add_nav(origin, row, Rect2(bath - INSET - 0.12, 0.91, INSET * 2.0 + 0.24, 0.48))
	_add_nav(origin, row, Rect2(entry - 0.25, 2.3 - INSET - 0.14, 0.5, INSET * 2.0 + 0.28))
	_add_nav(origin, row, Rect2(entry - 0.27, kitchen_start - INSET - 0.12, 0.54, INSET * 2.0 + 0.24))
	_add_nav(origin, row, Rect2(s - INSET - 0.12, INNER_HALL * 0.5 - 0.27, INSET * 2.0 + 0.24, 0.54))
	var primary: ApartmentSlot = null
	var home := Vector3.ZERO
	var x: float = s
	var convertible_index: int = 0
	for idx: int in range(rooms):
		var span: float = spans[idx]
		var center: float = x + span * 0.5
		_wall_h(module, x, x + span, INNER_HALL, center, DOOR)
		if idx > 0:
			_wall_v(module, INNER_HALL, d, x)
		_add_room(module, origin, row, Rect2(x, INNER_HALL, span, d - INNER_HALL), "wall_base_apartment_wallpaper")
		_add_nav(origin, row, Rect2(center - 0.27, INNER_HALL - INSET - 0.12, 0.54, INSET * 2.0 + 0.24))
		if idx == bedroom_index:
			home = Vector3(_mx(center), 0.1, INNER_HALL + (d - INNER_HALL) * 0.60)
			_fixture(module, Vector3(x + 0.62, 0.41, d - 1.20), Vector3(1.05, 0.82, 2.0), Color(0.41, 0.29, 0.18), "bunker_cot")
			_fixture(module, Vector3(x + span - 0.42, 0.95, d - 0.35), Vector3(0.67, 1.9, 0.45), Color(0.38, 0.27, 0.17), "retro_closet")
			DRESSING.prop(module,"retro_pillow",Vector3(_mx(x+0.62),0.89,d-0.49),Vector3(0.74,0.14,0.42))
			preload("res://scripts/expedition/interior_parts.gd").part(module,Vector3(_mx(x+0.62),0.86,d-1.47),Vector3(1.02,0.08,1.28),Color("596b68") if variant else Color("905e4a"))
			DRESSING.wall_prop(module,Vector3(_mx(center),1.93,d-0.09),Vector3.FORWARD,"bunker_clock",Vector3(0.33,0.33,0.09))
		else:
			var slot := ApartmentSlot.new()
			slot.name = "Slot%d_%d" % [_index, convertible_index + 1]
			slot.apartment_index = _index
			slot.room_index = convertible_index
			slot.layout_series = str(profile.code)
			slot.layout_variant = "%s — %s" % [profile.code, "спальня у кухни" if variant == 0 else "спальня в глубине"]
			slot.layout_rooms = rooms
			slot.layout_area = width * d
			slot.facility_size = Vector2(span, d - INNER_HALL)
			slot.display_name = "Квартира %d · комната %d (%s, %d-комн.)" % [_index + 1, convertible_index + 1, profile.code, rooms]
			slot.position = Vector3(_mx(center), 0, (d + INNER_HALL) * 0.5)
			_add_slot_shape(slot)
			module.add_child(slot)
			# Removable scenery leaves the whole floor available to the player.
			var unpacked := Node3D.new()
			unpacked.name = "Unpacked"
			unpacked.position = Vector3((span/2-0.67)*(-1 if idx%2 else 1),0.016,slot.facility_size.y/2-0.56)
			slot.add_child(unpacked)
			DRESSING.prop(unpacked,"bunker_footlocker",Vector3(0,0.27,0),Vector3(0.97,0.54,0.65))
			if decoration.randf()<0.5:
				DRESSING.prop(unpacked,"retro_radio",Vector3(0,0.71,0),Vector3(0.54,0.34,0.29),0.0 if row>0 else PI)
			else:
				DRESSING.prop(unpacked,"bunker_papers",Vector3(0,0.56,0),Vector3(0.48,0.04,0.32),-0.21)
			DRESSING.wall_prop(module,Vector3(_mx(center),1.96,d-0.09),Vector3.FORWARD,"bunker_vent",Vector3(0.52,0.34,0.08))
			if primary == null:
				primary = slot
			convertible_index += 1
		_add_light(module, Vector3(_mx(center), 2.2, (d + INNER_HALL) * 0.5), 5.2, 0.8)
		x += span
	primary.home_local = primary.to_local(module.to_global(home))
	primary.has_fixed_home = true
	primary.set_meta("hidden_exit", hidden_exit)
	module.set_meta("fixed_bedroom", module.to_global(home))
	module.set_meta("fixed_service", ["kitchen", "bathroom", "entrance"])
	module.set_meta("template_id", "%s_%d_%d" % [profile.code, rooms, variant])
	_fixture(module, Vector3(bath * 0.5, 0.30, 0.73), Vector3(1.05, 0.60, 1.30), Color(0.68, 0.7, 0.63), "custom_bathtub")
	_fixture(module, Vector3(s * 0.5, 0.46, d - 0.39), Vector3(s - 0.35, 0.92, 0.65), Color(0.34, 0.41, 0.35), "custom_counter")
	_fixture(module, Vector3(s - 0.43, 0.86, d - 1.18), Vector3(0.60, 1.72, 0.58), Color(0.72, 0.73, 0.68), "retro_fridge")
	DRESSING.kitchen(module,Vector3(_mx(s*0.5)-0.2,0.925,d-0.39),decoration)
	DRESSING.wall_prop(module,Vector3(_mx(0.77),2.08,0.09),Vector3.BACK,"bunker_vent",Vector3(0.44,0.30,0.08))
	DRESSING.wall_prop(module,Vector3(_mx(0.78),1.85,d-0.09),Vector3.FORWARD,"retro_kitchen_shelf",Vector3(0.65,0.44,0.22))
	_add_light(module, Vector3(_mx(s * 0.6), 2.15, d * 0.48), 5.0, 0.58)
	_index += 1
	_mirror_width = 0.0
	return primary

func _add_slot_shape(slot: ApartmentSlot) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.6, 1.2, 0.4)
	shape.shape = box
	shape.position.y = 0.6
	slot.add_child(shape)

func _add_light(parent: Node3D, pos: Vector3, range_value: float, energy: float) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.omni_range = range_value
	light.light_energy = energy
	parent.add_child(light)

func _mx(x: float) -> float:
	return _mirror_width - x if _mirror_width > 0.0 else x

func _fixture(parent: Node3D, pos: Vector3, size: Vector3, color: Color, key: String) -> void:
	var prop := preload("res://scripts/visual/prop_visual.gd")
	var center := Vector3(_mx(pos.x),pos.y,pos.z)
	var front := Vector3.ZERO
	if key in ["custom_counter","retro_closet"]:
		front = Vector3.FORWARD
	elif key=="retro_fridge":
		front = Vector3.RIGHT if _mirror_width>0 else Vector3.LEFT
	var mounted := prop.mount(parent,key,center,size) if front==Vector3.ZERO else prop.facing(parent,key,center,size,front)
	if mounted!=null:
		return
	var visual := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	visual.mesh = mesh
	visual.position = Vector3(_mx(pos.x), pos.y, pos.z)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	visual.material_override = mat
	parent.add_child(visual)

func _add_room(parent: Node3D, origin: Vector3, row: int, rect: Rect2, mat_name: String) -> void:
	var corner := Vector2(_mirror_width-rect.end.x if _mirror_width>0 else rect.position.x,rect.position.y)
	sight_rects.append(Rect2(Vector2(origin.x,origin.z)+corner*row,rect.size*row).abs())
	var inset := rect.grow(-INSET)
	if inset.size.x > 0.1 and inset.size.y > 0.1:
		_add_nav(origin, row, inset)
	var tile := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(rect.size.x - 0.03, 0.02, rect.size.y - 0.03)
	tile.mesh = mesh
	tile.position = Vector3(_mx(rect.get_center().x), 0.005, rect.get_center().y)
	var kind: String = "bath" if mat_name == "wall_base_medbay_mint" else ("kitchen" if mat_name == "wall_base_mushroom_tile" else ("hall" if mat_name == "wall_base_hallway_teal" else "parquet"))
	var finish := kind
	if kind == "parquet":
		finish = ["parquet", "parquet", "boards", "living"][posmod(hash([_rng.seed, origin, rect.position]),4)]
	tile.material_override = SURFACE.floor_material(finish)
	tile.set_meta("audio_surface",kind)
	tile.add_to_group("audio_floor_tiles")
	parent.add_child(tile)

func _add_nav(origin: Vector3, row: int, rect: Rect2) -> void:
	if _mirror_width > 0.0:
		rect.position.x = _mirror_width - rect.end.x
	var pos := Vector2(origin.x, origin.z) + rect.position * row
	if row < 0:
		pos -= rect.size
	_regions.append(Rect2(pos, rect.size))

func _floor_box(parent: Node3D, rect: Rect2, material: String) -> void:
	_box(parent, Vector3(rect.get_center().x, -0.2, rect.get_center().y), Vector3(rect.size.x, 0.4, rect.size.y), material)

func _outer_wall(parent: Node3D, depth: float, x: float) -> void:
	# Adjacent apartments share one physical wall, even with unequal depths.
	var point: Vector3 = _floor.to_local(parent.to_global(Vector3(_mx(x), 0, 0)))
	if is_equal_approx(absf(point.x), 6.0):
		return # The original hall already has this wall.
	var key := Vector2i(roundi(point.x * 100), roundi(point.z * 100))
	var previous: float = float(_outer_spans.get(key, WALL_T * 0.5))
	if depth - WALL_T * 0.5 > previous:
		_wall_v(parent, previous, depth - WALL_T * 0.5, x, -1, DOOR, "wall_shared_concrete_panel")
		_outer_spans[key] = depth - WALL_T * 0.5

func _wall_h(parent: Node3D, x0: float, x1: float, z: float, door: float = -1.0, gap: float = DOOR, mat_name: String = "") -> void:
	if door >= 0:
		_wall_h(parent, x0, door - gap * 0.5, z, -1, gap, mat_name)
		_wall_h(parent, door + gap * 0.5, x1, z, -1, gap, mat_name)
		return
	if x1 - x0 > 0.01:
		_box(parent, Vector3((x0 + x1) * 0.5, WALL_H * 0.5, z), Vector3(x1 - x0, WALL_H, WALL_T), _wall_texture if mat_name.is_empty() else mat_name)

func _wall_v(parent: Node3D, z0: float, z1: float, x: float, door: float = -1.0, gap: float = DOOR, mat_name: String = "") -> void:
	if door >= 0:
		_wall_v(parent, z0, door - gap * 0.5, x, -1, gap, mat_name)
		_wall_v(parent, door + gap * 0.5, z1, x, -1, gap, mat_name)
		return
	if z1 - z0 > 0.01:
		_box(parent, Vector3(x, WALL_H * 0.5, (z0 + z1) * 0.5), Vector3(WALL_T, WALL_H, z1 - z0), _wall_texture if mat_name.is_empty() else mat_name)

func _box(parent: Node3D, pos: Vector3, size: Vector3, mat_name: String) -> void:
	var body := StaticBody3D.new()
	body.position = Vector3(_mx(pos.x), pos.y, pos.z)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var visual: MeshInstance3D
	if size.y >= 0.45:
		visual = SURFACE.wall_visual(size, mat_name, true)
	else:
		visual = MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = size
		visual.mesh = mesh
		visual.material_override = SURFACE.floor_material("hall")
	body.add_child(visual)
	parent.add_child(body)
