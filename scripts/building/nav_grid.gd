class_name NavGrid
extends RefCounted

static func from_regions(regions: Array[Rect2], excludes: Array[Rect2] = []) -> Array[Rect2]:
	var cells: Array[Rect2] = []
	if regions.is_empty():
		return cells
	var xs: Array[float] = []
	var zs: Array[float] = []
	for rect: Rect2 in regions:
		xs.append(snappedf(rect.position.x, 0.05))
		xs.append(snappedf(rect.end.x, 0.05))
		zs.append(snappedf(rect.position.y, 0.05))
		zs.append(snappedf(rect.end.y, 0.05))
	for rect: Rect2 in excludes:
		xs.append(snappedf(rect.position.x, 0.05))
		xs.append(snappedf(rect.end.x, 0.05))
		zs.append(snappedf(rect.position.y, 0.05))
		zs.append(snappedf(rect.end.y, 0.05))
	xs.sort()
	zs.sort()
	for i: int in range(xs.size() - 1):
		for j: int in range(zs.size() - 1):
			var w: float = xs[i + 1] - xs[i]
			var h: float = zs[j + 1] - zs[j]
			if w < 0.001 or h < 0.001:
				continue
			var cell := Rect2(xs[i], zs[j], w, h)
			var center: Vector2 = cell.get_center()
			var keep: bool = false
			for rect: Rect2 in regions:
				if rect.has_point(center):
					keep = true
					break
			if keep:
				for rect: Rect2 in excludes:
					if rect.has_point(center):
						keep = false
						break
			if keep:
				cells.append(cell)
	return cells

static func to_mesh(cells: Array[Rect2], y: float) -> NavigationMesh:
	var nav_mesh := NavigationMesh.new()
	nav_mesh.agent_height = 1.8
	nav_mesh.agent_radius = 0.31
	nav_mesh.agent_max_climb = 0.4
	var vertices := PackedVector3Array()
	var vertex_indices: Dictionary = {}
	# Merge horizontal runs into convex polygons. Retain shared edge breakpoints
	# so adjacent rows connect exactly, avoiding thousands of tiny door polygons.
	var rows: Dictionary = {}
	for cell: Rect2 in cells:
		var key := Vector2(cell.position.y, cell.end.y)
		if not rows.has(key):
			rows[key] = []
		rows[key].append(cell)
	for key: Vector2 in rows:
		var row: Array = rows[key]
		row.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
		var edges: Array[float] = []
		for cell: Rect2 in row:
			if not edges.is_empty() and not is_equal_approx(edges[-1], cell.position.x):
				_add_run(nav_mesh, vertices, vertex_indices, edges, key, y)
				edges.clear()
			if edges.is_empty():
				edges.append(cell.position.x)
			edges.append(cell.end.x)
		_add_run(nav_mesh, vertices, vertex_indices, edges, key, y)
	nav_mesh.vertices = vertices
	return nav_mesh

static func _add_run(nav_mesh: NavigationMesh, vertices: PackedVector3Array, lookup: Dictionary, edges: Array[float], span: Vector2, y: float) -> void:
	if edges.size() < 2:
		return
	var points: Array[Vector3] = [Vector3(edges[0], y, span.x)]
	for x: float in edges:
		points.append(Vector3(x, y, span.y))
	for i: int in range(edges.size() - 1, 0, -1):
		points.append(Vector3(edges[i], y, span.x))
	var indices := PackedInt32Array()
	for point: Vector3 in points:
		point = Vector3(snappedf(point.x, 0.05), point.y, snappedf(point.z, 0.05))
		if not lookup.has(point):
			lookup[point] = vertices.size()
			vertices.append(point)
		indices.append(int(lookup[point]))
	nav_mesh.add_polygon(indices)
