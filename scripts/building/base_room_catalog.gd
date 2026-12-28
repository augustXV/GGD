extends RefCounted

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
		"lounge":
			_box(result, Vector3(0.0, 0.45, -1.9), Vector3(2.8, 0.85, 0.8), Color(0.34, 0.25, 0.18), "retro_sofa")
			_box(result, Vector3(0.0, 0.40, -0.65), Vector3(1.6, 0.65, 0.8), Color(0.55, 0.37, 0.21), "retro_table")
			_box(result, Vector3(-2.0, 0.55, -1.8), Vector3(0.55, 1.1, 0.65), Color(0.25, 0.30, 0.23), "retro_radio")
		"isolation":
			_box(result, Vector3(-1.35, 0.36, -1.45), Vector3(1.30, 0.62, 2.0), Color(0.65, 0.65, 0.57), "bunker_cot")
			_box(result, Vector3(1.7, 0.95, -1.90), Vector3(1.0, 1.8, 0.6), Color(0.38, 0.54, 0.51), "bunker_cabinet")
			_box(result, Vector3(1.7, 1.9, -1.92), Vector3(0.6, 0.3, 0.3), Color(0.56, 0.62, 0.60), "bunker_medkit")
		"laundry":
			for x: float in [-1.3, 0.0, 1.3]:
				_box(result, Vector3(x, 0.65, -1.9), Vector3(1.0, 1.3, 0.85), Color(0.58, 0.62, 0.59), "custom_washer")
			_box(result, Vector3(2.1, 1.10, -0.7), Vector3(0.5, 2.0, 1.5), Color(0.48, 0.38, 0.29), "bunker_shelf")
		"sewing":
			_box(result, Vector3(0, 0.56, -1.75), Vector3(2.6, 1.05, 0.85), Color(0.44, 0.30, 0.18), "custom_workbench")
			_box(result, Vector3(0.2, 1.30, -1.75), Vector3(0.65, 0.35, 0.40), Color(0.22, 0.33, 0.34), "custom_sewing")
			_box(result, Vector3(1.6, 0.45, -1.25), Vector3(0.8, 0.8, 0.65), Color(0.55, 0.42, 0.30), "bunker_stool")
		"gear", "relic_storage":
			var tint := Color(0.30, 0.42, 0.32) if kind == "gear" else Color(0.36, 0.43, 0.46)
			for x: float in [-1.6, 0.0, 1.6]:
				_box(result, Vector3(x, 1.0, -1.95), Vector3(1.35, 1.95, 0.75), tint, "bunker_locker")
		"radio", "school", "trade":
			_box(result, Vector3(0, 0.55, -1.7), Vector3(2.7, 1.05, 0.75), Color(0.45, 0.30, 0.18), "custom_desk")
			if kind == "radio":
				_box(result, Vector3(-0.5, 1.45, -1.8), Vector3(1.0, 0.75, 0.55), Color(0.26, 0.39, 0.37), "bunker_radio")
				_box(result, Vector3(0.8, 1.25, -1.7), Vector3(0.8, 0.18, 0.52), Color(0.68, 0.58, 0.4), "bunker_papers")
			elif kind == "school":
				_box(result, Vector3(0, 1.7, -2.20), Vector3(2.0, 0.75, 0.08), Color(0.25, 0.38, 0.31))
				_box(result, Vector3(-1.9, 0.55, -0.45), Vector3(0.55, 1.05, 1.4), Color(0.55, 0.43, 0.30), "custom_bench")
			else:
				_box(result, Vector3(-0.55, 1.18, -1.7), Vector3(0.7, 0.25, 0.65), Color(0.53, 0.57, 0.55), "bunker_toolbox")
				_box(result, Vector3(1.8, 0.9, -1.9), Vector3(0.8, 1.8, 0.65), Color(0.36, 0.42, 0.31), "bunker_shelf")
	return result

static func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color, key: String = "") -> void:
	if not key.is_empty() and preload("res://scripts/visual/prop_visual.gd").mount(parent, key, pos, size) != null:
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
