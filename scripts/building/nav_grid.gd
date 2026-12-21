class_name NavGrid
extends RefCounted

static func from_regions(regions: Array[Rect2], excludes: Array[Rect2] = []) -> Array[Rect2]:
	var cells: Array[Rect2] = []
	if regions.is_empty():
		return cells
	var xs: Array[float] = []
	var zs: Array[float] = []
	for rect: Rect2 in regions:
		xs.append(rect.position.x)
		xs.append(rect.end.x)
		zs.append(rect.position.y)
		zs.append(rect.end.y)
	for rect: Rect2 in excludes:
		xs.append(rect.position.x)
		xs.append(rect.end.x)
		zs.append(rect.position.y)
		zs.append(rect.end.y)
	xs.sort()
	zs.sort()
	for i: int in range(xs.size() - 1):
		for j: int in range(zs.size() - 1):
			var w: float = xs[i + 1] - xs[i]
			var h: float = zs[j + 1] - zs[j]
			if w < 0.01 or h < 0.01:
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
	nav_mesh.agent_radius = 0.4
	nav_mesh.agent_max_climb = 0.4
	var vertices := PackedVector3Array()
	var vertex_indices: Dictionary = {}
	for cell: Rect2 in cells:
		var corners: Array[Vector3] = [
			Vector3(cell.position.x, y, cell.position.y),
			Vector3(cell.position.x, y, cell.end.y),
			Vector3(cell.end.x, y, cell.end.y),
			Vector3(cell.end.x, y, cell.position.y),
		]
		var indices := PackedInt32Array()
		for point: Vector3 in corners:
			var idx: int = 0
			if vertex_indices.has(point):
				idx = int(vertex_indices[point])
			else:
				idx = vertices.size()
				vertices.append(point)
				vertex_indices[point] = idx
			indices.append(idx)
		nav_mesh.add_polygon(indices)
	nav_mesh.vertices = vertices
	return nav_mesh