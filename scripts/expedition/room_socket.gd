class_name RoomSocket
extends Marker3D

## Маркер точки стыковки на периметре модульной комнаты (клетка 42.0 x 42.0 м).
## Ось -Z маркера направлена наружу из комнаты.

enum SocketType {
	MAIN_DOOR, ## Обычный дверной проём (3.6 м)
	BREACH,    ## Пролом в бетонной стене между смежными квартирами (5.2 м)
	VENT_DUCT, ## Узкий технический лаз / тамбур для скрытного обхода
	ARCH,      ## Широкая открытая арка в атриум или галерею (10.0 м)
}

@export var socket_type: SocketType = SocketType.MAIN_DOOR
## Узел стены-заглушки (CSGBox3D / StaticBody3D), перекрывающий проём без стыковки
@export var wall_plug_node: Node3D

var is_connected: bool = false
var connected_to: RoomSocket = null

func get_outward_direction() -> Vector3:
	return -global_transform.basis.z.normalized()

func set_connected(other: RoomSocket) -> void:
	is_connected = true
	connected_to = other
	_set_plug_active(false)

func seal_socket() -> void:
	is_connected = false
	connected_to = null
	_set_plug_active(true)

func _set_plug_active(active: bool) -> void:
	if wall_plug_node == null:
		return
	wall_plug_node.visible = active
	wall_plug_node.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	if wall_plug_node is CSGShape3D:
		(wall_plug_node as CSGShape3D).use_collision = active
	for child: Node in wall_plug_node.find_children("*", "CollisionShape3D", true, false):
		var col: CollisionShape3D = child as CollisionShape3D
		if col != null:
			col.set_deferred("disabled", not active)
	for child: Node in wall_plug_node.find_children("*", "CSGShape3D", true, false):
		var csg: CSGShape3D = child as CSGShape3D
		if csg != null:
			csg.use_collision = active
