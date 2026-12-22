class_name ExpeditionCluster
extends Node3D

const LOOT_SCRIPT_PATH := "res://scripts/interactables/loot_container.gd"
const TECH_PANEL_SCRIPT_PATH := "res://scripts/expedition/tech_panel.gd"
const ANOMALY_SCRIPT_PATH := "res://scripts/expedition/anomaly_zone.gd"
const EXIT_SCRIPT_PATH := "res://scripts/expedition/expedition_exit.gd"
const FLICKER_SCRIPT_PATH := "res://scripts/expedition/flicker_light.gd"
const WALL_HEIGHT: float = 2.6
const POCKET_DOOR: float = 2.0

var def: ExpeditionClusterDef
var links: Array[Dictionary] = []
var cluster_index: int = 0
var is_lit: bool = false

var _lights: Array[OmniLight3D] = []

func setup(d: ExpeditionClusterDef, idx: int, cluster_links: Array[Dictionary]) -> void:
	def = d
	cluster_index = idx
	links = cluster_links
	_build_floor()
	_build_perimeter()
	_build_content()

func set_lit(lit: bool) -> void:
	is_lit = lit
	for light: OmniLight3D in _lights:
		light.set_meta("lit_boost", 2.2 if lit else 1.0)
		if not lit:
			light.light_energy = float(light.get_meta("base_energy", light.light_energy))

func get_evac_position() -> Vector3:
	var point: Marker3D = get_node_or_null("EvacPoint") as Marker3D
	if point != null:
		return point.global_position
	return global_position + Vector3(0.0, 0.3, 0.0)

func _build_floor() -> void:
	var floor_mesh := CSGBox3D.new()
	floor_mesh.size = Vector3(def.size.x, 0.5, def.size.y)
	floor_mesh.position = Vector3(0.0, -0.25, 0.0)
	floor_mesh.use_collision = true
	add_child(floor_mesh)

func _linked(dir: Vector2i) -> bool:
	for link: Dictionary in links:
		if link["dir"] == dir:
			return true
	return false

func _build_perimeter() -> void:
	var half_x: float = def.size.x * 0.5
	var half_z: float = def.size.y * 0.5
	var pw: float = ExpeditionManager.config.passage_width
	_side_wall(Vector3(0.0, WALL_HEIGHT * 0.5, -half_z), def.size.x, true, _linked(Vector2i.UP), pw)
	_side_wall(Vector3(0.0, WALL_HEIGHT * 0.5, half_z), def.size.x, true, _linked(Vector2i.DOWN), pw)
	_side_wall(Vector3(half_x, WALL_HEIGHT * 0.5, 0.0), def.size.y, false, _linked(Vector2i.RIGHT), pw)
	_side_wall(Vector3(-half_x, WALL_HEIGHT * 0.5, 0.0), def.size.y, false, _linked(Vector2i.LEFT), pw)

func _side_wall(center: Vector3, length: float, along_x: bool, open: bool, pw: float) -> void:
	if open:
		var seg_len: float = (length - pw) * 0.5
		var offset: float = pw * 0.5 + seg_len * 0.5
		_wall_box(center + _axis(along_x) * -offset, seg_len, along_x, def.wall_material)
		_wall_box(center + _axis(along_x) * offset, seg_len, along_x, def.wall_material)
	else:
		_wall_box(center, length, along_x, def.wall_material)

func _axis(along_x: bool) -> Vector3:
	return Vector3(1.0, 0.0, 0.0) if along_x else Vector3(0.0, 0.0, 1.0)

func _wall_box(center: Vector3, length: float, along_x: bool, material_name: String) -> void:
	var wall := CSGBox3D.new()
	wall.size = Vector3(length, WALL_HEIGHT, 0.4) if along_x else Vector3(0.4, WALL_HEIGHT, length)
	wall.position = center
	wall.use_collision = true
	add_child(wall)
	WallMaterialLibrary.paint(wall, material_name)

func _build_content() -> void:
	match def.archetype:
		"entry":
			_build_entry()
		"section":
			_build_pockets(false)
		"tech":
			_build_pockets(true)
		"hangar":
			_build_hangar()
		"anomaly":
			_build_anomaly()
	_add_light(Vector3(0.0, 2.4, 0.0), 1.0, maxf(def.size.x, def.size.y) * 0.7, false)

func _build_entry() -> void:
	var half_z: float = def.size.y * 0.5
	var console := StaticBody3D.new()
	console.set_script(load(EXIT_SCRIPT_PATH))
	console.set("display_name", "Клеть лифта / люк эвакуации")
	console.position = Vector3(0.0, 0.0, -half_z + 1.2)
	add_child(console)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.4, 1.5, 1.4)
	shape.shape = box
	shape.position = Vector3(0.0, 0.75, 0.0)
	console.add_child(shape)
	var mesh := CSGBox3D.new()
	mesh.size = Vector3(1.4, 1.5, 1.4)
	mesh.position = Vector3(0.0, 0.75, 0.0)
	console.add_child(mesh)
	var point := Marker3D.new()
	point.name = "EvacPoint"
	point.position = Vector3(0.0, 0.3, -half_z + 2.6)
	add_child(point)

func _build_pockets(with_tech: bool) -> void:
	for pocket: Rect2 in def.pockets:
		var north: bool = pocket.position.y > 0.0
		var door_z: float = pocket.position.y if north else pocket.end.y
		var far_z: float = pocket.end.y if north else pocket.position.y
		var cx: float = pocket.get_center().x
		_wall_box(Vector3(cx, WALL_HEIGHT * 0.5, far_z), pocket.size.x, true, def.pocket_material)
		_wall_box(Vector3(pocket.position.x, WALL_HEIGHT * 0.5, pocket.get_center().y), pocket.size.y, false, def.pocket_material)
		_wall_box(Vector3(pocket.end.x, WALL_HEIGHT * 0.5, pocket.get_center().y), pocket.size.y, false, def.pocket_material)
		var seg_len: float = (pocket.size.x - POCKET_DOOR) * 0.5
		var offset: float = POCKET_DOOR * 0.5 + seg_len * 0.5
		_wall_box(Vector3(cx - offset, WALL_HEIGHT * 0.5, door_z), seg_len, true, def.pocket_material)
		_wall_box(Vector3(cx + offset, WALL_HEIGHT * 0.5, door_z), seg_len, true, def.pocket_material)
		var inner_z: float = pocket.get_center().y + (-1.0 if north else 1.0)
		var wardrobe := CSGBox3D.new()
		wardrobe.size = Vector3(2.2, 0.8, 1.1)
		wardrobe.position = Vector3(cx + 1.5, 0.4, inner_z)
		wardrobe.use_collision = true
		add_child(wardrobe)
		WallMaterialLibrary.paint(wardrobe, "wall_shared_concrete_panel")
		if with_tech:
			_add_tech_panel(Vector3(cx - 1.5, 0.0, inner_z))
		_add_loot(Vector3(cx - 1.5, 0.6, pocket.get_center().y), "Ящик квартиры", ExpeditionManager.config.loot_common)

func _build_hangar() -> void:
	var qx: float = def.size.x * 0.25
	var qz: float = def.size.y * 0.25
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var column := CSGBox3D.new()
			column.size = Vector3(0.8, WALL_HEIGHT, 0.8)
			column.position = Vector3(sx * qx, WALL_HEIGHT * 0.5, sz * qz)
			column.use_collision = true
			add_child(column)
			WallMaterialLibrary.paint(column, "wall_shared_concrete_panel")
	for sx: float in [-1.0, 1.0]:
		var rack := CSGBox3D.new()
		rack.size = Vector3(3.0, 1.8, 0.8)
		rack.position = Vector3(sx * def.size.x / 3.0, 0.9, 0.0)
		rack.use_collision = true
		add_child(rack)
		WallMaterialLibrary.paint(rack, "wall_shared_bulkhead_steel")
	_add_light(Vector3(-qx, 2.5, -qz), 1.6, 14.0, true)
	_add_light(Vector3(qx, 2.5, qz), 1.6, 14.0, true)
	var loot: Dictionary = ExpeditionManager.config.loot_rare.duplicate()
	for key: String in def.loot_bonus.keys():
		loot[key] = int(loot.get(key, 0)) + int(def.loot_bonus[key])
	_add_loot(Vector3(0.0, 0.6, def.size.y * 0.25), "Ценный контейнер", loot)

func _build_anomaly() -> void:
	for sx: float in [-1.0, 1.0]:
		var zone := Area3D.new()
		zone.set_script(load(ANOMALY_SCRIPT_PATH))
		zone.position = Vector3(sx * def.size.x * 0.25, 1.2, 0.0)
		add_child(zone)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(5.0, 2.4, 5.0)
		shape.shape = box
		zone.add_child(shape)
		var slab := CSGBox3D.new()
		slab.size = Vector3(5.0, 0.08, 5.0)
		slab.position = Vector3(sx * def.size.x * 0.25, 0.05, 0.0)
		add_child(slab)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.15, 0.6, 0.3, 0.35)
		mat.emission_enabled = true
		mat.emission = Color(0.1, 0.8, 0.35)
		mat.emission_energy_multiplier = 0.8
		mat.transparency = 1
		slab.material = mat
	var loot: Dictionary = ExpeditionManager.config.mold_loot.duplicate()
	for key: String in def.loot_bonus.keys():
		loot[key] = int(loot.get(key, 0)) + int(def.loot_bonus[key])
	_add_loot(Vector3(0.0, 0.6, def.size.y * 0.25), "Заражённый контейнер", loot)

func _add_tech_panel(pos: Vector3) -> void:
	var panel := StaticBody3D.new()
	panel.set_script(load(TECH_PANEL_SCRIPT_PATH))
	panel.set("display_name", "Аварийный щиток")
	panel.position = pos
	add_child(panel)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.4, 1.6, 0.6)
	shape.shape = box
	shape.position = Vector3(0.0, 0.8, 0.0)
	panel.add_child(shape)
	var mesh := CSGBox3D.new()
	mesh.size = Vector3(1.4, 1.6, 0.6)
	mesh.position = Vector3(0.0, 0.8, 0.0)
	panel.add_child(mesh)

func _add_loot(pos: Vector3, loot_name: String, items: Dictionary) -> void:
	var box_body := StaticBody3D.new()
	box_body.set_script(load(LOOT_SCRIPT_PATH))
	box_body.set("display_name", loot_name)
	box_body.set("loot_items", items.duplicate())
	box_body.position = pos
	add_child(box_body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 0.97, 2.0)
	shape.shape = box
	box_body.add_child(shape)
	var mesh := CSGBox3D.new()
	mesh.size = Vector3(1.2, 0.9, 1.2)
	box_body.add_child(mesh)

func _add_light(pos: Vector3, energy: float, light_range: float, flicker: bool) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_energy = energy
	light.omni_range = light_range
	light.set_meta("base_energy", energy)
	if flicker:
		light.set_script(load(FLICKER_SCRIPT_PATH))
	add_child(light)
	_lights.append(light)
