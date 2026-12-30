extends RefCounted

# One static mesh per material. The hall is authored in landmark-local metres,
# independent of the rotation and floor RNG of the enclosing module.
const PROFILE := [
	Vector2(0.19,0), Vector2(0.13,0.28), Vector2(0.19,0.51),
	Vector2(0.38,0.72), Vector2(0.68,0.87), Vector2(0.97,0.96),
	Vector2(1.0,1.0), Vector2(0.89,1.02), Vector2(0.56,0.947),
	Vector2(0.24,0.86), Vector2(0.001,0.825)
]
const COCOON := Vector3(-4.65,0,-4.2)

static var _caps: ArrayMesh
static var _web: ArrayMesh
static var _sprout: ArrayMesh
static var _runners: ArrayMesh
static var _pilot_caps := {}
var surface := SurfaceTool.new()
var cursor := 0

static func build(center: Node3D) -> void:
	if not _caps:
		var colony := new()
		_caps = colony._fruit()
		_web = colony._network()
	for mesh in [_caps,_web]:
		var art := MeshInstance3D.new()
		art.name = "OysterFans" if mesh==_caps else "RootNetwork"
		art.mesh = mesh
		center.add_child(art)

func _bridge(stride: int) -> void:
	var a := cursor-stride
	for index in [a-1,a,cursor,cursor,cursor-1,a-1]:
		surface.add_index(index)

func _fan(base: Vector3, height: float, radius: float, phase: float) -> void:
	var segments := 60 if radius>0.85 else 32
	var lean := Vector3(cos(phase),0,sin(phase))*radius*0.52
	var tint := Color(0.92+0.08*cos(phase),0.79+0.17*sin(phase),0.92)
	for j in PROFILE.size():
		var ring: Vector2 = PROFILE[j]
		for k in segments+1:
			var u := float(k)/segments
			var a := TAU*u
			var wave := sin(5*a+phase)+0.55*sin(9*a-phase)+0.22*sin(17*a)
			var r := ring.x*radius*(1+0.066*wave+0.24*cos(a-phase))
			var y := ring.y*height+r*(0.098*wave+0.26*sin(a+phase))
			var local := Vector3(r*cos(a),y,r*sin(a)*0.84)+lean*ring.y
			surface.set_color(tint)
			surface.set_uv(Vector2(u,j/10.0))
			surface.add_vertex(base+local.rotated(Vector3.UP,phase*0.37))
			if j and k:
				_bridge(segments+1)
			cursor += 1

func _cluster(base: Vector3, scale: float, phase: float) -> void:
	base.y -= 0.21
	_fan(base,1.85*scale,0.94*scale,phase)
	for i in 6:
		var a := phase+2.4*(i+1)
		var offset := Vector3(cos(a)*0.24,0,sin(a)*0.38)*scale
		_fan(base+offset,(1.48-i*0.15)*scale,(0.77-i*0.068)*scale,a)

static func sprout(parent: Node3D, at: Vector3, size: float, yaw: float) -> void:
	if not _sprout:
		var colony := new()
		colony.surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		colony._cluster(Vector3.UP*0.21,1.0,2.4)
		_sprout = colony._finish_caps()
	var fans := MeshInstance3D.new()
	fans.name = "OysterCluster"
	fans.mesh = _sprout
	fans.position = at
	fans.rotation.y = yaw
	fans.scale = Vector3.ONE*size
	fans.visibility_range_end = 42
	parent.add_child(fans)

static func runners(parent: Node3D, at: Vector3, yaw: float) -> void:
	if not _runners:
		var colony := new()
		colony.surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 9:
			var tip := Vector3(sin(i*2.4)*0.82,0,1.34+0.78*cos(i*2.21))
			colony._root(Vector3.ZERO,tip,0.023+0.007*sin(i),i*1.8)
		_runners = colony._finish_roots()
	var fibres := MeshInstance3D.new()
	fibres.name = "RootRunners"
	fibres.mesh = _runners
	fibres.position = at
	fibres.rotation.y = yaw
	fibres.visibility_range_end = 36
	fibres.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(fibres)

# Two low-profile growth forms using the existing fan geometry. Cached, only
# requested by the optional visual pilot; the authored colonies stay untouched.
static func pilot_caps(variant: int) -> ArrayMesh:
	if not _pilot_caps.has(variant):
		var colony := new()
		colony.surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		if variant == 0:
			colony._fan(Vector3(0,0,0),0.50,0.22,1.3)
			colony._fan(Vector3(0.13,0,0.09),0.33,0.15,3.8)
			colony._fan(Vector3(-0.15,0,-0.05),0.23,0.12,2.1)
		else:
			colony._fan(Vector3(0,0,0),0.20,0.37,2.8)
			colony._fan(Vector3(0.10,0.11,0.03),0.21,0.24,0.6)
			colony._fan(Vector3(-0.13,0,-0.08),0.13,0.19,4.2)
		_pilot_caps[variant] = colony._finish_caps()
	return _pilot_caps[variant]

func _fruit() -> ArrayMesh:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The tall colony faces the drain. Silhouettes step down to the near trays.
	_cluster(Vector3(5.15,0.84,5.75),1.68,2.4)
	_cluster(Vector3(7.84,0.84,5.82),1.23,0.9)
	_cluster(Vector3(5.65,0.9,-8.25),0.84,1.6)
	_cluster(Vector3(8.15,0.86,-7.85),1.22,2.3)
	_cluster(Vector3(-5.3,0.85,-8.0),0.84,4.0)
	_cluster(Vector3(-6.74,0.83,-7.68),0.67,1.5)
	_cluster(Vector3(-7.3,0.85,13.23),1.18,3.8)
	_cluster(Vector3(5.45,0.86,13.1),1.32,2.6)
	_cluster(Vector3(7.1,0.88,12.76),0.78,4.1)
	_cluster(Vector3(4.0,0.88,-8.2),0.72,3.8)
	_cluster(Vector3(-5.4,0.88,12.64),0.76,3.2)
	_cluster(Vector3(-12.9,0.68,-6.4),1.25,1.25)
	_cluster(Vector3(13.35,0.68,6.45),1.17,4.5)
	return _finish_caps()

func _finish_caps() -> ArrayMesh:
	surface.generate_normals()
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/expedition/greenhouse_fungus.gdshader")
	surface.set_material(material)
	return surface.commit()

# A twisted fibre of the shell flares into a root at floor level.
func _shell(strand: int) -> void:
	var phase := strand*2.4
	var coarse := strand<56
	var twist := (1.0 if strand%2==0 else -1.0)*(1.6+1.1*cos(phase))
	var tint := Color("ebcfb0").lerp(Color("8f736f"),0.5+0.44*sin(phase)) if coarse else Color("ffebc9")
	for j in 35:
		var t := j/34.0
		var a := phase+twist*t+0.18*sin(phase+8*t)
		var normal := Vector3(cos(a),0,sin(a))
		var radius := 0.81*pow(maxf(0,sin(PI*t)),0.78)+0.43*pow(1-t,8)
		radius += 0.035*sin(3*phase+6*t) + (0.0 if coarse else 0.075)
		var p := COCOON+normal*radius+Vector3(0.2*t*t,3.1*t,0)
		var w := (0.104 if coarse else 0.022)*minf(1,0.1+5*(1-t))
		for k in 3:
			surface.set_color(tint*(1.0 if k==1 else 0.54))
			surface.add_vertex(p+normal.cross(Vector3.UP)*(k-1)*w+normal*(w*0.42 if k==1 else 0.0))
			if k and j:
				_bridge(3)
			cursor += 1

func _root(start: Vector3, end: Vector3, width: float, phase: float) -> void:
	var side := (end-start).normalized().cross(Vector3.UP)
	var steps := ceili(start.distance_to(end)*4.5)
	var previous := start
	var last_edge := side*width
	var tint := Color("f2d6c6").lerp(Color("977583"),0.48+0.43*sin(phase))
	for j in steps+1:
		var t := float(j)/steps
		var bend := sin(PI*t)*(sin(t*7+phase)*0.38+0.12*cos(phase+t*15)+0.032*sin(j*1.52))
		var p := start.lerp(end,t)+side*bend
		var w := width*lerpf(1.0,0.22,t)
		p.y = 0.031+0.005*sin(phase)+0.15*w
		var edge := (p-previous).normalized().cross(Vector3.UP)*w if j else last_edge
		if j>0:
			for vertex in [previous-last_edge,previous+last_edge,p+edge,previous-last_edge,p+edge,p-edge]:
				surface.set_color(tint)
				surface.add_vertex(vertex)
				surface.add_index(cursor)
				cursor += 1
		previous = p
		last_edge = edge
		if width>0.031 and j>1 and j%6==0:
			var tip := p+(end-start).normalized()*1.42+side*sin(j+phase)*1.23
			_root(p,tip,width*0.43,phase+j)

func _network() -> ArrayMesh:
	surface = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	cursor = 0
	for i in 96:
		_shell(i)
	for target: Vector3 in [Vector3(-6,0,-8),Vector3(6,0,-8),Vector3(6,0,5.75),Vector3(-6,0,13),Vector3(6,0,13),Vector3(-13,0,-6),Vector3(13,0,6)]:
		for i in 7:
			var a := i*2.4+target.z
			var spread := Vector3(cos(a),0,sin(a))
			var start := COCOON+spread*0.34
			if target.x>0 and target.z>0:
				# Wrap around the lip of the grate before fanning out into the beds.
				var elbow := Vector3(1.48,0,-0.87) if i%2 else Vector3(-1.3,0,1.5)
				elbow += spread*0.42
				_root(start,elbow,0.033,a)
				start = elbow
			_root(start,target+spread*1.22,0.035-0.003*i,a)
	for i in 28:
		var direction := Vector3(cos(i*2.4),0,sin(i*2.4))
		_root(COCOON+direction*0.31,COCOON+direction*(2.45+1.3*sin(i)),0.042,i)
		if i<9:
			_root(COCOON+direction*0.43,direction*1.14,0.019,i)
	return _finish_roots()

func _finish_roots() -> ArrayMesh:
	surface.generate_normals()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.48
	material.emission_enabled = true
	material.emission = Color("492e34")
	material.emission_energy_multiplier = 0.45
	surface.set_material(material)
	return surface.commit()
