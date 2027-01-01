extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
const S := preload("res://scripts/building/base_surface.gd")
const FINISH := ["wall_base_hallway_teal_1","wall_shared_concrete_panel","wall_shared_utility_pipes"]
const NAMES := ["Почтовый проход","Выдача тары","Трубный переход","Очередь в прачечную","Приём макулатуры","Хозяйственный ход"]
const PROP:=preload("res://scripts/visual/prop_visual.gd")
const PAINT := [Color("4c9686"),Color("c69d49"),Color("a44e38")]

# Expand only seams that do not bisect a multi-cell room. Keep the lift at zero.
static func build(site: ExpeditionSector, rooms: Array[ModularRoom], seed_value: int) -> Array[Rect2]:
	var moves := {}
	for room in rooms: moves[room] = Vector3.ZERO
	for axis in 2:
		var seams := {}
		var districts := {}
		var locked := {}
		for block in rooms:
			for occupied in block.occupied_cells:
				districts[occupied] = block.get_meta("district",0)
		for room in rooms:
			for cell in room.occupied_cells:
				var cut: int = cell[axis]
				var next := cell+Vector2i(1-axis,axis)
				if room.occupied_cells.has(next):
					seams[cut] = 0
					locked[cut] = true
				elif not seams.has(cut):
					seams[cut] = [0.0,0.0,3.6,4.5,6.0,9.0][posmod(hash([seed_value,axis,cut]),6)]
				if districts.has(next) and districts[cell] != districts[next] and not locked.has(cut):
					seams[cut] = [9.0,13.5,18.0][posmod(hash([seed_value,axis,cut,"span"]),3)]
		for room in rooms:
			if room.occupied_cells.is_empty(): continue
			var index: int = room.occupied_cells[0][axis]
			var delta := 0.0
			for cut in range(mini(0,index),maxi(0,index)):
				delta += float(seams.get(cut,0))*signi(index)
			moves[room] += (Vector3.RIGHT if axis==0 else Vector3.BACK)*delta
	var links := []
	var seen := {}
	for room in rooms:
		for socket in room.get_sockets():
			var peer := socket.connected_to
			if not peer or seen.has(peer): continue
			seen[socket] = true
			links.append([socket,peer])
			for marker in site.get_children():
				if marker is Marker3D and marker.global_position.distance_to(socket.global_position)<0.1:
					marker.global_position += moves[room]
	for room in rooms: room.position += moves[room]
	var zones: Array[Rect2] = []
	var lengths := {"direct":0,"vestibule":0,"corridor":0,"long":0}
	site.generation_stats["connection_types"] = lengths
	for link in links:
		var a: RoomSocket = link[0]
		var b: RoomSocket = link[1]
		var from := site.nav_region.to_local(a.global_position)
		var to := site.nav_region.to_local(b.global_position)
		if from.distance_to(to)<2:
			lengths.direct += 1
			continue
		var mid := (from+to)*0.5
		mid.y = 0
		var length := from.distance_to(to)
		var connection := "vestibule" if length<6 else ("long" if length>13 else "corridor")
		lengths[connection] += 1
		var width: float = [4.6,5.6,3.6,10.4][a.socket_type]
		var part := Node3D.new()
		part.name = "Passage%d"%zones.size()
		part.position = mid
		if absf(from.x-to.x)>absf(from.z-to.z): part.rotation.y = PI/2
		site.nav_region.add_child(part)
		var use:=posmod(hash([seed_value,mid]),NAMES.size())
		var variant := use%3
		var owner_room := a.get_parent().get_parent() as ModularRoom
		if owner_room:
			var anchors: Array = owner_room.get_meta("passage_lamps",[])
			for offset in ([-length*0.24,length*0.24] if length>=13 else [0.0]):
				var side:=1.0 if offset>0 else -1.0
				var basis:=part.global_basis*Basis(Vector3.UP,-side*PI/2)
				anchors.append({"at":part.to_global(Vector3(side*(width/2-0.14),2.04,offset)),"basis":basis})
			owner_room.set_meta("passage_lamps",anchors)
		var title := "%s №%02d"%[NAMES[use],zones.size()+1]
		if length<6: title = "Тамбур"
		site.passage_titles.append(title)
		for socket in [a,b]: socket.set_meta("passage",title)
		var size := Vector3(width+0.24,0.5,length)
		P.solid(part,Vector3.DOWN*0.25,size)
		var deck := P.part(part,Vector3.DOWN*0.25,size,P.STEEL)
		deck.material_override = S.floor_material(["hall","storage","workshop"][variant])
		deck.visibility_range_end = 0
		for side in [-1,1]:
			P.wall(part,Vector3(side*(width/2+0.12),1.6,0),Vector3(0.24,3.2,length),FINISH[variant],true)
			P.part(part,Vector3(side*(width/2-0.25),0.007,0),Vector3(0.12,0.01,length-0.3),PAINT[variant])
			if length>=9.0 and side==1 and posmod(hash([seed_value,mid,"sign"]),4)==0:
				var sign_text := title.replace(" №", "\n№")
				var plaque := P.plaque(part, Vector3(side * width / 2, 2.25, side * (length / 2 - 1.8)), Vector3(-side, 0, 0), sign_text, 3.0, part)
				if plaque != null:
					plaque.set_meta("passage_sign", true)
		if length >= 6.0:
			_dress(part,use,width,length)
		else:
			# Short vestibules have a clear centre for a loaded squad.
			for side in [-1,1]:
				P.part(part,Vector3(side*(width/2-0.035),1.45,0),Vector3(0.07,2.9,0.32),PAINT[variant])
		var span := part.global_basis*Vector3(width,0,length)
		zones.append(Rect2(Vector2(part.global_position.x,part.global_position.z)-Vector2(span.x,span.z)*0.5,Vector2(span.x,span.z)).abs())
	return zones

static func _dress(part:Node3D,use:int,width:float,length:float) -> void:
	var edge:=width/2
	var side:=edge-0.18
	match use:
		0:
			for z in [-1.4,1.4]:
				_post(part,side,z)
			for i in 5:
				P.part(part,Vector3(edge-0.8-i*0.12,0.016+i*0.003,-0.9+i*0.4),Vector3(0.22,0.01,0.15),P.IVORY).rotation.y=i*1.7
		2:
			for h in [0.43,0.75,1.07]:
				P.part(part,Vector3(side,h,0),Vector3(0.19,0.19,length-0.24),Color("804c39") if h<1 else P.STEEL)
			P.part(part,Vector3(side-0.12,0.75,0),Vector3(0.12,1.1,0.12),P.STEEL)
			P.part(part,Vector3(side-0.42,0.012,0.7),Vector3(0.63,0.01,1.72),Color("313831"))
		_:
			var model:String={1:"bunker_carton",3:"custom_bench",4:"bunker_shelf",5:"bunker_footlocker"}[use]
			var height:float={1:0.62,3:0.8,4:1.85,5:0.55}[use]
			var run:=2.2 if use in [3,4] else 0.96
			for i in (3 if length>12 else 2):
				var at:=Vector3(edge-0.46,height/2,(i-(1.0 if length>12 else 0.5))*2.8)
				var size:=Vector3(0.78,height,run)
				PROP.facing(part,model,at,size,Vector3.LEFT)
				P.solid(part,at,size)
				if use==4 or use==5:
					PROP.mount(part,"bunker_papers" if use==4 else "bunker_rope",at+Vector3.UP*(height/2+0.055),Vector3(0.41,0.11,0.42))
			if use==3:
				PROP.mount(part,"bunker_mug",Vector3(edge-0.44,0.085,0.65),Vector3(0.16,0.17,0.15))

static func _post(part:Node3D,x:float,z:float) -> void:
	var bank:=Node3D.new()
	part.add_child(bank)
	bank.position=Vector3(x,1.45,z)
	bank.rotation.y=PI/2
	P.mailboxes(bank,Vector3.ZERO,1)
