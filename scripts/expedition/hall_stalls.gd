extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
const PROP := preload("res://scripts/visual/prop_visual.gd")
const FIND := preload("res://scripts/expedition/field_supplies.gd")
const DRESSING := preload("res://scripts/building/room_dressing.gd")
const TITLES := ["Санпропускник", "Буфет смены", "Узел связи", "Ремонтная артель", "Караульная"]
const ACTIVITIES := ["clinic","canteen","dispatch","repair","guard"]
const SUPPLIES := ["meds","food","parts","fuel","ammo"]
const EQUIPMENT := ["bunker_cot","dining_table_extended","custom_console","custom_workbench","bunker_sandbags"]
const BACK := ["bunker_cabinet","retro_fridge","bunker_locker","bunker_shelf","bunker_ammo_crate"]
const TOOL := ["bunker_gas_mask","dining_teapot","bunker_radio","custom_motor","bunker_ammo_can"]

static func build(parent: Node3D, at: Vector3, kind: int, address: String, memory: Dictionary) -> void:
	var stall := Node3D.new()
	stall.position = at
	stall.rotation.y = PI if at.z > 21 else 0.0
	parent.add_child(stall)
	stall.add_to_group("hall_stalls")
	var room := parent.get_parent()
	var zones: Array = room.get_meta("sight_rooms",[])
	zones.append([stall,Rect2(-6,-5,12,10)])
	room.set_meta("sight_rooms",zones)
	stall.set_meta("site",TITLES[kind])
	var finish := "wall_base_medbay_mint" if kind == 0 else "wall_shared_concrete_panel"
	# U-shaped bay with an open front and a second way out behind the counter.
	P.wall(stall,Vector3(0,1.45,-5),Vector3(12,2.9,0.22),finish)
	P.wall(stall,Vector3(-6,1.45,0),Vector3(0.2,2.9,10),finish)
	P.wall(stall,Vector3(6,1.45,1.65),Vector3(0.2,2.9,6.7),finish)
	P.wall(stall,Vector3(-4,1.25,5),Vector3(4,2.5,0.22),finish)
	P.plaque(stall,Vector3(-4,1.92,5.12),Vector3.BACK,TITLES[kind],3.6)
	var light := OmniLight3D.new()
	light.position = Vector3(0,3.3,1)
	light.light_color = Color("a5d8cb") if kind in [0,2] else Color("ffc789")
	light.light_energy = 1.65
	light.omni_range = 11
	light.distance_fade_enabled = true
	light.distance_fade_begin = 32
	stall.add_child(light)
	for x in [-4,0,4]:
		_fixture(stall,BACK[kind],Vector3(x,0,-4.15),Vector3(1.65,1.25 if kind == 4 else 2.05,0.94))
	for z in [-1.6,1.4]:
		_fixture(stall,EQUIPMENT[kind],Vector3(-3.8,0,z),Vector3(2.65,0.7 if kind == 0 else 1.05,1.22))
		if kind == 1:
			_fixture(stall,"dining_chair",Vector3(-2,0,z),Vector3(0.62,1,0.65))
			PROP.mount(stall,"dining_plate",Vector3(-3.15,1.09,z),Vector3(0.47,0.08,0.46))
			PROP.mount(stall,"dining_mug",Vector3(-3.55,1.15,z+0.28),Vector3(0.24,0.2,0.21))
		elif kind == 0:
			PROP.mount(stall,"retro_pillow",Vector3(-4.55,0.79,z),Vector3(0.58,0.18,0.9))
		elif kind == 3:
			PROP.mount(stall,"custom_motor" if z<0 else "bunker_toolbox",Vector3(-3.7,1.34,z),Vector3(1.1,0.58,0.72))
	match kind:
		0:
			P.wall(stall,Vector3(-1.8,1.1,-1.95),Vector3(0.16,2.2,3.55),"wall_glass_block")
			_fixture(stall,"custom_washer",Vector3(4.8,0,0.4),Vector3(1.3,1.32,1.25))
		1:
			_fixture(stall,"custom_counter",Vector3(4.8,0,0.6),Vector3(1.26,1.05,3.5))
			PROP.mount(stall,"dining_samovar",Vector3(4.8,1.48,0.6),Vector3(0.63,0.86,0.58))
		2:
			_fixture(stall,"bunker_chair",Vector3(-2.13,0,1.4),Vector3(0.76,1.05,0.76))
			_fixture(stall,"custom_console",Vector3(4.1,0,0.1),Vector3(2.4,1.64,1.15))
		3:
			for i in 3:
				_fixture(stall,"bunker_cylinder",Vector3(5,0,0.8*i-0.6),Vector3(0.57,1.6,0.57))
		4:
			_fixture(stall,"bunker_sandbags",Vector3(-0.4,0,4.55),Vector3(2.75,0.9,0.8))
			_fixture(stall,"bunker_cot",Vector3(4,0,0),Vector3(2.4,0.67,1.15))
	_fixture(stall,"custom_desk",Vector3(3.8,0,3.3),Vector3(3.3,0.95,1.1))
	PROP.mount(stall,TOOL[kind],Vector3(4.75,1.17,3.3),Vector3(0.59,0.44,0.46))
	PROP.mount(stall,"bunker_papers",Vector3(3.95,0.99,3.3),Vector3(0.55,0.08,0.41))
	FIND.place(stall,Vector3(2.8,0.96,3.6),SUPPLIES[kind],address+"/counter",memory)
	FIND.place(stall,Vector3(3.6,0.04,-2.8),SUPPLIES[(kind+2)%5],address+"/reserve",memory)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(address)
	P.scuff(stall,Vector3(0,0.018,2),rng,3)
	var decor := DRESSING.rng_for(hash(address),address)
	DRESSING.public_wall(stall,Vector3(-2.2,1.9,-4.87),Vector3.BACK,"utility" if kind in [2,3,4] else "home",decor,stall)
	DRESSING.litter(stall,Vector3(-5.62,0.01,3.45),"utility" if kind in [2,3,4] else "home",decor,2)

static func _fixture(parent: Node3D, key: String, at: Vector3, size: Vector3) -> void:
	var body := P.solid(parent,at + Vector3.UP*size.y/2,size)
	var visual := PROP.facing(body,key,Vector3.ZERO,size,Vector3.LEFT) if key in ["custom_counter","custom_washer"] else PROP.mount(body,key,Vector3.ZERO,size)
	if visual==null:
		P.part(body,Vector3.ZERO,size,P.WOOD)
	elif key=="bunker_shelf":
		DRESSING.stock_shelf(body,size)

