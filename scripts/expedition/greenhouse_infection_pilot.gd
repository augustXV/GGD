extends RefCounted

# Approved GREENHOUSE art. Build once from existing prop colliders and pipe
# mounts, with no placement RNG, collisions, shadows, gameplay markers or lights.
const LAYOUT := preload("res://scripts/expedition/greenhouse_layout.gd")
const COLONY := preload("res://scripts/expedition/greenhouse_colony.gd")
const WATER_KEYS := ["greenhouse/01_seed_planter","greenhouse/37_fungal_planter","greenhouse/18_pump","greenhouse/40_filter_valve","greenhouse/41_pump_valve","greenhouse/17_filter","greenhouse/03_sink","greenhouse/24_shower","greenhouse/25_cot_infected"]
const GROUP := "greenhouse_infection_pilot_visual"
const ORIGINAL_FLAG := "--greenhouse-infection-original"
static var _root_material: StandardMaterial3D
static var _cap_material: StandardMaterial3D

static func default_enabled() -> bool:
	return ORIGINAL_FLAG not in OS.get_cmdline_user_args()

static func stage(room: ModularRoom) -> int:
	return LAYOUT.infection_stage(room)

static func apply(sector: ExpeditionSector, enabled: bool) -> void:
	if sector.biome_id != "GREENHOUSE":
		return
	if enabled and not sector.has_meta("infection_art_built"):
		var original_runners := {}
		for room: ModularRoom in sector._get_all_modular_rooms():
			if room.get_meta("floor_biome","") == "GREENHOUSE":
				_build_room(room)
				if stage(room)==1:
					# Early growth is sparse. These are purely decorative ground runners,
					# not fungi/anomaly markers or socket/route cues.
					for runner: MeshInstance3D in room.find_children("RootRunners","MeshInstance3D",true,false):
						original_runners[runner] = runner.visible
		sector.set_meta("infection_art_original_runners",original_runners)
		sector.set_meta("infection_art_built",true)
	for runner in sector.get_meta("infection_art_original_runners",{}):
		if is_instance_valid(runner):
			runner.visible = false if enabled else sector.get_meta("infection_art_original_runners")[runner]
	for mesh in sector.find_children("InfectionPilot*","MeshInstance3D",true,false):
		if mesh.is_in_group(GROUP):
			mesh.visible = enabled
	sector.set_meta("infection_art_enabled",enabled)

static func _wet_props(room: ModularRoom) -> Array[StaticBody3D]:
	var props: Array[StaticBody3D] = []
	for n in room.find_children("*","StaticBody3D",true,false):
		var body := n as StaticBody3D
		for child in body.get_children():
			if child.get_meta("prop_key","") in WATER_KEYS:
				var shape := body.get_child(0) as CollisionShape3D
				if shape and shape.shape is BoxShape3D:
					props.append(body)
				break
	props.sort_custom(func(a,b): return room.to_local(a.global_position).length_squared() < room.to_local(b.global_position).length_squared())
	return props

static func _pipes(room: ModularRoom) -> Array[Node]:
	var result := room.find_children("IrrigationPipes","MeshInstance3D",true,false)
	result.sort_custom(func(a,b): return hash(room.to_local(a.global_position)) < hash(room.to_local(b.global_position)))
	return result

static func preview_focus(room: ModularRoom) -> Vector3:
	var props := _wet_props(room)
	if not props.is_empty():
		var at := room.to_local(props[0].global_position)
		return Vector3(at.x,0.12,at.z)
	var pipes := _pipes(room)
	if not pipes.is_empty():
		var at := room.to_local(pipes[0].global_position)
		return Vector3(at.x,0.12,at.z)
	return Vector3(0,0.12,0)

static func _material(caps: bool) -> StandardMaterial3D:
	if not _root_material:
		_root_material = StandardMaterial3D.new()
		_root_material.vertex_color_use_as_albedo = true
		_root_material.vertex_color_is_srgb = true
		_root_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_root_material.roughness = 0.78
		_cap_material = _root_material.duplicate() as StandardMaterial3D
		_cap_material.albedo_color = Color("b497aa")
		_cap_material.roughness = 0.66
	return _cap_material if caps else _root_material

static func _finish(parent: Node3D, surface: SurfaceTool, kind: String, caps := false) -> void:
	surface.set_material(_material(caps))
	var mesh := surface.commit()
	if not mesh or mesh.get_surface_count()==0:
		return
	var visual := MeshInstance3D.new()
	visual.name = "InfectionPilot"+kind
	visual.mesh = mesh
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	visual.visibility_range_end = 48.0
	visual.add_to_group(GROUP)
	parent.add_child(visual)

static func _ribbon(surface: SurfaceTool, start: Vector3, end: Vector3, normal: Vector3, width: float, phase: float, tint: Color) -> void:
	var direction := (end-start).normalized()
	var side := direction.cross(normal).normalized()
	var previous := start
	var previous_edge := side*width
	var steps := maxi(5,ceili(start.distance_to(end)*8))
	for i in range(1,steps+1):
		var t := float(i)/steps
		var point := start.lerp(end,t)+side*sin(PI*t)*(0.10*sin(t*9.0+phase)+0.04*sin(t*22.0+phase))
		var edge := (point-previous).normalized().cross(normal).normalized()*width*lerpf(1.0,0.16,t)
		var shade := tint.lerp(Color("786467"),0.18+0.12*sin(phase+t*11.0))
		for v in [previous-previous_edge,previous+previous_edge,point+edge,previous-previous_edge,point+edge,point-edge]:
			surface.set_color(shade)
			surface.set_normal(normal)
			surface.add_vertex(v)
		previous = point
		previous_edge = edge

static func _branch(surface: SurfaceTool, start: Vector3, end: Vector3, normal: Vector3, width: float, phase: float, depth: int) -> void:
	var tint := Color("bdada6").lerp(Color("d8c6b7"),0.22+0.12*sin(phase))
	_ribbon(surface,start,end,normal,width,phase,tint)
	if depth<2:
		return
	var along := (end-start).normalized()
	var side := along.cross(normal).normalized()
	for i in (2 if depth>=3 else 1):
		var at := start.lerp(end,0.35+0.22*i)
		var tip := at+along*0.36+side*(0.24+0.15*i)*(-1 if i%2 else 1)
		_ribbon(surface,at,tip,normal,width*0.53,phase+2.1*i,tint)

static func _build_room(room: ModularRoom) -> void:
	var level := stage(room)
	if level==0:
		return # Keep abandoned arrivals clean; existing hazards/indicators remain.
	var props := _wet_props(room)
	var pipes := _pipes(room)
	var roots := SurfaceTool.new()
	roots.begin(Mesh.PRIMITIVE_TRIANGLES)
	var caps := SurfaceTool.new()
	caps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var roots_added := 0
	var caps_added := 0
	var budget: int = [0,2,4,7,8][level]
	var landmark_center := Vector3(21,0,21)
	var cocoon := landmark_center+COLONY.COCOON
	if level==4 and room.grid_size==Vector2i(2,2):
		props.sort_custom(func(a,b): return room.to_local(a.global_position).distance_squared_to(landmark_center) < room.to_local(b.global_position).distance_squared_to(landmark_center))
	for body in props:
		if roots_added>=budget:
			break
		var local := room.to_local(body.global_position)
		# Do not fill the central crossing, cocoon silhouette or its approach.
		if level==4 and room.grid_size==Vector2i(2,2) and (Vector2(local.x-cocoon.x,local.z-cocoon.z).length()<7.5 or Vector2(local.x-21,local.z-21).length()<5.5):
			continue
		var shape := body.get_child(0) as CollisionShape3D
		var box := shape.shape as BoxShape3D
		var phase := float(posmod(hash(local),628))*0.01
		var face := 1.0 if cos(phase)>0 else -1.0
		var floor_y := shape.position.y-box.size.y*0.5+0.035
		var edge := Vector3(box.size.x*0.32*sin(phase),floor_y,face*(box.size.z*0.5+0.025))
		var start := room.to_local(body.to_global(edge))
		var direction := (room.global_basis.inverse()*body.global_basis*Vector3(0,0,face)).normalized()
		var lateral := direction.cross(Vector3.UP)
		var length: float = [0.0,0.73,1.35,1.70,1.65][level]
		for i in (1 if level==1 else (4 if level==2 else 6)):
			var end := start+direction*length*(0.60+0.12*i)+lateral*sin(phase+2.4*i)*length*0.53
			_branch(roots,start,end,Vector3.UP,0.022+0.016*level,phase+i*1.9,level)
		roots_added+=1
		# Pin-like fruit or small overlapping shelves, always at equipment bases.
		if level>=2 and caps_added < (2 if level==2 else 4):
			var form := posmod(hash(local),2)
			var size := (0.75 if level==2 else 1.0)+0.15*sin(phase)
			var basis := Basis(Vector3.UP,phase).scaled(Vector3.ONE*size)
			var at := start+direction*0.09
			caps.append_from(COLONY.pilot_caps(form),0,Transform3D(basis,at))
			caps_added+=1
	if roots_added>0:
		_finish(room,roots,"FloorRoots")
	if caps_added>0:
		_finish(room,caps,"SmallCaps",true)
	# Existing WallAttachment controls wall fade; never hang art in a doorway.
	# Each selected mount adds one small batched branch mesh.
	var wall_budget := 1 if level<=2 else 2
	for i in mini(wall_budget,pipes.size()):
		var mount := pipes[i].get_parent() as Node3D
		var phase := float(posmod(hash(room.to_local(mount.global_position)),628))*0.01
		var wall := SurfaceTool.new()
		wall.begin(Mesh.PRIMITIVE_TRIANGLES)
		var side := 1.0 if cos(phase)>0 else -1.0
		var start := Vector3(side*2.35,-1.23,0.12)
		var height: float = [0.0,0.55,1.25,2.1,2.2][level]
		for j in (1 if level==1 else (4 if level==2 else 6)):
			var end := start + Vector3(-side*(0.08+0.19*j),height*(0.60+0.08*j),0)
			_branch(wall,start,end,Vector3.BACK,0.020+0.014*level,phase+j*1.3,level)
		_finish(mount,wall,"WallRoots")
		if level>=2:
			# The shelf caps actually emerge from the pipe-side wall, not mid-air.
			var shelf := SurfaceTool.new()
			shelf.begin(Mesh.PRIMITIVE_TRIANGLES)
			for j in (1 if level==2 else 3):
				var at := Vector3(side*(2.27-0.18*j),-0.70+0.42*j,0.18)
				var scale := (0.60 if level==2 else 0.94)*(1.0-0.13*j)
				var basis := Basis(Vector3.UP,phase+j*1.6).scaled(Vector3.ONE*scale)
				shelf.append_from(COLONY.pilot_caps(1),0,Transform3D(basis,at))
			_finish(mount,shelf,"WallShelves",true)
