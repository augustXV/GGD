extends RefCounted

const P:=preload("res://scripts/expedition/interior_parts.gd")
const S:=preload("res://scripts/building/base_surface.gd")
const WORK:=preload("res://scripts/expedition/worksite_layout.gd")
const PROP:=preload("res://scripts/visual/prop_visual.gd")
const USES:=[
	["Приёмная домоуправления","dispatch","sort","hall"],
	["Комната матери и ребёнка","beds","clinic","living"],
	["Ремонт спецодежды","sew","sort","workshop"],
	["Обеденная смены","canteen","canteen","kitchen"],
	["Кладовая дворника","sort","repair","storage"],
	["Пост дежурного слесаря","repair","valves","workshop"]
]

# A sealed socket can open into a side wing. The original grid and its links stay intact.
static func build(site: ExpeditionSector, rooms: Array[ModularRoom], seed_value:int) -> void:
	var occupied:Array=site.room_bounds.values()+site.passages
	for title in ["BetonBath","Archive"]:
		var hall:=site.nav_region.get_node_or_null(title) as Node3D
		if hall: occupied.append(Rect2(Vector2(hall.global_position.x,hall.global_position.z)-Vector2(42,42),Vector2(84,84)))
	for room in rooms:
		if room==site._landmark or room.has_meta("community_id") or room.room_id!="room_template_1x1": continue
		var rng:=RandomNumberGenerator.new()
		rng.seed=hash([seed_value,room.get_center_cell(),"wings"])
		var sockets:=room.get_sockets()
		var first:=rng.randi_range(0,sockets.size()-1)
		# Outer branches favour asymmetric double wings. Leave deliberate gaps.
		var role: String = room.get_meta("route_role","passage")
		var wanted:=2 if rng.randf()<(0.75 if role=="branch" else 0.32) else 1
		if role=="junction" and rng.randf()<0.55: continue
		for i in sockets.size():
			var socket:RoomSocket=sockets[(i+first)%sockets.size()]
			if socket.is_connected or not is_instance_valid(socket.wall_plug_node): continue
			var right:=socket.global_basis.x
			var ahead:=socket.get_outward_direction()
			var base:=socket.global_position
			base.y=room.global_position.y
			var left:=rng.randf_range(4.5,8)
			var end:=rng.randf_range(9,17)
			if rng.randf()<0.5:
				var swap:=left
				left=end
				end=swap
			var long_wing := role=="branch" and rng.randf()<0.50
			for depth:float in [rng.randf_range(19,26) if long_wing else rng.randf_range(11,18),9.5,6.8]:
				var a:=base-right*left
				var b:=base+right*end+ahead*depth
				var rect:=Rect2(Vector2(a.x,a.z),Vector2(b.x-a.x,b.z-a.z)).abs()
				var free:=true
				for box:Rect2 in occupied:
					if box==site.room_bounds[room]: continue
					if box.grow(0.75).intersects(rect):
						free=false
						break
				if not free: continue
				var wing:=Node3D.new()
				wing.name="SideWing%d"%i
				room.add_child(wing)
				wing.global_transform=Transform3D(socket.global_basis,base)
				socket._set_plug_active(false)
				socket.set_meta("side_wing",true)
				var use:Array=USES[rng.randi_range(0,USES.size()-1)]
				furnish(wing,room,left,end,depth,use,rng)
				occupied.append(rect)
				site.wing_bounds[rect]=room
				site.wing_titles[rect]=use[0]
				site.sight_rooms[room].append(rect)
				wanted-=1
				break
			if wanted==0: break
	site.generation_stats["side_wings"]=site.wing_bounds.size()

static func furnish(wing:Node3D,room:ModularRoom,left:float,end:float,depth:float,use:Array,rng:RandomNumberGenerator) -> void:
	var width:=left+end
	var middle:=(end-left)*0.5
	var deck:=Vector3(width,0.5,depth)
	var at:=Vector3(middle,-0.25,-depth/2)
	P.solid(wing,at,deck)
	var floor_mesh:=P.part(wing,at,deck,P.STEEL)
	floor_mesh.material_override=S.floor_material(use[3])
	floor_mesh.visibility_range_end=0
	var finish:="wall_base_hallway_teal_1" if use[3] in ["hall","living","kitchen"] else "wall_shared_concrete_panel"
	for x:float in [-left,end]:
		P.wall(wing,Vector3(x,1.6,-depth/2),Vector3(0.24,3.2,depth),finish,true)
	P.wall(wing,Vector3(middle,1.6,-depth),Vector3(width+0.24,3.2,0.24),finish,true)
	if use[1] in ["dispatch","clinic","sew"] or rng.randf()<0.28:
		P.plaque(wing,Vector3(3.45,1.8,0.34),Vector3.BACK,use[0],2.95,room)
	var work:=WORK.new()
	work.rng=rng
	var column:=0
	for x:float in [-left+1.8,end-1.8]:
		for row in maxi(1,int((depth-1)/3.8)):
			work.island(wing,Vector3(x,0,-2.1-row*3.8),PI/2 if x<0 else -PI/2,use[1+column],row,false)
		column+=1
	var anchors:Array=room.get_meta("lamp_anchors",[])
	for x:float in [-left*0.54,end*0.54]:
		anchors.append({"at":room.to_local(wing.to_global(Vector3(x,1.99,-depth+0.26))),"kind":"wall","yaw":wing.rotation.y})
	anchors.append({"at":room.to_local(wing.to_global(Vector3(middle,2.7,-depth/2))),"kind":"tube"})
	room.set_meta("lamp_anchors",anchors)
	var sites:Array=room.get_meta("patrol_sites",[])
	for z:float in [-depth+1.8,-2.2]:
		sites.append({"position":room.to_local(wing.to_global(Vector3(0,0.1,z))),"activity":use[1]})
	room.set_meta("patrol_sites",sites)
	# Things left behind after closing time.
	var corner:=Vector3(middle,0,-depth+0.8)
	for j in 4:
		var key:="dining_mug" if use[1]=="canteen" else ("bunker_papers" if use[1]=="dispatch" else "custom_debris")
		var size:=Vector3(0.13,0.15,0.13) if key=="dining_mug" else Vector3(0.34,0.025,0.28)
		var scrap:=PROP.mount(wing,key,corner+Vector3(j*0.31,size.y*0.5,rng.randf_range(-0.25,0.25)),size)
		if scrap: scrap.rotation.y=rng.randf_range(-1,1)
