extends RefCounted

# Local axes: Y up, -Z forward. Each section is (height, half width, half depth, depth offset).
const IRON := Color("343639")
const EDGE := Color("787875")
const TAR := Color("232324")
const RUST := Color("864729")
const DUST := Color("b4ab93")
const LEATHER := Color("563827")
const CANVAS := Color("645746")
const RED := Color("912f21")
const BRASS := Color("be9147")
const CEMENT := Color("77756a")
const SKIN := Color("b57b57")
const SALLOW := Color("ad8766")
static var materials := {}
static var shapes := {}

static func joint(parent: Node3D, title: String, pos := Vector3.ZERO) -> Node3D:
	var node := Node3D.new()
	node.name = title
	node.position = pos
	parent.add_child(node)
	return node

static func mesh(parent: Node3D, geometry: Mesh, color: Color, pos: Vector3) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	if not materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.9
		if color in [IRON,EDGE,BRASS]:
			mat.metallic = 0.55
			mat.roughness = 0.49
		materials[color] = mat
	m.mesh = geometry
	m.material_override = materials[color]
	m.position = pos
	parent.add_child(m)
	return m

static func box(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	if not shapes.has(size):
		var cube := BoxMesh.new()
		cube.size = size
		shapes[size] = cube
	return mesh(parent,shapes[size],color,pos)

static func oval(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	if not shapes.has("oval"):
		var sphere := SphereMesh.new()
		sphere.radial_segments = 10
		sphere.rings = 5
		shapes.oval = sphere
	var part := mesh(parent,shapes.oval,color,pos)
	part.scale = size
	return part

static func section(parent: Node3D, rows: Array, color: Color, sides := 10) -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points := PackedVector3Array()
	for row in rows:
		for i in sides:
			var a := (i+0.5)*TAU/sides
			points.append(Vector3(sin(a)*row[1],row[0],row[3]-cos(a)*row[2]))
	for j in rows.size()-1:
		for i in sides:
			var a := j*sides+i
			var b := j*sides+(i+1)%sides
			for idx in [a,b,a+sides,b,b+sides,a+sides]:
				tool.add_vertex(points[idx])
	var top := points.size()-sides
	for i in range(1,sides-1):
		for idx in [0,i+1,i,top,top+i,top+i+1]:
			tool.add_vertex(points[idx])
	tool.generate_normals()
	return mesh(parent,tool.commit(),color,Vector3.ZERO)

static func rod(parent: Node3D, start: Vector3, end: Vector3, radius: float, color: Color, tip := -1.0) -> MeshInstance3D:
	var length := start.distance_to(end)
	var key := Vector4(radius,tip,length,1)
	if not shapes.has(key):
		var cylinder := CylinderMesh.new()
		cylinder.radial_segments = 8
		cylinder.height = length
		cylinder.top_radius = radius if tip<0 else tip
		cylinder.bottom_radius = radius
		shapes[key] = cylinder
	var part := mesh(parent,shapes[key],color,(start+end)*0.5)
	part.quaternion = Quaternion(Vector3.UP,start.direction_to(end))
	return part

static func face(parent: Node3D, big: bool) -> Node3D:
	var head := joint(parent,"Head")
	var skin := SKIN if big else SALLOW
	var brow := Color("47322a")
	var shadow := Color("754936")
	if big:
		section(head,[[-0.16,0.105,0.12,-0.018],[-0.11,0.172,0.156,-0.018],[-0.045,0.184,0.162,0],[0.065,0.166,0.159,0],[0.147,0.14,0.138,0.014],[0.188,0.076,0.096,0.019],[0.198,0.032,0.05,0.014]],skin,12)
		oval(head,Vector3(0,-0.128,-0.086),Vector3(0.29,0.12,0.205),Color("966b51"))
		oval(head,Vector3(0,0.044,0.093),Vector3(0.34,0.187,0.194),brow)
		oval(head,Vector3(-0.066,0.155,-0.064),Vector3(0.085,0.017,0.061),Color("90523e"))
	else:
		section(head,[[-0.17,0.049,0.063,-0.057],[-0.114,0.088,0.099,-0.034],[-0.024,0.127,0.134,-0.008],[0.08,0.128,0.137,0],[0.156,0.084,0.092,0]],skin)
		section(head,[[0.06,0.142,0.155,0],[0.143,0.148,0.153,0],[0.2,0.117,0.114,0.028],[0.225,0.06,0.071,0.046]],Color("4d4537"))
		section(head,[[0.05,0.144,0.156,0],[0.105,0.151,0.165,0]],Color("746751"))
		box(head,Vector3(0.041,0.08,-0.153),Vector3(0.052,0.039,0.009),RED).rotation.y = -0.23
	var z := -0.151 if big else -0.128
	for s in [-1,1]:
		var x: float = s*(0.071 if big else 0.052)
		oval(head,Vector3(s*(0.17 if big else 0.132),-0.015,0),Vector3(0.057,0.098,0.061),skin.darkened(0.12))
		oval(head,Vector3(x,0.001,z+0.012),Vector3(0.098,0.056,0.043),shadow)
		oval(head,Vector3(x,0.008,z-0.009),Vector3(0.056,0.017 if big else 0.032,0.018),DUST)
		oval(head,Vector3(x-0.004,0.008,z-0.019),Vector3(0.016,0.019,0.008),TAR)
		box(head,Vector3(x,0.036,z-0.01),Vector3(0.093 if big else 0.078,0.023,0.031),brow).rotation.z = s*(0.26 if big else -0.19)
		if big:
			oval(head,Vector3(x*1.29,-0.049,z+0.026),Vector3(0.122,0.103,0.081),skin)
		else:
			rod(head,Vector3(x*1.9,-0.015,-0.082),Vector3(x*1.16,-0.091,-0.111),0.013,skin.darkened(0.14),0.005)
	oval(head,Vector3(-0.005,-0.018,z-0.024),Vector3(0.076 if big else 0.041,0.087,0.065),skin.darkened(0.09)).rotation.z = 0.14
	var mouth := joint(head,"Grin",Vector3(0,-0.084,z-0.021 if big else z-0.008))
	mouth.rotation.z = 0.15 if big else -0.11
	oval(mouth,Vector3.ZERO,Vector3(0.17 if big else 0.083,0.034,0.024),Color("462723"))
	if big:
		for i in [-2,-1,1,2]:
			box(mouth,Vector3(i*0.02,0.006,-0.011),Vector3(0.018,0.012,0.007),DUST)
	return head

static func coat(body: Node3D, big: bool) -> void:
	var cloth := Color("575447") if big else Color("4f584e")
	if big:
		section(body,[[-0.09,0.26,0.215,0],[0.14,0.367,0.298,-0.052],[0.31,0.398,0.324,-0.055],[0.56,0.391,0.28,0],[0.71,0.419,0.246,0.004],[0.82,0.254,0.172,0.03]],cloth,12)
		section(body,[[0.012,0.334,0.29,-0.045],[0.1,0.373,0.317,-0.049]],LEATHER,12)
		box(body,Vector3(0,0.06,-0.36),Vector3(0.15,0.088,0.025),EDGE)
		oval(body,Vector3(0,0.62,-0.196),Vector3(0.346,0.384,0.236),Color("877b63"))
	else:
		section(body,[[-0.1,0.19,0.14,0],[0.09,0.162,0.113,0],[0.26,0.171,0.122,0.012],[0.48,0.219,0.146,0.006],[0.584,0.222,0.127,0.021],[0.633,0.14,0.093,0]],cloth)
		section(body,[[0.005,0.193,0.148,0],[0.07,0.188,0.146,0]],LEATHER)
		box(body,Vector3(-0.167,0.043,-0.056),Vector3(0.156,0.195,0.135),CANVAS)
		box(body,Vector3(-0.167,0.105,-0.128),Vector3(0.166,0.086,0.02),LEATHER)
		for j in 7:
			var p := Vector3(0.136-j*0.047,0.506-j*0.047,-0.153)
			rod(body,p,p+Vector3(0.04,0.05,0),0.022,RED)
			rod(body,p,p+Vector3(0.009,0.012,0),0.023,BRASS)
	for s in [-1,1]:
		var strap := joint(body,"Harness")
		var x: float = s*(0.208 if big else 0.095)
		var z := -0.305 if big else -0.13
		var y := 0.735 if big else 0.565
		box(strap,Vector3(x,y*0.59,z),Vector3(0.083 if big else 0.035,y*0.88,0.036),LEATHER).rotation.x = 0.185 if big else -0.04
		box(strap,Vector3(x,y*0.76,z-0.01),Vector3(0.092 if big else 0.045,0.048,0.037),EDGE)
		rod(body,Vector3(x,y,-0.165 if big else -0.1),Vector3(0,y+0.03,-0.31 if big else -0.147),0.067 if big else 0.048,cloth.lightened(0.13))
	var rng := RandomNumberGenerator.new()
	rng.seed = 400 if big else 117
	for i in 23:
		var angle := rng.randf_range(0.45,2.6)
		var h := rng.randf_range(0.16,0.51)
		var pos := Vector3(sin(angle)*(0.381 if big else 0.168),h,cos(angle)*(0.3 if big else 0.125)-(0.04 if big else 0.0))
		oval(body,pos,Vector3(0.042,rng.randf_range(0.014,0.069),0.049),CEMENT if i%3 else DUST)


static func shield(parent: Node3D) -> Node3D:
	var slab := joint(parent,"Shield")
	# Chipped concrete edge and reused suspension straps.
	section(slab,[[-0.68,0.34,0.085,0],[-0.58,0.455,0.098,0],[0.47,0.455,0.098,0],[0.61,0.371,0.092,0]],CEMENT,12)
	for x in [-0.365,0.365]:
		rod(slab,Vector3(x,-0.64,0),Vector3(x,0.64,0),0.022,RUST)
	for y in [-0.387,0.338]:
		box(slab,Vector3(0,y,-0.097),Vector3(0.889,0.09,0.049),RUST)
		for x in [-0.34,-0.11,0.11,0.34]:
			oval(slab,Vector3(x,y,-0.128),Vector3.ONE*0.043,IRON)
	for i in 6:
		box(slab,Vector3(-0.31+i*0.116,0.496,-0.096),Vector3(0.066,0.125,0.009),DUST if i%2 else TAR).rotation.z = -0.34
	for s in [-1,1]:
		rod(slab,Vector3(0,s*0.185,0.063),Vector3(0,s*0.153,0.21),0.032,IRON)
	rod(slab,Vector3(0,-0.17,0.21),Vector3(0,0.17,0.21),0.036,LEATHER)
	var crack := [Vector3(0.3,-0.31,-0.105),Vector3(0.18,-0.206,-0.105),Vector3(0.231,-0.165,-0.105),Vector3(0.159,-0.073,-0.105)]
	for i in 3:
		rod(slab,crack[i],crack[i+1],0.007,TAR)
	var mark := Label3D.new()
	slab.add_child(mark)
	mark.position = Vector3(0,0.04,-0.111)
	mark.rotation.y = PI
	mark.text = "М-400"
	mark.outline_size = 0
	mark.font_size = 56
	mark.pixel_size = 0.0038
	mark.modulate = DUST
	return slab

static func hammer(parent: Node3D) -> Node3D:
	var tool := joint(parent,"Sledge")
	rod(tool,Vector3.DOWN*0.45,Vector3.UP*0.9,0.036,Color("98603a"),0.042)
	for j in 7:
		rod(tool,Vector3.UP*(-0.34+j*0.062),Vector3.UP*(-0.29+j*0.062),0.041,LEATHER)
	box(tool,Vector3.UP*0.755,Vector3(0.246,0.204,0.416),IRON)
	for s in [-1,1]:
		box(tool,Vector3(0,0.755,0.216*s),Vector3(0.225,0.179,0.029),EDGE)
		box(tool,Vector3(s*0.124,0.755,0),Vector3(0.012,0.168,0.15),RUST)
	return tool

static func shotgun(parent: Node3D) -> Node3D:
	var gun := joint(parent,"SawnOff")
	var barrel := joint(gun,"Hinge",Vector3(0,0.04,-0.14))
	for s in [-1,1]:
		var x: float = s*0.038
		rod(barrel,Vector3(x,0,0),Vector3(x,0,-0.482),0.037,EDGE)
		rod(barrel,Vector3(x,0,-0.484),Vector3(x,0,-0.492),0.028,TAR)
		rod(barrel,Vector3(x,0,0.01),Vector3(x,0,0.038),0.029,BRASS)
	box(barrel,Vector3(0,-0.048,-0.174),Vector3(0.112,0.071,0.288),Color("804128"))
	box(barrel,Vector3(0,0.039,-0.461),Vector3(0.01,0.035,0.017),BRASS)
	box(gun,Vector3(0,0.028,-0.066),Vector3(0.137,0.116,0.15),IRON)
	rod(gun,Vector3(0,0.014,0.015),Vector3(0,-0.073,0.237),0.054,LEATHER,0.071)
	box(gun,Vector3(0,-0.067,0.22),Vector3(0.104,0.153,0.046),TAR)
	return gun
