class_name FloorLayout
extends RefCounted

const WALL_HEIGHT: float = 3.6
const NAV_Y: float = 0.05
const NAV_INSET: float = 0.65
const HALL_RECT := Rect2(-6.0, -8.0, 12.0, 16.0)
const LEFT_CORRIDOR := Rect2(-24.0, -1.3, 18.0, 2.6)
const RIGHT_CORRIDOR_H := Rect2(6.0, -1.3, 16.0, 2.6)
const RIGHT_CORRIDOR_V := Rect2(14.5, 1.5, 3.5, 19.0)
const STAIR_RECT := Rect2(-1.4, 0.45, 2.8, 6.2)
const STAIR_SPAWN_POINT := Vector3(0.0, 0.3, 6.9)
const ELEVATOR_POS := Vector3(0.0, 0.0, -5.5)
const CLOSET_RECT := Rect2(-5.8, -7.8, 4.0, 3.6)

const APARTMENTS: Array[Dictionary] = [
	{"center": Vector2(-19.5, 6.25), "size": Vector2(9.0, 9.5), "door_dir": Vector2(0, -1), "split_axis": "x", "split_offset": -1.0},
	{"center": Vector2(-10.5, 6.25), "size": Vector2(9.0, 9.5), "door_dir": Vector2(0, -1), "split_axis": "x", "split_offset": -1.0},
	{"center": Vector2(-19.5, -6.25), "size": Vector2(9.0, 9.5), "door_dir": Vector2(0, 1), "split_axis": "x", "split_offset": -1.0},
	{"center": Vector2(-10.5, -6.25), "size": Vector2(9.0, 9.5), "door_dir": Vector2(0, 1), "split_axis": "x", "split_offset": -1.0},
	{"center": Vector2(10.0, -6.25), "size": Vector2(8.0, 9.5), "door_dir": Vector2(0, 1), "split_axis": "x", "split_offset": -0.5},
	{"center": Vector2(18.0, -6.25), "size": Vector2(8.0, 9.5), "door_dir": Vector2(0, 1), "split_axis": "x", "split_offset": -0.5},
	{"center": Vector2(11.25, 6.25), "size": Vector2(6.5, 9.5), "door_dir": Vector2(1, 0), "split_axis": "z", "split_offset": -0.5},
	{"center": Vector2(11.25, 15.75), "size": Vector2(6.5, 9.5), "door_dir": Vector2(1, 0), "split_axis": "z", "split_offset": -0.5},
	{"center": Vector2(21.25, 6.25), "size": Vector2(6.5, 9.5), "door_dir": Vector2(-1, 0), "split_axis": "z", "split_offset": -0.5},
	{"center": Vector2(21.25, 15.75), "size": Vector2(6.5, 9.5), "door_dir": Vector2(-1, 0), "split_axis": "z", "split_offset": -0.5},
]

static func get_floor_index_of(node: Node) -> int:
	var p: Node = node.get_parent()
	while p != null:
		if p is BuildingFloor:
			return (p as BuildingFloor).floor_index
		p = p.get_parent()
	return -1

static func get_floor_of(node: Node) -> BuildingFloor:
	var p: Node = node.get_parent()
	while p != null:
		if p is BuildingFloor:
			return p as BuildingFloor
		p = p.get_parent()
	return null

static func apartment_rooms(apt: Dictionary) -> Array[Rect2]:
	var center: Vector2 = apt["center"]
	var size: Vector2 = apt["size"]
	var rect := Rect2(center - size * 0.5, size)
	var axis: String = apt["split_axis"]
	var offset: float = apt["split_offset"]
	if axis == "x":
		var split_x: float = center.x + offset
		return [
			Rect2(rect.position.x, rect.position.y, split_x - rect.position.x, rect.size.y),
			Rect2(split_x, rect.position.y, rect.end.x - split_x, rect.size.y),
		]
	var split_z: float = center.y + offset
	return [
		Rect2(rect.position.x, rect.position.y, rect.size.x, split_z - rect.position.y),
		Rect2(rect.position.x, split_z, rect.size.x, rect.end.y - split_z),
	]

static func nav_regions() -> Array[Rect2]:
	var regions: Array[Rect2] = []
	var i: float = NAV_INSET
	regions.append(HALL_RECT.grow(-i))
	regions.append(LEFT_CORRIDOR.grow(-i))
	regions.append(RIGHT_CORRIDOR_H.grow(-i))
	regions.append(RIGHT_CORRIDOR_V.grow(-i))
	regions.append(Rect2(-6.85, -0.6, 1.7, 1.2))
	regions.append(Rect2(5.15, -0.6, 1.7, 1.2))
	regions.append(Rect2(15.15, 0.45, 2.2, 2.0))
	for apt: Dictionary in APARTMENTS:
		var center: Vector2 = apt["center"]
		var size: Vector2 = apt["size"]
		var door_dir: Vector2 = apt["door_dir"]
		for room: Rect2 in apartment_rooms(apt):
			regions.append(room.grow(-i))
		var edge: Vector2 = center + Vector2(door_dir.x * size.x * 0.5, door_dir.y * size.y * 0.5)
		# Проём должен входить в обе уменьшенные области, включая зазор до коридора.
		var bridge: float = i + 0.5
		if door_dir.x != 0.0:
			regions.append(Rect2(edge.x - bridge, edge.y + 0.10, 2.0 * bridge, 0.55))
		else:
			regions.append(Rect2(edge.x, edge.y - bridge, 0.55, 2.0 * bridge))
		var axis: String = apt["split_axis"]
		var offset: float = apt["split_offset"]
		if axis == "x":
			regions.append(Rect2(center.x + offset - 0.9, center.y - 0.35, 1.8, 0.7))
		else:
			regions.append(Rect2(center.x - 0.35, center.y + offset - 0.9, 0.7, 1.8))
	return regions
