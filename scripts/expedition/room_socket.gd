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

func _ready() -> void:
	if wall_plug_node == null:
		wall_plug_node = get_node_or_null("Plug") as Node3D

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
		wall_plug_node = get_node_or_null("Plug") as Node3D
	if wall_plug_node == null:
		return
	if not active:
		# В Jolt Physics у CSGBox3D гарантированно убираем коллизию в открытом проёме, удаляя заглушку
		wall_plug_node.visible = false
		if wall_plug_node is CSGShape3D:
			(wall_plug_node as CSGShape3D).use_collision = false
		wall_plug_node.queue_free()
		wall_plug_node = null
		return
	wall_plug_node.visible = true
	if wall_plug_node is CSGShape3D:
		(wall_plug_node as CSGShape3D).use_collision = true

