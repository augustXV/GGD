extends "res://scripts/expedition/worksite_layout.gd"

const COLONY := preload("res://scripts/expedition/greenhouse_colony.gd")
const FINISH := preload("res://scripts/expedition/greenhouse_finish.gd")
const WING_SHADER := preload("res://scripts/expedition/greenhouse_wing.gdshader")

# Authored GLB dimensions in metres, including integrated accessories.
const SIZES := {
	"01_seed_planter":Vector3(2.257,1.121,1.071),
	"02_workbench":Vector3(1.907,1.352,0.905),
	"03_sink":Vector3(0.774,1.158,0.557),
	"04_bucket":Vector3(0.372,0.497,0.358),
	"05_shelf":Vector3(1.830,1.930,0.780),
	"06_pallet":Vector3(1.361,0.190,1.110),
	"07_shipping_crate":Vector3(0.847,0.567,0.693),
	"08_carton":Vector3(0.645,0.449,0.546),
	"09_rope_coil":Vector3(0.537,0.281,0.400),
	"10_forms":Vector3(0.274,0.025,0.353),
	"11_roller":Vector3(1.990,0.799,0.870),
	"12_dial_scale":Vector3(0.680,0.552,0.304),
	"13_drum_blue":Vector3(0.642,0.915,0.642),
	"14_drum_rust":Vector3(0.642,0.919,0.678),
	"15_cylinder":Vector3(0.360,1.584,0.360),
	"16_valve":Vector3(0.515,0.459,0.355),
	"17_filter":Vector3(1.274,1.852,0.986),
	"18_pump":Vector3(1.643,1.249,0.759),
	"19_elbow":Vector3(0.734,0.711,0.434),
	"20_fusebox":Vector3(0.845,0.626,0.482),
	"21_gas_mask":Vector3(0.254,0.291,0.403),
	"22_locker":Vector3(0.619,1.906,0.664),
	"23_bench":Vector3(1.920,0.515,0.502),
	"24_shower":Vector3(2.779,2.258,1.056),
	"25_cot_infected":Vector3(2.060,0.849,0.931),
	"26_pillow":Vector3(0.700,0.210,0.497),
	"27_instrument_table":Vector3(0.918,1.120,0.657),
	"28_medicine_cabinet":Vector3(1.129,1.863,0.604),
	"29_medkit":Vector3(0.444,0.316,0.331),
	"30_footlocker":Vector3(0.900,0.455,0.596),
	"31_lantern":Vector3(0.292,0.515,0.216),
	"32_mug":Vector3(0.153,0.105,0.110),
	"33_can":Vector3(0.122,0.233,0.167),
	"34_exam_lamp":Vector3(1.182,2.080,0.482),
	"35_screen":Vector3(1.870,1.856,0.490),
	"36_couch":Vector3(1.958,1.176,0.728),
	"37_fungal_planter":Vector3(2.200,1.265,1.122),
	"38_nursery_desk":Vector3(1.890,1.352,1.314),
	"39_nursery_rack":Vector3(1.374,1.765,0.549),
	"40_filter_valve":Vector3(1.298,1.852,0.986),
	"41_pump_valve":Vector3(1.643,1.186,0.759),
	"42_phytolamp":Vector3(1.296,0.621,0.240),
	"43_balance":Vector3(0.664,0.401,0.400),
	"44_open_crate":Vector3(0.880,0.743,0.698),
	"45_respirator":Vector3(0.254,0.299,0.443),
	"46_trolley":Vector3(0.892,1.256,0.493),
	"47_microscope":Vector3(0.280,0.549,0.182),
	"48_cot":Vector3(2.060,0.784,0.931),
}

# A shortest path through the actual joins, including shortcuts. Parenting the
# trail to the socket keeps it aligned when the two door halves move together.
static func trace_irrigation(hall: ModularRoom) -> Dictionary[RoomSocket,int]:
	var queue: Array[ModularRoom] = [hall]
	var outlets: Dictionary[RoomSocket,int] = {}
	hall.set_meta("irrigation_distance",0)
	while not queue.is_empty():
		var room: ModularRoom = queue.pop_front()
		for socket in room.get_sockets():
			var peer := socket.connected_to
			if not peer:
				continue
			var other := peer.get_parent()
			while other and not other is ModularRoom:
				other = other.get_parent()
			if not other or other.has_meta("irrigation_distance"):
				continue
			var distance := int(room.get_meta("irrigation_distance"))+1
			other.set_meta("irrigation_distance",distance)
			queue.append(other)
			outlets[peer] = clampi(5-distance,1,4)
	return outlets

# The shared wall pass recolours every mesh under Sockets.
static func dress_outlets(outlets: Dictionary[RoomSocket,int]) -> void:
	for peer in outlets:
		_threads(peer,Vector3.ZERO,0,outlets[peer])

static var _tile: ShaderMaterial
static var _hall_tile: ShaderMaterial
static var _fibres: StandardMaterial3D

static func hall_tile() -> ShaderMaterial:
	if not _hall_tile:
		_hall_tile = ShaderMaterial.new()
		_hall_tile.shader = preload("res://scripts/expedition/greenhouse_floor.gdshader")
		for key in ["floor_texture","floor_normal","floor_roughness"]:
			_hall_tile.set_shader_parameter(key,tile().get_shader_parameter(key))
	return _hall_tile

static func tile() -> ShaderMaterial:
	if not _tile:
		_tile = P.SURFACE.floor_material("bath").duplicate()
		_tile.set_shader_parameter("floor_tint",Color("73929e"))
		_tile.set_shader_parameter("rough_floor",0.31)
	return _tile

# Branching, tapered strands lie flat and add no navigation geometry.
static func _threads(parent: Node3D, at: Vector3, yaw: float, count: int, length := 5.0) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_normal(Vector3.UP)
	for strand in count:
		var side := 1 if strand%2 == 0 else -1
		var point := Vector3(0,0.026+0.001*strand,0.12)
		var steps := ceili(length*3)
		for step in steps:
			var t := float(step+1)/steps
			var width := Vector3.RIGHT*lerpf(0.046,0.008,t)
			var spread := sin(t*PI)*minf(1.0,length*0.16)
			var bend := 0.36*sin(t*8+yaw)+0.13*sin(step*0.71+strand*2.7)
			var next := Vector3(spread*(bend+side*0.2*strand*sin(t*4+strand)),point.y,t*length)
			for vertex in [point-width,point+width,next+width,point-width,next+width,next-width]:
				surface.add_vertex(vertex)
			point = next
	var threads := MeshInstance3D.new()
	threads.name = "Mycelium"
	threads.mesh = surface.commit()
	if not _fibres:
		_fibres = StandardMaterial3D.new()
		_fibres.albedo_color = Color("c2afac")
		_fibres.roughness = 0.26
		_fibres.cull_mode = BaseMaterial3D.CULL_DISABLED
	threads.material_override = _fibres
	threads.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(threads)
	threads.position = at
	threads.rotation.y = yaw

var infection: int
var wing: ShaderMaterial

static func infection_stage(room: ModularRoom) -> int:
	var distance := int(room.get_meta("irrigation_distance",2))
	if room.get_meta("route_role","") == "arrival" and distance>0:
		return 0
	return clampi(4-distance,0,4)

func _init(room: ModularRoom) -> void:
	infection = infection_stage(room)

func wing_tile() -> ShaderMaterial:
	wing = ShaderMaterial.new()
	wing.shader = WING_SHADER
	for key in ["floor_texture","floor_normal","floor_roughness"]:
		wing.set_shader_parameter(key,tile().get_shader_parameter(key))
	return wing

static func spore_patch(room: ModularRoom, area: Area3D, location: Vector3) -> bool:
	var floor_tile := room.get_node_or_null("Floor") as CSGBox3D
	if not floor_tile or not floor_tile.material is ShaderMaterial or floor_tile.material.shader!=WING_SHADER:
		return false
	var point := room.to_local(location)
	var mat := floor_tile.material as ShaderMaterial
	var key := "shift_center" if mat.has_meta("spore_patch") else "spore_center"
	mat.set_shader_parameter(key,Vector2(point.x,point.z))
	mat.set_meta("spore_patch",true)
	COLONY.sprout(area,Vector3.DOWN*point.y,0.26,point.z)
	return true

func finish_rooms(room: ModularRoom, interior: Node3D, ordinary: bool) -> void:
	if not ordinary and room.grid_size==Vector2i.ONE:
		return
	var finish := FINISH.new()
	room.set_meta("greenhouse_circuit",[finish.sconces,wing] if wing else [finish.sconces])
	for child: Node3D in interior.get_children():
		if child.is_in_group("hall_stalls"):
			finish.stall(child)
	if ordinary and wing:
		finish.dress(room,interior,wing)

func activities(style: String) -> Array:
	match style:
		"storage": return ["sort"]
		"ruins": return ["beds","clinic","seed"]
		"service": return ["filter","valves","repair"]
		"mold": return ["seed","filter","clinic"]
		_: return ["seed","filter","sort"] if infection<2 else ["seed","clinic","beds"]

func _place(key: String, x := 0.0, z := 0.0, yaw := 0.0, factor := 1.0) -> void:
	_fixture("greenhouse/"+key,x,z,SIZES[key]*factor,yaw)
	if not wing:
		return
	var frame := site.get_child(-1) as StaticBody3D
	match key:
		"05_shelf":
			# Model 05 has three clear openings, each 49 cm high.
			var gap := posmod(hash(site.position),6)
			for i in 6:
				if i==gap:
					continue
				var y: float = [0.187,0.751,1.320][i/2]
				var carton := (i+gap)%3==0
				var h := 0.32 if carton else 0.44
				D.prop(frame,"bunker_carton" if carton else "bunker_crate",Vector3(0.407 if i%2 else -0.407,y+h/2-0.965,0),Vector3(0.72,h,0.58))
		"37_fungal_planter","25_cot_infected":
			var bed := key=="25_cot_infected"
			var turn := float(posmod(hash([site.position,x]),628))*0.01
			var height := 0.49 if bed else 0.72
			var size := 0.36 if bed else 0.54+0.19*sin(turn)
			var side := 1.0 if cos(turn)>0 else -1.0
			COLONY.sprout(frame,Vector3(side*0.38,height-SIZES[key].y*factor/2,0),size,turn)
			if not bed and size>0.45:
				COLONY.sprout(frame,Vector3(-side*0.55,0.1,0),0.27,turn+PI)
			COLONY.runners(site,Vector3(x,0,z),0.18*sin(turn))
		"41_pump_valve","18_pump":
			for side in [-1,1]:
				P.part(frame,Vector3(0,0.056-SIZES[key].y/2,side*0.43),Vector3(1.81,0.11,0.1),P.STEEL)
				P.part(frame,Vector3(side*0.86,0.056-SIZES[key].y/2,0),Vector3(0.09,0.11,0.76),Color("927151"))

func _small(key: String, x: float, y: float, z: float, yaw := 0.0) -> void:
	_detail("greenhouse/"+key,Vector3(x,y,z),SIZES[key],yaw)

func _infected(index: int) -> bool:
	return posmod(index+hash([rng.seed,site.position]),4)<infection

# Rows use the parent's 2.25 x 1.36 m clearance and alternate facing.
func _equipment(kind: String, index: int) -> void:
	match kind:
		"seed":
			if index%6==4:
				_place("38_nursery_desk")
			else:
				_place("37_fungal_planter" if _infected(index) else "01_seed_planter",0,0,0,0.99)
		"filter","valves":
			match index%4:
				0: _place("40_filter_valve")
				1: _place("41_pump_valve")
				2:
					_place("13_drum_blue",-0.52)
					_place("14_drum_rust",0.52)
				3: _place("18_pump")
		"sort":
			match index%4:
				0: _place("05_shelf")
				1:
					_place("11_roller")
					_small("44_open_crate" if _infected(index) else "07_shipping_crate",0.29,0.799,0)
				2:
					_place("06_pallet")
					var size: Vector3 = SIZES["07_shipping_crate"]
					var crate := P.solid(site,Vector3(0,0.19+size.y/2,0),size)
					PROP.mount(crate,"greenhouse/07_shipping_crate",Vector3.ZERO,size)
					_small("08_carton",0,0.757,0,0.07)
				3: _place("02_workbench")
		"beds":
			if index%3==1:
				_place("30_footlocker")
				_small("21_gas_mask",-0.18,0.455,0)
				_small("32_mug",0.23,0.455,0)
			else:
				_place("25_cot_infected" if _infected(index) else "48_cot")
		"clinic":
			match index%3:
				0: _place("36_couch")
				1: _place("46_trolley")
				2: _place("27_instrument_table")
		_: super._equipment(kind,index)

# Keep the flat desk and its free front edge for the interactive log and supplies.
func _desk(kind: String, flip: int, torn: bool) -> Dictionary:
	var tool: String
	match kind:
		"seed":
			_place("39_nursery_rack",-flip*1.96,-1.47)
			_place("03_sink",flip*1.96,-1.45)
			_small("04_bucket",flip*1.84,0,-0.46)
			tool = "43_balance"
		"filter","valves":
			_place("17_filter",-flip*1.97,-1.36)
			_place("15_cylinder",flip*1.88,-1.21)
			tool = "16_valve"
		"sort":
			_place("06_pallet",flip*1.96,-1.05)
			_small("44_open_crate",flip*1.96,0.19,-1.05)
			_place("11_roller",-flip*1.96,-0.8,PI/2)
			tool = "12_dial_scale"
		"clinic","beds":
			_place("28_medicine_cabinet" if kind=="clinic" else "22_locker",-flip*1.91,-1.49)
			_place("25_cot_infected" if _infected(0) else "48_cot",flip*1.95,-0.77,PI/2)
			tool = "47_microscope" if kind=="clinic" else "31_lantern"
		_: return super._desk(kind,flip,torn)
	_fixture("custom_workbench",0,-0.23,Vector3(2.26,0.94,0.97))
	_small(tool,flip*0.59,0.94,-0.37,rng.randf_range(-0.15,0.15))
	if wing:
		match kind:
			"beds","clinic":
				_small("29_medkit" if kind=="clinic" else "45_respirator",0,0.94,-0.48)
			"sort":
				_small("07_shipping_crate",-flip*1.94,0.799,-1.23,PI/2)
				_small("08_carton",-flip*1.94,0.799,-0.37,PI/2)
			"seed":
				_small("32_mug",0,0.94,-0.56)
	return {"height":0.94,"scraps":"damaged" if torn else "utility"}

func _side_bay(kind: String, flip: int, torn: bool) -> void:
	site.set_meta("side_bay",true)
	match kind:
		"seed":
			for i in [-1,0,1]:
				_place("37_fungal_planter" if _infected(i) else "01_seed_planter",i*1.66,-0.48,PI/2)
		"filter","valves":
			if torn:
				site.set_meta("shower",true)
				_place("24_shower",0,-1.21)
				_place("22_locker",-flip*2.08,-1.29)
				_place("03_sink",flip*2.06,-1.37)
				if wing:
					_small("04_bucket",flip*2.08,0,-0.58)
					_small("21_gas_mask",flip*2.06,1.43,-1.86)
			else:
				_place("41_pump_valve",0,-0.39)
				_place("40_filter_valve",flip*1.94,-1.31)
				_place("13_drum_blue",-flip*1.93,-1.45)
				_small("19_elbow",-flip*1.89,0,-0.52)
				if infection>0:
					if wing:
						COLONY.runners(site,Vector3(-flip*1.89,0,-0.52),flip*0.62)
					else:
						_threads(site,Vector3(-flip*1.89,0,-0.52),flip*0.7,infection,2.4)
		"clinic":
			_place("35_screen",0,-1.6)
			_place("36_couch",0,-0.49)
			_place("34_exam_lamp",flip*1.69,-0.67,flip*PI/2)
			_place("27_instrument_table",-flip*1.91,-0.85)
		"beds":
			for i in [-1,1]:
				_place("25_cot_infected" if i==flip and infection>0 else "48_cot",i*1.55,-0.6,PI/2)
			_place("30_footlocker",0,-1.25)
			_small("31_lantern",-0.24,0.455,-1.25)
			_small("33_can",0.21,0.455,-1.24)
		"sort":
			for i in [-1,1]:
				_place("11_roller",i,-0.77)
			_small("07_shipping_crate",-flip*1.33,0.799,-0.77)
			_small("44_open_crate",flip*0.54,0.799,-0.77)
			if wing:
				_small("08_carton",flip*1.49,0.799,-0.77,-0.08)
				_small("08_carton",-flip*1.33,1.366,-0.77,0.05)
		_:
			super._side_bay(kind,flip,torn)
			return
	if torn:
		D.litter(site,Vector3(-0.81,0.005,1.28),"damaged",rng,2)

func _wall_unit(kind: String, index: int) -> void:
	match kind:
		"seed": _place("39_nursery_rack")
		"filter","valves":
			if index%2==0:
				_place("03_sink",-0.47)
				_small("04_bucket",0.43,0,0)
			else:
				_place("14_drum_rust",-0.5)
				_small("20_fusebox",0.43,1.12,-0.19)
		"sort":
			if index%2==0:
				_place("05_shelf")
			else:
				_place("07_shipping_crate",-0.49)
				_small("09_rope_coil",-0.49,0.567,0)
				_place("08_carton",0.43)
				_small("10_forms",0.43,0.449,0,0.13)
		"clinic":
			_place("28_medicine_cabinet",-0.33)
			_small("29_medkit",0.59,0,0)
		"beds":
			_place("23_bench")
			_small("26_pillow",-0.43,0.515,0)
			_small("45_respirator",0.39,0.515,0)
		_: super._wall_unit(kind,index)

func _strip(parent: Node3D, pos: Vector2, yaw: float, kind: String, anchor: Vector2, index: int) -> void:
	_start_site(parent,pos,yaw,kind)
	site.set_meta("wall_anchor",anchor)
	site.set_meta("narrow",true)
	_wall_unit(kind,index)
	for child: Node3D in site.get_children():
		child.position.z -= 0.52

func landmark(center: Node3D, large: bool) -> void:
	if large:
		P.solid(center,COLONY.COCOON+Vector3.UP*1.53,Vector3(1.92,3.06,1.92)).name = "Cocoon"
		_research_bays(center)
		COLONY.build(center)
	else:
		_cocoon(center)
	_drain(center)
	for x in [-6.0,6.0]:
		for z in [-8.0,13.0]:
			site = Node3D.new()
			center.add_child(site)
			site.position = Vector3(x,0,z)
			site.rotation.y = PI if z>0 else 0.0
			for i in 4:
				if i==0 and z<0:
					_place("40_filter_valve",-2.22,-0.6)
					_place("13_drum_blue",-2.22,0.6)
					continue
				var colonized: bool = z<0 or i>0
				_place("37_fungal_planter" if colonized else "01_seed_planter",(i-1.5)*1.48,0,PI/2,1.22)
			if not large:
				_threads(center,site.position,atan2(-x,-z),6,site.position.length())
			for side in [-1,1]:
				P.part(site,Vector3(side*2.99,0.011,0),Vector3(0.1,0.012,3.55),Color("b78c50"))
				P.part(site,Vector3(side*2.93,1.47,0),Vector3(0.065,2.94,0.065),P.STEEL)
			P.part(site,Vector3(0,2.94,0),Vector3(5.93,0.08,0.08),P.STEEL)
			P.part(site,Vector3(0,2.8,0),Vector3(0.055,0.28,0.055),P.STEEL)
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(0,2.7,0)
			lamp.light_color = Color("e6a3ff")
			lamp.omni_range = 6.5
			lamp.set_meta("phytolamp",true)
			site.add_child(lamp)

# The 84 m hall has space for two side banks and a clear 6 m cross at the drain.
func _research_bays(center: Node3D) -> void:
	site = center
	_place("37_fungal_planter",5.15,5.75,PI/2,1.22)
	_place("37_fungal_planter",7.84,5.75,PI/2,1.22)
	var pier := P.solid(center,Vector3(6.5,2.1,5.75),Vector3(1.2,4.2,1.2))
	pier.name = "Pier04"
	var concrete := WallMaterialLibrary.get_material("wall_shared_concrete_panel",false)
	P.part(pier,Vector3.ZERO,Vector3(1.2,4.2,1.2),Color("746e63")).material_override = concrete
	var paint := concrete.duplicate() as StandardMaterial3D
	paint.albedo_color = Color("649e99")
	P.part(pier,Vector3(0,-0.87,0),Vector3(1.22,2.46,1.22),Color("346060")).material_override = paint
	for h in [-1.97,0.42,1.96]:
		P.part(pier,Vector3.UP*h,Vector3(1.26,0.11,1.26),P.STEEL)
	for i in 4:
		var angle := i*PI/2
		var plate := P.label(pier,Vector3(0,1.42,0.617).rotated(Vector3.UP,angle),"04",56)
		plate.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		plate.rotation.y = angle
		plate.outline_size = 0
		plate.font_size = 63
	# The nursery desk faces the open crossing, clear of the clue at (-8,4).
	_place("38_nursery_desk",-6.45,7.1,PI)
	_place("39_nursery_rack",-8.52,7.45,PI)
	_place("01_seed_planter",-4.49,7.15,PI/2)
	_place("30_footlocker",-7.91,6.52)
	_small("31_lantern",-7.69,0.455,6.5)
	_small("21_gas_mask",-8.13,0.455,6.49,-0.15)
	# Pilgrims' beds and the sample station sit outside the loop around the cocoon.
	_place("48_cot",-12.3,5.25)
	_place("25_cot_infected",-12.3,8.35)
	_place("30_footlocker",-13.01,6.8,PI/2)
	_small("45_respirator",-13.01,0.455,6.61,PI/2)
	_small("32_mug",-13.01,0.455,7.06)
	_place("35_screen",-13.92,7.92,PI/2)
	_place("02_workbench",12.84,-7.41)
	_place("46_trolley",11.33,-6.18,PI/2)
	_place("44_open_crate",13.15,-6.06)
	_place("39_nursery_rack",14.56,-6.53,-PI/2)
	for side: int in [-1,1]:
		var x := side*13.2
		var z := side*6.45
		_place("37_fungal_planter",x,z,PI/2)
		_place("40_filter_valve",x+side*1.45,z-0.7,-side*PI/2,1.24)
		_place("17_filter",x+side*1.45,z+1.02,-side*PI/2,1.24)
		_place("41_pump_valve",x-side*1.2,z,-side*PI/2)
		_place("01_seed_planter",x,z+side*2.52,PI/2)
		_place("37_fungal_planter",x,z-side*2.52,PI/2)
		for h in [0.24,0.51]:
			P.part(center,Vector3(x+side*0.68,h,z),Vector3(0.13,0.13,7.06),Color("90563a") if h<0.4 else P.STEEL)
		for end in [-1,1]:
			P.handrail(center,Vector3(x-side*0.55,0,z+end*2.48-1.08),2.16,0)

func _drain(center: Node3D) -> void:
	P.part(center,Vector3(0,0.009,0),Vector3(2.4,0.012,2.4),Color("182123"))
	for i in 14:
		P.part(center,Vector3(0,0.017,i*0.17-1.105),Vector3(2.4,0.01,0.065),P.STEEL)
	for side in [-1,1]:
		P.part(center,Vector3(side*1.18,0.019,0),Vector3(0.08,0.016,2.4),Color("8a6852"))

# Woven shell off the two travel axes. Its interior stays hidden.
func _cocoon(center: Node3D) -> void:
	var body := P.solid(center,Vector3(-4.65,1.53,-4.2),Vector3(1.92,3.06,1.92))
	body.name = "Cocoon"
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for strand in 68:
		var last := Vector3.ZERO
		var edge := Vector3.ZERO
		var phase := strand*2.4
		var twist := 2.3 if strand%2==0 else -2.3
		var color := Color("ceb099").lerp(Color("796055"),0.5+0.45*sin(phase))
		surface.set_color(color)
		for j in 33:
			var t := j/32.0
			var angle := phase+twist*t+0.13*sin(phase+9*t)
			var radius := (1.13-0.51*t)*pow(sin(PI*t),0.66)+0.04*sin(phase+6*t)
			var normal := Vector3(cos(angle),0,sin(angle))
			var p := normal*radius+Vector3(0.17*t*t,t*3.06-1.53,0)
			var width := normal.cross(Vector3.UP)*0.117
			if j>0:
				surface.set_normal((normal+Vector3.UP*(t-0.42)).normalized())
				for v in [last-edge,last+edge,p+width,last-edge,p+width,p-width]:
					surface.add_vertex(v)
			last = p
			edge = width
	var shell := MeshInstance3D.new()
	shell.mesh = surface.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shell.material_override = mat
	body.add_child(shell)
	_threads(center,Vector3(-4.65,0,-4.2),atan2(4.65,4.2),5,6.3)
