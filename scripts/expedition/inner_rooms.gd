extends RefCounted

const HISTORY := preload("res://scripts/expedition/interior_history.gd")
const PROGRAM := preload("res://scripts/expedition/worksite_plan.gd")
const P := preload("res://scripts/expedition/interior_parts.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
const PURPOSES:={"sort":"Приём белья","dispatch":"Дежурная","clinic":"Перевязочная","repair":"Ремонт обуви","beds":"Ночлежка","sew":"Швейная","canteen":"Раздача","valves":"Водомерная","guard":"Вахта","filter":"Сушильная","cast":"Формовочная","freeze":"Холодильная","seed":"Семенной склад"}
const EDGE := 20.7
const HALF_DOOR := 1.75
const KEEP_FREE := [Vector2(8,-7),Vector2(-9.5,9.5),Vector2(-8,10),Vector2(10.5,6.5),Vector2(-7,-2.8),Vector2(-9,12),Vector2(-11,12),Vector2(-7,12),Vector2(13.8,13),Vector2(13.8,10)]

var condition: Dictionary
var palette_key: String
var parent: Node3D
var finish: String
var wet_tile: ShaderMaterial
var doors: Array[Rect2] = []
var targets: Array[Vector3] = []
var zones: Array[Dictionary] = []
var corridors: Array[Rect2] = []

func _wall(a: Vector2, b: Vector2) -> void:
	var mid := (a+b)*0.5
	var span := (b-a).abs()
	P.wall(parent,Vector3(mid.x,1.25,mid.y),Vector3(maxf(span.x,0.21),2.5,maxf(span.y,0.21)),finish)

# Quantize to as many as eight legal centres. Short walls get fewer.
static func _slot(rng: RandomNumberGenerator, low: float, high: float) -> float:
	var steps := clampi(floori((high-low)/0.65),0,7)
	if steps == 0:
		return (low+high)*0.5
	return lerpf(low,high,float(rng.randi_range(0,steps))/steps)

func _opening(a: Vector2, b: Vector2, center: Vector2) -> void:
	var along := (b-a).normalized()
	_wall(a,center-along*HALF_DOOR)
	_wall(center+along*HALF_DOOR,b)
	var normal := along.orthogonal()
	var size := along.abs()*3.5+normal.abs()*5.6
	doors.append(Rect2(center-size/2,size))
	for side: int in [-1,1]:
		var p := center+normal*side*1.75
		targets.append(Vector3(p.x,0.1,p.y))
	for side: int in [-1,1]:
		var jamb := center+along*side*HALF_DOOR
		P.part(parent,Vector3(jamb.x,1.22,jamb.y),Vector3(0.23,2.44,0.23),P.STEEL)

func _floor(a: Vector2, b: Vector2, material: String) -> void:
	var mid := (a+b)*0.5
	var size := (a-b).abs()
	parent.get_parent().get_meta("sight_rooms").append([parent,Rect2(a,b-a).abs()])
	var tile := P.part(parent,Vector3(mid.x,-0.007,mid.y),Vector3(size.x,0.02,size.y),P.STEEL)
	tile.material_override = wet_tile if wet_tile else SURFACE.floor_material(material)
	if wet_tile:
		tile.set_instance_shader_parameter("wing_rect", Vector4(mid.x,mid.y,size.x*0.5,size.y*0.5))
	else:
		HISTORY.tint(tile,size,condition.wear,palette_key,1.0 if material=="hall" else 3.0)
	tile.visibility_range_end = 0

func _safe(outline: PackedVector2Array) -> bool:
	for i in range(1,outline.size()):
		for point: Vector2 in KEEP_FREE:
			if Geometry2D.get_closest_point_to_segment(point,outline[i-1],outline[i]).distance_to(point)<1.65:
				return false
	return true

static func _finish_for(activity: String, style: String) -> String:
	var floor_kind := "workshop" if activity in ["valves","repair","sew"] else ("storage" if activity in ["guard","sort"] else "living")
	if activity in ["clinic","filter"]:
		floor_kind = "bath"
	elif activity=="canteen":
		floor_kind = "kitchen"
	if style in ["ruins","mold","cold"]:
		floor_kind = {"ruins":"ruins","mold":"bath","cold":"cold"}[style]
	return floor_kind

func build(room: ModularRoom, interior: Node3D, rng: RandomNumberGenerator, style: String, wall_kind: String, activities: Array) -> void:
	parent = interior
	room.set_meta("sight_rooms",[])
	finish = wall_kind
	var first := rng.randi_range(0,3)
	var count := rng.randi_range(3,4) if style in ["gallery","ruins"] else 4
	if style=="gallery" and count==3:
		first = 1 # The remaining north-west corner takes the public kiosk.
	for index in count:
		var corner := (index+first)%4
		var sign2 := Vector2(1 if corner&1 else -1,1 if corner&2 else -1)
		var activity: String = activities[index%mini(3,activities.size())]
		condition = HISTORY.condition(activity,rng.seed,corner)
		palette_key = str(rng.seed)+"/"+str(corner)
		var profile := PROGRAM.select_profile(rng.seed,corner,activity,style,room.get_meta("floor_biome",""),PURPOSES)
		var divided: bool = profile.layout in ["pair","passage"]
		# Two existing exterior walls close each outline. Leave both main axes clear.
		var outline: PackedVector2Array
		var start: Vector2
		var step: Vector2
		for attempt in 25:
			start = Vector2(rng.randi_range(3,5),rng.randi_range(3,5)) if rng.randf()<0.72 else Vector2(rng.randi_range(4,9),rng.randi_range(4,9))
			step = Vector2.ZERO
			if profile.shape=="notch" or (profile.shape=="any" and rng.randf()<0.54):
				step = Vector2(rng.randi_range(3,5),rng.randi_range(3,5))
			if divided:
				var axis := 1 if sign2.y<0 else 0
				start[axis] = minf(start[axis],5.0)
				step[axis] = minf(step[axis],8.0-start[axis])
			if attempt==24:
				start = Vector2(4,4)
				step = Vector2.ZERO
			var bend := start+step
			outline = PackedVector2Array([Vector2(EDGE,start.y)*sign2,Vector2(bend.x,start.y)*sign2,bend*sign2,Vector2(start.x,bend.y)*sign2,Vector2(start.x,EDGE)*sign2])
			if _safe(outline):
				break
		var split := sign2.y<0 and divided
		# The south half has fixed encounter markers, so divide it across X.
		var side_room := sign2.y>0 and divided
		var cross_access: bool = divided or profile.layout=="through"
		var corridor: bool = split and profile.layout=="passage"
		# A door can sit at either end of the usable span. Leave space for both jambs.
		var low := maxf(start.x+step.x+2.7,15.0 if side_room else 0.0)
		var entry := Vector2(_slot(rng,low,EDGE-2.7),start.y)*sign2
		_opening(outline[0],outline[1],entry)
		if step.x>0:
			_wall(outline[1],outline[2])
			_wall(outline[2],outline[3])
		if cross_access:
			var side_entry := 13.35 if corridor else _slot(rng,maxf(start.y+step.y+2.7,15.5 if split else 0.0),EDGE-2.7)
			_opening(outline[3],outline[4],Vector2(start.x,side_entry)*sign2)
		else:
			_wall(outline[3],outline[4])
		var normal:=Vector3(0,0,-sign2.y)
		var jamb:=Vector3(entry.x+sign2.x*2.18,1.94,entry.y)+normal*0.25
		var lights:Array=room.get_meta("lamp_anchors",[])
		lights.append({"at":jamb,"kind":"wall","yaw":atan2(normal.x,normal.z)})
		room.set_meta("lamp_anchors",lights)
		var purpose:String=PURPOSES.get(activity,"Подсобная")
		if activity in ["clinic","dispatch","repair","guard"] or posmod(hash([rng.seed,corner,"sign"]),5)==0:
			P.plaque(parent,Vector3(entry.x-sign2.x*2.65,1.75,entry.y)+normal*0.12,normal,purpose,1.62)
		var floor_kind := _finish_for(activity,style)
		var annex_floor := _finish_for(profile.annex,style)
		var cut := (11.45 if corridor else 12.6) if split else EDGE
		var side_cut := (12.2 if sign2.x>0 else 13.1) if side_room else EDGE
		_floor((start+Vector2(step.x,0))*sign2,Vector2(side_cut,cut)*sign2,floor_kind)
		if side_room:
			_opening(Vector2(side_cut,start.y)*sign2,Vector2(side_cut,EDGE)*sign2,Vector2(side_cut,_slot(rng,15.5,18.0))*sign2)
			_floor(Vector2(side_cut,start.y)*sign2,Vector2(EDGE,EDGE)*sign2,annex_floor)
		if step.x>0:
			_floor((start+Vector2(0,step.y))*sign2,Vector2(start.x+step.x,cut)*sign2,floor_kind)
		# A runner ties the seating together without putting obstacles on the route.
		if activity in ["dispatch","beds","canteen"] and style=="gallery":
			var span := Vector2(side_cut,cut)-start-step
			var center := (start+step+span/2)*sign2
			var size := Vector3(span.x*0.68,0.008,1.86) if span.x>=span.y else Vector3(1.86,0.008,span.y*0.68)
			var tint := Color("754838") if activity=="canteen" else Color("495d58")
			P.part(parent,Vector3(center.x,0.009,center.y),size,tint)
			P.part(parent,Vector3(center.x,0.017,center.y),size-Vector3(0.18,0,0.18),Color("b8a47a"))
			P.part(parent,Vector3(center.x,0.025,center.y),size-Vector3(0.27,0,0.27),tint)
		if split:
			_opening(Vector2(start.x,cut)*sign2,Vector2(EDGE,cut)*sign2,Vector2(_slot(rng,14.5,18),cut)*sign2)
			if corridor:
				var end := 15.25
				var origin := Vector2(start.x,cut)*sign2
				var opposite := Vector2(EDGE,end)*sign2
				corridors.append(Rect2(origin,opposite-origin).abs())
				_floor(origin,opposite,"hall")
				_opening(Vector2(start.x,end)*sign2,opposite,Vector2(start.x+3.2,end)*sign2)
				for z in [cut+0.18,end-0.18]:
					P.part(parent,Vector3(sign2.x*(start.x+EDGE)/2,0.015,sign2.y*z),Vector3(EDGE-start.x,0.012,0.09),Color("a08852"))
			_floor(Vector2(start.x,15.25 if corridor else cut)*sign2,Vector2(EDGE,EDGE)*sign2,annex_floor)
		if not wet_tile:
			HISTORY.traces(parent,Vector3(entry.x,0.018,entry.y+sign2.y*1.45),sign2.y,condition.incident,condition.wear,rng.seed,activity)
		zones.append({"incident":condition.incident,"wear":condition.wear,"profile":profile,"side":sign2,"start":start,"step":step,"cut":cut,"side_cut":side_cut,"activity":activity,"entry":entry,"corridor":corridor})
	room.set_meta("inner_corridors",corridors)
	room.set_meta("inner_zones",zones)
	room.set_meta("inner_doors",doors)
	room.set_meta("inner_targets",targets)


# Shift both halves of a joined standard wall together, after the floor graph is fixed.
static func shift_links(rooms: Array[ModularRoom], seed_value: int, sector: Node3D) -> int:
	var count := 0
	var obstacles := {}
	for room in rooms:
		if room.room_id!="room_template_1x1" or not room.has_meta("inner_zones"):
			continue
		for socket in room.get_sockets():
			var peer := socket.connected_to
			if not peer or socket.has_meta("offset"):
				continue
			var other := peer.get_parent().get_parent() as ModularRoom
			if not other or other.room_id!="room_template_1x1" or not other.has_meta("inner_zones"):
				continue
			var key := hash([seed_value,room.get_center_cell(),socket.name])
			var old := socket.global_position
			var shift := Vector3.ZERO
			# Try eight discrete offsets in a seeded, non-repeating order.
			for i in 8:
				var slot := posmod(key+i*5,8)
				var offset: float = [-12.0,-7.0,-2.6,-1.1,1.1,2.6,7.0,12.0][slot]
				var candidate := socket.global_basis.x * offset
				if _clear(room,old,old+candidate,obstacles) and _clear(other,old,old+candidate,obstacles):
					shift = candidate
					break
			if shift.length()<0.5:
				continue
			for node in sector.get_children():
				if node is Marker3D and node.global_position.distance_to(old)<0.1:
					node.global_position += shift
			_move_opening(room,socket,shift)
			_move_opening(other,peer,shift)
			count += 1
	return count

static func _clear(room: ModularRoom, old: Vector3, at: Vector3, cache: Dictionary) -> bool:
	var p := room.to_local(at)
	var start := room.to_local(old)
	var center := Vector2(p.x,p.z)
	var inward := Vector2(-signf(p.x),0) if absf(p.x)>absf(p.z) else Vector2(0,-signf(p.z))
	# Require a continuous path back to the original aisle, not just an empty doorway.
	var rect := Rect2(center+inward*2.2-Vector2.ONE*1.85,Vector2.ONE*3.7)
	var lane := Rect2(Vector2(start.x,start.z)+inward*2.2,Vector2.ZERO).expand(center+inward*2.2).grow(0.95)
	if not cache.has(room):
		var boxes: Array[Rect2] = []
		var inv := room.global_transform.affine_inverse()
		for node in room.get_node("FunctionalInterior").find_children("*","CollisionShape3D",true,false):
			var shape := node as CollisionShape3D
			if shape.disabled or not shape.shape is BoxShape3D: continue
			var size := (shape.shape as BoxShape3D).size
			var box := inv*shape.global_transform*AABB(-size/2,size)
			if box.end.y>0.08 and box.position.y<2.0:
				boxes.append(Rect2(box.position.x,box.position.z,box.size.x,box.size.z))
		cache[room] = boxes
	for box: Rect2 in cache[room]:
		if rect.intersects(box) or lane.intersects(box): return false
	return true

static func _move_opening(room: ModularRoom, socket: RoomSocket, shift: Vector3) -> void:
	var prefix := "Walls/"+str(socket.name).trim_prefix("Socket")+"_"
	var horizontal := absf(socket.position.z)>absf(socket.position.x)
	var axis := Vector3.AXIS_X if horizontal else Vector3.AXIS_Z
	var distance := (room.global_basis.inverse()*shift)[axis]
	for suffix in (["L","R"] if horizontal else ["T","B"]):
		var panel := room.get_node(prefix+suffix) as CSGBox3D
		panel.size[axis] -= signf(panel.position[axis])*distance
		panel.position[axis] += distance/2
	var lintel := room.get_node(prefix+"Lintel") as CSGBox3D
	lintel.position[axis] += distance
	socket.global_position += shift
	socket.set_meta("offset",distance)
