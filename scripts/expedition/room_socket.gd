class_name RoomSocket
extends Marker3D

## Маркер точки стыковки на периметре модульной комнаты (клетка 42.0 x 42.0 м).
## Ось -Z маркера должна быть направлена наружу из комнаты.

enum SocketType {
	MAIN_DOOR, ## Обычный дверной проём (3.6 м)
	BREACH,    ## Пролом в бетонной стене между смежными квартирами (5.2 м)
	VENT_DUCT, ## Узкий технический лаз / тамбур для скрытного обхода
	ARCH,      ## Широкая открытая арка в атриум или галерею (10.0 м)
}

@export var socket_type: SocketType = SocketType.MAIN_DOOR
## Узел стены-заглушки (CSGBox3D / StaticBody3D), который перекрывает этот проём, если стыковки не произошло
@export var wall_plug_node: Node3D

var is_connected: bool = false
var connected_to: RoomSocket = null

func set_connected(other: RoomSocket) -> void:
	is_connected = true
	connected_to = other
	if wall_plug_node != null:
		wall_plug_node.visible = false
		wall_plug_node.process_mode = Node.PROCESS_MODE_DISABLED

func seal_socket() -> void:
	is_connected = false
	connected_to = null
	if wall_plug_node != null:
		wall_plug_node.visible = true
		wall_plug_node.process_mode = Node.PROCESS_MODE_INHERIT
