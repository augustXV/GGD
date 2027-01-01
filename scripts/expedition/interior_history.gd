extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
const D := preload("res://scripts/building/room_dressing.gd")
const PALETTES := [Vector3(0.96,0.91,0.83),Vector3(0.85,0.92,0.88),Vector3(0.93,0.87,0.81)]
const EVENTS := ["shift","flight","ransacked","defence","leak","rest","attack"]

static func condition(activity: String, seed_value: int, corner: int) -> Dictionary:
	var rng := D.rng_for(seed_value,"wear/"+str(corner))
	var choices := ["shift","shift","flight","ransacked","attack"]
	match activity:
		"valves","filter","freeze": choices.append_array(["leak","leak"])
		"beds","canteen": choices.append_array(["rest","rest"])
		"guard","dispatch": choices.append("defence")
	var incident: String = choices[rng.randi_range(0,choices.size()-1)]
	return {"incident":incident,"wear":rng.randi_range(1,2) if incident in ["shift","rest"] else rng.randi_range(2,4)}

static func tint(tile: MeshInstance3D, size: Vector2, wear: int, key: String, category: float) -> void:
	var color: Vector3 = PALETTES[posmod(hash(key),PALETTES.size())]
	var age := clampf(wear*0.25,0.25,1.0)
	tile.set_instance_shader_parameter("residential_palette",Vector4(color.x,color.y,color.z,age))
	tile.set_instance_shader_parameter("residential_region",Vector4(size.x*0.5,size.y*0.5,category,age))

# Existing, non-interactive dressing only. Never use supply-container models.
const TRACE_PROPS := {
	"bunker_papers":Vector3(0.43,0.035,0.32),"custom_debris":Vector3(0.38,0.12,0.29),
	"bunker_rope":Vector3(0.34,0.10,0.30),"retro_can":Vector3(0.11,0.10,0.15),
	"dining_mug":Vector3(0.13,0.12,0.13),"retro_pillow":Vector3(0.45,0.12,0.30),
}
const ACCENTS := {
	"repair":"custom_debris","valves":"bunker_rope","filter":"custom_debris","freeze":"bunker_papers",
	"cast":"custom_debris","seed":"custom_debris","sew":"bunker_papers","sort":"bunker_rope",
	"clinic":"bunker_papers","dispatch":"bunker_papers","guard":"bunker_papers",
	"beds":"retro_pillow","canteen":"dining_mug","residential":"retro_can",
}

static func _prop(root: Node3D, key: String, at: Vector2, yaw: float) -> void:
	var size: Vector3 = TRACE_PROPS[key]
	D.prop(root,key,Vector3(at.x,size.y*0.5+0.008,at.y),size,yaw)

# A local seed keeps dressing independent of furniture, encounters and loot.
static func traces(parent: Node3D, origin: Vector3, inward: float, incident: String, wear: int, seed_value: int, purpose := "residential") -> void:
	var rng := D.rng_for(seed_value,"traces/"+purpose+"/"+incident+"/"+str(origin))
	var variant := rng.randi_range(0,2)
	var root := Node3D.new()
	root.name = "Traces_"+incident
	root.set_meta("incident",incident)
	root.set_meta("trace_variant",variant)
	root.set_meta("purpose",purpose)
	parent.add_child(root)
	root.position = origin
	if inward<0:
		root.rotation.y = PI
	var mirror := -1.0 if variant==1 else 1.0
	# Keep the threshold clear and the number of non-shadowing marks bounded.
	for i in (3 if wear>=3 else 2):
		var size: Vector3 = [Vector3(0.52,0.004,0.045),Vector3(0.34,0.004,0.07),Vector3(0.24,0.004,0.035)][i]
		var mark := P.part(root,Vector3(mirror*(0.20+i*0.19),0.002+i*0.001,0.30-i*0.25),size,
			Color("655746") if i%2 else Color("514536"))
		mark.rotation.y = mirror*(0.22+variant*0.20)+rng.randf_range(-0.12,0.12)
	var accent: String = ACCENTS.get(purpose,"bunker_papers")
	match incident:
		"shift":
			if variant==1:
				_prop(root,accent,Vector2(mirror*0.61,0.21),mirror*0.37)
			elif variant==2:
				_prop(root,"bunker_papers",Vector2(-0.52,0.34),-0.55)
				_prop(root,"bunker_papers",Vector2(0.50,-0.32),0.18)
		"flight":
			_prop(root,"bunker_papers",Vector2(mirror*0.49,0.13),mirror*(0.42+variant*0.3))
			if variant!=0:
				_prop(root,accent if variant==1 else "bunker_papers",Vector2(-mirror*0.47,-0.39),-mirror*0.55)
		"ransacked":
			var layouts := [Vector4(0.55,0.29,-0.46,-0.32),Vector4(-0.54,0.34,0.47,0.02),Vector4(0.23,-0.45,-0.33,0.46)]
			var pose: Vector4 = layouts[variant]
			_prop(root,accent,Vector2(pose.x,pose.y),0.3+variant*0.6)
			_prop(root,"bunker_papers",Vector2(pose.z,pose.w),-0.8-variant*0.2)
		"defence","attack","leak":
			var color := Color("435758") if incident=="leak" else (Color("493b31") if incident=="defence" else Color("504038"))
			var length := (0.42+variant*0.055) if incident=="leak" else (0.23+variant*0.035)
			for i in 3:
				var smear := P.part(root,Vector3(mirror*(-0.32+i*0.23),0.008+i*0.002,0.55-i*0.28),
					Vector3(length*(1.0-i*0.19),0.004,length*1.65),color)
				smear.rotation.y = mirror*(variant*0.31+i*0.42)
			if incident!="leak" and variant!=0:
				_prop(root,"bunker_papers" if variant==1 else accent,Vector2(mirror*0.67,-0.45),mirror*0.7)
		"rest":
			var mat := P.part(root,Vector3(mirror*0.47,0.007,0.10),Vector3(0.61,0.012,1.14),
				[Color("6b6251"),Color("5c6555"),Color("6c5549")][variant])
			mat.rotation.y = mirror*(0.08+variant*0.19)
			_prop(root,"retro_pillow",Vector2(mirror*0.47,0.55),mirror*0.14)
			if variant==2:
				_prop(root,"dining_mug",Vector2(-mirror*0.31,0.08),0.2)
