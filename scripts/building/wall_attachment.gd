extends Node3D

const WALL := preload("res://scripts/building/base_wall_visual.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
var support: GeometryInstance3D
var sample_height := 0.0

static func mount(parent: Node3D, at: Vector3, normal: Vector3, height: float, aligned := false, search_root: Node3D = null) -> Node3D:
	var point := parent.to_global(at)
	var world_normal := (parent.global_basis * normal).normalized()
	var scope := search_root if search_root != null else parent
	var best: GeometryInstance3D
	var best_distance := 0.45
	var best_point := point
	for item: Node in scope.find_children("*", "GeometryInstance3D", true, false):
		var wall := item as GeometryInstance3D
		var size := Vector3.ZERO
		if wall is CSGBox3D:
			if wall.size.y < 1.5 or wall.is_queued_for_deletion():
				continue
			size = wall.size
		elif wall is MeshInstance3D and wall.is_in_group("base_wall_visuals"):
			var box := wall.get_meta("unclipped_box", wall.mesh) as BoxMesh
			if box != null:
				size = box.size
		else:
			continue
		var axis := 0 if size.x < size.z else 2
		var local_normal := wall.global_basis.inverse() * world_normal
		if size[axis] > 0.8 or absf(local_normal[axis]) < 0.9:
			continue
		var local := wall.to_local(point)
		var face := local.clamp(-size * 0.5, size * 0.5)
		face[axis] = signf(local_normal[axis]) * size[axis] * 0.5
		var surface := wall.to_global(face)
		var distance := surface.distance_to(point)
		if distance < best_distance:
			best = wall
			best_distance = distance
			best_point = surface
	if best == null:
		return null
	var mount_node = load("res://scripts/building/wall_attachment.gd").new()
	mount_node.name = "WallAttachment"
	mount_node.support = best
	mount_node.sample_height = height * 0.5
	parent.add_child(mount_node)
	mount_node.position = at
	if aligned:
		mount_node.global_transform = Transform3D(Basis.looking_at(-world_normal, Vector3.UP), best_point + world_normal * 0.025)
	mount_node.add_to_group("wall_attachments")
	return mount_node

func _process(_delta: float) -> void:
	if not is_instance_valid(support):
		hide()
		return
	var at := global_position
	if SURFACE.outside_fade(at):
		if not visible:
			show()
		return
	visible = opacity_at(at + Vector3.UP * sample_height) >= 0.95

func opacity_at(point: Vector3, uv: Vector2 = Vector2(0.5, 0.5)) -> float:
	if not is_instance_valid(support):
		return 0.0
	return WALL.wall_opacity(support, point, uv)
