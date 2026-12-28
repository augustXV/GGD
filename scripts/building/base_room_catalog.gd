extends RefCounted

const D := preload("res://scripts/building/room_dressing.gd")

const ROOMS: Dictionary = {
	"armory": {"title":"Оружейная", "cost":{"parts":8,"fuel":2}, "module":"motor"},
	"packing": {"title": "Упаковочная · +4 к грузу", "cost": {"parts": 5}, "module": "mounting_kit"},
	"washdown": {"title": "Санпропускник · −10 заражения при возврате", "cost": {"parts": 5, "meds": 2}, "module": "filter"},
	"lounge": {"title": "Гостиная", "cost": {"parts": 3}, "module": "mounting_kit"},
	"isolation": {"title": "Изолятор / карантин", "cost": {"parts": 4, "meds": 2}, "module": "filter"},
	"laundry": {"title": "Прачечная / сушилка", "cost": {"parts": 3, "fuel": 1}, "module": "motor"},
	"sewing": {"title": "Швейная", "cost": {"parts": 4}, "module": "motor"},
	"gear": {"title": "Снаряжательная", "cost": {"parts": 3}, "module": "mounting_kit"},
	"radio": {"title": "Радиорубка / чертёжная", "cost": {"parts": 5, "fuel": 1}, "module": "motor"},
	"school": {"title": "Учебная / читальня", "cost": {"parts": 3}, "module": "mounting_kit"},
	"trade": {"title": "Обменный пункт", "cost": {"parts": 3}, "module": "mounting_kit"},
	"relic_storage": {"title": "Изолированное хранилище", "cost": {"parts": 5, "meds": 1}, "module": "filter"},
}

static func dress_station(shape: CSGBox3D, model: String, index: int) -> void:
	var top := Vector3.UP*shape.size.y*0.5
	match model:
		"bunker_shelf":
			D.stock_shelf(shape,shape.size)
		"bunker_crate":
			D.prop(shape,"bunker_carton",top+Vector3(0,0.26,-0.46),Vector3(0.68,0.52,0.86))
			D.prop(shape,"bunker_rope",top+Vector3(0,0.1,0.61),Vector3(0.59,0.2,0.62))
		"bunker_cot":
			D.prop(shape,"retro_pillow",top+Vector3(0.61,0.08,0),Vector3(0.4,0.16,0.76))
			_box(shape,top+Vector3(-0.25,0.04,0),Vector3(1.13,0.08,0.96),Color("5b7369") if index%2 else Color("8c7669"))
		"custom_planter":
			D.prop(shape,"bunker_bucket",Vector3(-1.72,-0.36,0),Vector3(0.43,0.48,0.43))
			D.prop(shape,"dining_basin",Vector3(1.82,-0.46,0),Vector3(0.86,0.28,0.72))
			for i in 5:
				var x := 0.44*(i-2)
				var h := 0.18+0.12*(i%2)
				_box(shape,top+Vector3(x,h/2,0),Vector3(0.12,h,0.12),Color("c4b99e"))
				_box(shape,top+Vector3(x,h,0),Vector3(0.35,0.12,0.34),Color("977259"))
		"custom_workbench":
			D.prop(shape,"bunker_toolbox" if index==0 else "bunker_ammo_crate",top+Vector3(-0.44,0.17,0),Vector3(0.76,0.34,0.55))
			D.prop(shape,"bunker_valve" if index==0 else "bunker_ammo_can",top+Vector3(0.49,0.16,0),Vector3(0.46,0.32,0.37))
		"bunker_cabinet":
			D.prop(shape,"bunker_medkit",top+Vector3(0,0.16,0),Vector3(0.62,0.32,0.4))

static func make_interior(kind: String) -> Node3D:
	var result := Node3D.new()
	result.name = "Interior_" + kind
	match kind:
		"armory", "packing":
			_box(result,Vector3(-1.65,1,-1.7),Vector3(1.5,2,0.96),Color.SADDLE_BROWN,"bunker_shelf")
			_box(result,Vector3(0.65,0.52,-1.7),Vector3(2.65,1.04,1.2),Color.SADDLE_BROWN,"custom_workbench")
			_box(result,Vector3(0,1.35,-1.7),Vector3(0.84,0.62,0.76),Color.TAN,"bunker_carton")
			_box(result,Vector3(1.3,1.14,-1.7),Vector3(0.76,0.2,0.58),Color.TAN,"bunker_rope")
		"washdown":
			_box(result,Vector3(-1.5,0.7,-1.55),Vector3(1.35,1.4,1.4),Color.SLATE_GRAY,"custom_washer")
			_box(result,Vector3(0.3,0.48,-1.65),Vector3(1.8,0.96,1.2),Color.SLATE_GRAY,"custom_bathtub")
			_box(result,Vector3(1.95,1.05,-1.8),Vector3(1,2.1,1),Color.SLATE_GRAY,"bunker_locker")
			_box(result,Vector3(-1.5,1.58,-1.55),Vector3(0.52,0.36,0.42),Color.OLIVE,"bunker_gas_mask")
			D.prop(result,"bunker_bucket",Vector3(1.91,0.23,-0.91),Vector3(0.4,0.46,0.4))
		"lounge":
			_box(result, Vector3(0.0, 0.45, -1.9), Vector3(2.8, 0.85, 0.8), Color(0.34, 0.25, 0.18), "retro_sofa")
			_box(result, Vector3(0.0, 0.40, -0.65), Vector3(1.6, 0.65, 0.8), Color(0.55, 0.37, 0.21), "retro_table")
			D.prop(result,"retro_radio",Vector3(-0.38,0.905,-0.65),Vector3(0.56,0.36,0.32))
			D.prop(result,"dining_mug",Vector3(0.41,0.805,-0.56),Vector3(0.16,0.16,0.16))
		"isolation":
			_box(result, Vector3(-1.35, 0.36, -1.45), Vector3(1.30, 0.62, 2.0), Color(0.65, 0.65, 0.57), "bunker_cot")
			_box(result, Vector3(1.7, 0.95, -1.90), Vector3(1.0, 1.8, 0.6), Color(0.38, 0.54, 0.51), "bunker_cabinet")
			D.prop(result,"bunker_medkit",Vector3(1.7,2.0,-1.92),Vector3(0.6,0.3,0.3))
			D.prop(result,"retro_pillow",Vector3(-1.35,0.75,-2.05),Vector3(0.86,0.16,0.41))
		"laundry":
			for x: float in [-1.3, 0.0, 1.3]:
				_box(result, Vector3(x, 0.65, -1.9), Vector3(1.0, 1.3, 0.85), Color(0.58, 0.62, 0.59), "custom_washer")
			D.prop(result,"dining_basin",Vector3(1.3,1.44,-1.9),Vector3(0.69,0.28,0.61))
			D.prop(result,"bunker_bucket",Vector3(-1.3,1.52,-1.9),Vector3(0.36,0.44,0.36))
		"sewing":
			_box(result, Vector3(0, 0.56, -1.75), Vector3(2.6, 1.05, 0.85), Color(0.44, 0.30, 0.18), "custom_workbench")
			D.prop(result,"custom_sewing",Vector3(0.2,1.31,-1.75),Vector3(0.75,0.45,0.4))
			D.prop(result,"bunker_stool",Vector3(0.2,0.25,-0.91),Vector3(0.53,0.5,0.52))
			for i in 3:
				_box(result,Vector3(-0.78,1.13+i*0.09,-1.75),Vector3(0.65,0.09,0.46),Color("87715a") if i%2 else Color("506e69"))
		"gear", "relic_storage":
			var tint := Color(0.30, 0.42, 0.32) if kind == "gear" else Color(0.36, 0.43, 0.46)
			for x: float in [-1.6, 0.0, 1.6]:
				_box(result, Vector3(x, 1.0, -1.95), Vector3(1.35, 1.95, 0.75), tint, "bunker_locker")
			D.prop(result,"bunker_ammo_crate" if kind=="gear" else "bunker_footlocker",Vector3(-1.6,0.31,-1.08),Vector3(1.15,0.62,0.75))
			D.prop(result,"bunker_gas_mask" if kind=="gear" else "bunker_papers",Vector3(-1.6,0.76 if kind=="gear" else 0.64,-1.08),Vector3(0.46,0.28 if kind=="gear" else 0.04,0.34))
		"radio", "school", "trade":
			_box(result, Vector3(0, 0.55, -1.7), Vector3(2.7, 1.05, 0.75), Color(0.45, 0.30, 0.18), "custom_desk")
			if kind == "radio":
				_box(result, Vector3(-0.5, 1.45, -1.8), Vector3(1.0, 0.75, 0.55), Color(0.26, 0.39, 0.37), "bunker_radio")
				D.prop(result,"bunker_papers",Vector3(0.8,1.11,-1.7),Vector3(0.66,0.07,0.42))
			elif kind == "school":
				_box(result, Vector3(0, 1.7, -2.20), Vector3(2.0, 0.75, 0.08), Color(0.25, 0.38, 0.31))
				D.prop(result,"custom_bench",Vector3(0,0.25,-0.48),Vector3(2.15,0.5,0.55))
				for x in [-0.73,0.73]:
					D.prop(result,"bunker_papers",Vector3(x,1.1,-1.66),Vector3(0.52,0.05,0.36))
			else:
				_box(result, Vector3(-0.55, 1.18, -1.7), Vector3(0.7, 0.25, 0.65), Color(0.53, 0.57, 0.55), "bunker_toolbox")
				_box(result, Vector3(1.8, 0.9, -1.9), Vector3(0.8, 1.8, 0.65), Color(0.36, 0.42, 0.31), "bunker_shelf")
	return result

static func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color, key: String = "") -> void:
	if not key.is_empty() and preload("res://scripts/visual/prop_visual.gd").mount(parent, key, pos, size) != null:
		if key=="bunker_shelf":
			D.stock_shelf(parent,size,pos)
		return
	var item := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	item.mesh = mesh
	item.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	item.material_override = material
	parent.add_child(item)
