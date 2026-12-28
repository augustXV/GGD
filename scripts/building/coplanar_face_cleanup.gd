extends RefCounted

const FLOOR_SHADER := preload("res://assets/textures/base_floor.gdshader")
const EPSILON := 0.002

static func base(floor_: Node3D) -> int:
	var boxes: Array[GeometryInstance3D] = []
	for mesh: MeshInstance3D in floor_.find_children("*", "MeshInstance3D", true, false):
		if mesh.get_parent().is_in_group("base_expansion_gates"):
			continue
		var material := mesh.material_override as ShaderMaterial
		if mesh.is_in_group("base_wall_visuals") or (material != null and material.shader == FLOOR_SHADER):
			boxes.append(mesh)
	return _clean(boxes)

static func expedition(rooms: Array[ModularRoom]) -> int:
	var boxes: Array[GeometryInstance3D] = []
	for room: ModularRoom in rooms:
		for path in ["Walls", "Sockets"]:
			var container := room.get_node_or_null(path)
			if container == null:
				continue
			for wall: CSGBox3D in container.find_children("*", "CSGBox3D", true, false):
				if not wall.is_queued_for_deletion():
					boxes.append(wall)
		for mesh: MeshInstance3D in room.find_children("*", "MeshInstance3D", true, false):
			if mesh.is_in_group("base_wall_visuals"):
				boxes.append(mesh)
		var floor_ := room.get_node_or_null("Floor") as CSGBox3D
		if floor_ != null:
			boxes.append(floor_)
	return _clean(boxes)

# Remove only duplicate coplanar render faces; keep both original collision volumes.
# Index each plane by local 16m squares so distant rooms do not compare faces.
const BUCKET_SIZE := 16.0
const MESH_CACHE_LIMIT := 2048
static var _render_meshes: Dictionary = {}

# Retain the exact original face subtraction order, including full overlaps.
static func _cover_face(planes: Dictionary, key: Vector3i, face: Rect2) -> Array[Rect2]:
	if not planes.has(key):
		planes[key] = {"faces": [], "buckets": {}}
	var entry: Dictionary = planes[key]
	var occupied: Array = entry.faces
	var buckets: Dictionary = entry.buckets
	var lo := Vector2i(floori(face.position.x / BUCKET_SIZE), floori(face.position.y / BUCKET_SIZE))
	var hi := Vector2i(floori(face.end.x / BUCKET_SIZE), floori(face.end.y / BUCKET_SIZE))
	var candidates := {}
	var idx := occupied.size()
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			var cell := Vector2i(x, y)
			var bucket: Array = buckets.get(cell, [])
			for old_idx: int in bucket:
				candidates[old_idx] = true
			bucket.append(idx)
			buckets[cell] = bucket
	occupied.append(face)
	var ids := candidates.keys()
	ids.sort()
	var remaining: Array[Rect2] = [face]
	for old_idx: int in ids:
		var old: Rect2 = occupied[old_idx]
		var pieces: Array[Rect2] = []
		for rect: Rect2 in remaining:
			pieces.append_array(_subtract(rect, old))
		remaining = pieces
		if remaining.is_empty():
			break
	return remaining

static func _clean(boxes: Array[GeometryInstance3D]) -> int:
	var planes: Dictionary = {}
	var clipped_faces := 0
	for node: GeometryInstance3D in boxes:
		var size: Vector3
		if node is CSGBox3D:
			size = node.size
		elif node is MeshInstance3D:
			var source := node.get_meta("unclipped_box", node.mesh) as BoxMesh
			if source == null:
				continue
			node.set_meta("unclipped_box", source)
			size = source.size
		else:
			continue
		var bounds: AABB = node.global_transform * AABB(-size * 0.5, size)
		var faces: Array = []
		var modified := false
		var written := 0
		for axis: int in range(3):
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			var face := Rect2(Vector2(bounds.position[u], bounds.position[v]), Vector2(bounds.size[u], bounds.size[v]))
			for side: int in [-1, 1]:
				var plane: float = bounds.position[axis] if side < 0 else bounds.end[axis]
				var key := Vector3i(axis, side, roundi(plane / EPSILON))
				var remaining := _cover_face(planes, key, face)
				if remaining.size() != 1 or remaining[0] != face:
					modified = true
					clipped_faces += 1
				faces.append([axis, side, plane, remaining])
				written += remaining.size()
		# Only build triangles for clipped meshes; untouched boxes retain their resource.
		var render_mesh: ArrayMesh
		if modified and written > 0:
			render_mesh = _clipped_mesh(node.global_transform, faces)
		if node is MeshInstance3D:
			if render_mesh != null:
				node.mesh = render_mesh
			else:
				node.mesh = node.get_meta("unclipped_box")
			node.visible = not modified or written > 0
		elif modified:
			var visual := MeshInstance3D.new()
			visual.name = "CleanRenderFaces"
			visual.layers = node.layers
			visual.cast_shadow = node.cast_shadow
			visual.material_override = (node as CSGBox3D).material
			node.layers = 0
			if render_mesh != null:
				visual.mesh = render_mesh
				node.add_child(visual)
			else:
				visual.free()
	return clipped_faces
# Identical transforms and every exact rect preserve the original vertices,
# normals, UVs and triangles, including world-space texture coordinates.
static func _clipped_mesh(transform_: Transform3D, faces: Array) -> ArrayMesh:
	var key := [transform_, faces]
	if not _render_meshes.has(key):
		if _render_meshes.size() >= MESH_CACHE_LIMIT:
			_render_meshes.clear()
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for face: Array in faces:
			for rect: Rect2 in face[3]:
				_emit_rect(tool, transform_, face[0], face[1], face[2], rect)
		_render_meshes[key] = tool.commit()
	return _render_meshes[key]

static func _subtract(rect: Rect2, old: Rect2) -> Array[Rect2]:
	var overlap := rect.intersection(old)
	if overlap.size.x < EPSILON or overlap.size.y < EPSILON:
		return [rect]
	var pieces: Array[Rect2] = []
	for candidate: Rect2 in [
		Rect2(rect.position, Vector2(overlap.position.x - rect.position.x, rect.size.y)),
		Rect2(Vector2(overlap.end.x, rect.position.y), Vector2(rect.end.x - overlap.end.x, rect.size.y)),
		Rect2(Vector2(overlap.position.x, rect.position.y), Vector2(overlap.size.x, overlap.position.y - rect.position.y)),
		Rect2(Vector2(overlap.position.x, overlap.end.y), Vector2(overlap.size.x, rect.end.y - overlap.end.y)),
	]:
		if candidate.size.x >= EPSILON and candidate.size.y >= EPSILON:
			pieces.append(candidate)
	return pieces

static func _emit_rect(tool: SurfaceTool, transform_: Transform3D, axis: int, side: int, plane: float, rect: Rect2) -> void:
	var inverse := transform_.affine_inverse()
	var normal := Vector3.ZERO
	normal[axis] = side
	normal = (inverse.basis * normal).normalized()
	var uv_points: Array[Vector2] = [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	var winding: Array = [0, 2, 1, 0, 3, 2] if side > 0 else [0, 1, 2, 0, 2, 3]
	for i: int in winding:
		var point := Vector3.ZERO
		point[axis] = plane
		point[(axis + 1) % 3] = uv_points[i].x
		point[(axis + 2) % 3] = uv_points[i].y
		tool.set_normal(normal)
		tool.set_uv(uv_points[i])
		tool.add_vertex(inverse * point)