class_name ExpeditionGenerator
extends Node3D

signal generation_completed(floor_stats: Dictionary)
signal doorway_spawn_requested(world_pos: Vector3, rotation_y: float, socket_type: RoomSocket.SocketType)

const PLANNER := preload("res://scripts/expedition/expedition_planner.gd")
const CELL_SIZE := 42.0

@export_group("Floor dimensions")
@export var base_target_cells: int = 28
@export_range(0.0,0.5,0.05) var size_variance: float = 0.25
@export_group("Module library")
@export var entry_room_scene: PackedScene
@export var standard_room_scenes: Array[PackedScene] = []
@export var unique_faction_room_scenes: Array[PackedScene] = []
@export var nav_region: NavigationRegion3D

var _placed_rooms: Array[ModularRoom] = []
var _occupied_grid: Dictionary = {}
var build_metrics: Dictionary = {}
var _planner := PLANNER.new()

func generate_floor(biome_id: String = "DEFAULT", forced_seed: int = 0) -> Dictionary:
	var plan: Dictionary = _planner.generate(entry_room_scene,standard_room_scenes,unique_faction_room_scenes,biome_id,forced_seed,base_target_cells,size_variance,global_transform)
	if plan.is_empty():
		return {}
	if not assemble_plan(plan):
		return {}
	if nav_region != null:
		call_deferred("_bake_navigation_async")
	generation_completed.emit(plan.stats)
	return plan.stats

# Only accepted records reach the scene tree. All content and collision assets remain in the authored modules.
func assemble_plan(plan: Dictionary) -> bool:
	var begin := Time.get_ticks_usec()
	_clear_previous()
	var sockets: Array[RoomSocket] = []
	for record in plan.rooms:
		var room := (record.spec.scene as PackedScene).instantiate() as ModularRoom
		if room == null:
			_clear_previous()
			return false
		add_child(room)
		room.transform = record.transform
		room.rotation_steps = record.rotation
		room.occupied_cells.assign(record.cells)
		for key in record.meta:
			room.set_meta(key,record.meta[key])
		_placed_rooms.append(room)
		for cell in room.occupied_cells:
			_occupied_grid[cell] = room
		# Resolve paths from the exact authored order used by SceneState, not a fresh traversal.
		for spec in record.spec.sockets:
			var socket := room.get_node_or_null(spec.path) as RoomSocket
			if socket == null:
				push_error("Room socket disappeared: " + str(spec.path))
				_clear_previous()
				return false
			sockets.append(socket)
	for link: Vector2i in plan.links:
		var a := sockets[link.x]
		var b := sockets[link.y]
		a.set_connected(b)
		b.set_connected(a)
		var mid := (a.global_position+b.global_position)*0.5
		var direction := a.get_outward_direction()
		doorway_spawn_requested.emit(mid,atan2(direction.x,direction.z),a.socket_type)
	for room in _placed_rooms:
		room.finalize_sockets()
	build_metrics = plan.metrics.duplicate()
	build_metrics["assembly_usec"] = Time.get_ticks_usec()-begin
	build_metrics["accepted_instances"] = _placed_rooms.size()
	return true

func _clear_previous() -> void:
	for room in _placed_rooms:
		if is_instance_valid(room):
			remove_child(room)
			room.queue_free()
	_placed_rooms.clear()
	_occupied_grid.clear()

func _bake_navigation_async() -> void:
	if nav_region == null or not is_inside_tree():
		return
	await get_tree().physics_frame
	await get_tree().physics_frame
	if is_instance_valid(nav_region) and not nav_region.is_baking():
		var bake_start := Time.get_ticks_usec()
		nav_region.bake_finished.connect(func(): build_metrics["nav_bake_usec"] = Time.get_ticks_usec()-bake_start,CONNECT_ONE_SHOT)
		preload("res://scripts/expedition/navigation_baker.gd").bake(nav_region)
