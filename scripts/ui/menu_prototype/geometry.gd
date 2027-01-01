extends RefCounted

const FONT: Font = preload("res://assets/ui/menu_prototype/Oswald.ttf")

static func material(color: Color, texture: Texture2D = null, rough: float = 0.8, metal: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.albedo_texture = texture
	m.roughness = rough
	m.metallic = metal
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

static func mesh(parent: Node3D, shape: Mesh, at: Vector3, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = shape
	n.material_override = mat
	n.position = at
	parent.add_child(n)
	return n

static func box(parent: Node3D, at: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return mesh(parent, b, at, mat)

static func cylinder(parent: Node3D, at: Vector3, top: float, bottom: float, height: float, mat: Material) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = 24
	return mesh(parent, c, at, mat)

static func sphere(parent: Node3D, at: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	var n := mesh(parent, s, at, mat)
	n.scale = size
	return n

static func quad(parent: Node3D, at: Vector3, size: Vector2, mat: Material, on_table: bool = false) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	var n := mesh(parent, q, at, mat)
	if on_table:
		n.rotation.x = -PI / 2.0
	return n

static func label(parent: Node3D, words: String, at: Vector3, font_size: int, ink: Color, pixel: float = 0.0014) -> Label3D:
	var l := Label3D.new()
	l.text = words
	l.font = FONT
	l.font_size = font_size * 3
	l.pixel_size = pixel / 3.0
	l.modulate = ink
	l.outline_size = 0
	l.double_sided = false
	l.rotation.x = -PI / 2.0
	l.position = at
	parent.add_child(l)
	return l

# Small chamfers catch the desk lamp without costly imported meshes.
static func bevel_box(parent: Node3D, at: Vector3, size: Vector3, mat: Material, radius: float) -> MeshInstance3D:
	var half := size * 0.5
	var r := clampf(radius, 0.0001, minf(half.x, minf(half.y, half.z)) * 0.95)
	var inner := half - Vector3.ONE * r
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis in 3:
		for sign_value in [-1.0, 1.0]:
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			if sign_value < 0:
				var swap := u
				u = v
				v = swap
			var us := [-half[u], -inner[u], inner[u], half[u]]
			var vs := [-half[v], -inner[v], inner[v], half[v]]
			var points := []
			for iy in 4:
				for ix in 4:
					var p := Vector3.ZERO
					p[axis] = half[axis] * sign_value
					p[u] = us[ix]
					p[v] = vs[iy]
					var q := p.clamp(-inner, inner)
					var normal := (p - q).normalized()
					points.append([q + normal * r, normal, Vector2((p[u] / half[u] + 1) * 0.5, (p[v] / half[v] + 1) * 0.5)])
			for y in 3:
				for x in 3:
					var a := y * 4 + x
					for index in [a, a + 5, a + 1, a, a + 4, a + 5]:
						var vertex: Array = points[index]
						tool.set_normal(vertex[1])
						tool.set_uv(vertex[2])
						tool.add_vertex(vertex[0])
	return mesh(parent, tool.commit(), at, mat)
