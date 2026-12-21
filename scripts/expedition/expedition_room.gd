class_name ExpeditionRoom
extends Node3D

@export var room_type: String = "EMPTY"
@export var room_size: float = 12.0
@export var doorway_width: float = 3.0
@export var wall_height: float = 2.6

var cell: Vector2i = Vector2i.ZERO
var is_lit: bool = false

func setup(room_cell: Vector2i, type_name: String, config: ExpeditionConfig) -> void:
	cell = room_cell
	room_type = type_name
	room_size = config.room_size
	doorway_width = config.doorway_width
	wall_height = config.wall_height
	_build_geometry()

func set_open_sides(north: bool, south: bool, west: bool, east: bool) -> void:
	_set_wall_open("North", north)
	_set_wall_open("South", south)
	_set_wall_open("West", west)
	_set_wall_open("East", east)

func get_enemy_spawn_positions() -> Array[Vector3]:
	var points: Array[Vector3] = []
	var half: float = room_size * 0.5 - 1.5
	points.append(global_position + Vector3(-half, 0.2, -half))
	points.append(global_position + Vector3(half, 0.2, half))
	return points

func get_loot_position() -> Vector3:
	return global_position + Vector3(room_size * 0.25, 0.6, -room_size * 0.25)

func _set_wall_open(wall_name: String, is_open: bool) -> void:
	var wall: Node3D = get_node_or_null("Walls/" + wall_name) as Node3D
	if wall == null:
		return
	var left: CSGBox3D = wall.get_node("Left") as CSGBox3D
	var right: CSGBox3D = wall.get_node("Right") as CSGBox3D
	var plug: CSGBox3D = wall.get_node("Plug") as CSGBox3D
	var half: float = room_size * 0.5
	var seg_len: float = (room_size - doorway_width) * 0.5
	var seg_center: float = doorway_width * 0.5 + seg_len * 0.5
	var thickness: float = 0.4
	if wall_name == "North" or wall_name == "South":
		var z: float = -half if wall_name == "North" else half
		left.size = Vector3(seg_len, wall_height, thickness)
		left.position = Vector3(-seg_center, wall_height * 0.5, z)
		right.size = Vector3(seg_len, wall_height, thickness)
		right.position = Vector3(seg_center, wall_height * 0.5, z)
		plug.size = Vector3(doorway_width, wall_height, thickness)
		plug.position = Vector3(0.0, wall_height * 0.5, z)
	else:
		var x: float = -half if wall_name == "West" else half
		left.size = Vector3(thickness, wall_height, seg_len)
		left.position = Vector3(x, wall_height * 0.5, -seg_center)
		right.size = Vector3(thickness, wall_height, seg_len)
		right.position = Vector3(x, wall_height * 0.5, seg_center)
		plug.size = Vector3(thickness, wall_height, doorway_width)
		plug.position = Vector3(x, wall_height * 0.5, 0.0)
	plug.visible = not is_open
	plug.use_collision = not is_open

func _build_geometry() -> void:
	var floor_mesh: CSGBox3D = get_node("Floor") as CSGBox3D
	floor_mesh.size = Vector3(room_size, 0.5, room_size)
	floor_mesh.position = Vector3(0.0, -0.25, 0.0)
	set_open_sides(false, false, false, false)
