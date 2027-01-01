extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
const PROP := preload("res://scripts/visual/prop_visual.gd")
const GREY := Color("706e64")
const CHALK := Color("b8ac8d")
const RUST := Color("783b23")

static func build(root: Node3D) -> void:
	var slab := P.solid(root,Vector3.DOWN*0.2,Vector3(84,0.4,84))
	var floor_mesh := P.part(slab,Vector3.ZERO,Vector3(84,0.4,84),GREY)
	floor_mesh.material_override = P.SURFACE.floor_material("workshop")
	floor_mesh.visibility_range_end = 0.0
	floor_mesh.add_to_group("structural_floor_visuals")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4182
	for s in [-1,1]:
		P.wall(root,Vector3(42*s,2,0),Vector3(0.45,4,84),"wall_shared_concrete_panel",true)
		P.wall(root,Vector3(0,2,42*s),Vector3(84,4,0.45),"wall_shared_concrete_panel",true)
		for z in [-30,-18,-6,6,18,30]:
			for x in [10,26]:
				var column := P.solid(root,Vector3(s*x,1.75,z),Vector3(2,3.5,2))
				P.part(column,Vector3.ZERO,Vector3(2,3.5,2),GREY)
				P.part(column,Vector3.DOWN*0.94,Vector3(2.025,1.6,2.025),Color("414b42"))
				P.part(column,Vector3.ZERO,Vector3(2.04,0.2,2.04),CHALK)
				P.scuff(root,Vector3(x*s,0.02,z+1.5),rng,3)
		for z in range(-32,36,4):
			P.part(root,Vector3(4*s,0.012,z),Vector3(0.14,0.02,2.8),CHALK)
		for z in [-22,0,22]:
			var light := OmniLight3D.new()
			light.position = Vector3(8*s,3.5,z)
			light.omni_range = 12
			light.light_color = Color("f5c77f") if s>0 else Color("a6c4c3")
			light.light_energy = 1.3
			root.add_child(light)
	# Dry bowl, broken rim and the old spiral traced in aggregate.
	var bowl := P.solid(root,Vector3(0,0.22,0),Vector3(7.7,0.44,7.7))
	P.part(bowl,Vector3.ZERO,Vector3(7.7,0.44,7.7),Color("60544a"))
	for i in 64:
		var a := i*TAU/64
		var r := Vector3(sin(a),0,cos(a))
		if i%16 not in [0,1,15]:
			var rim := P.solid(root,r*5.25+Vector3.UP*0.44,Vector3(0.56,0.88,0.45))
			rim.rotation.y = a
			P.part(rim,Vector3.ZERO,Vector3(0.56,0.88,0.45),GREY)
		var angle := i*0.26
		var radius := 0.3+i*0.049
		P.part(root,Vector3(sin(angle)*radius,0.46,cos(angle)*radius),Vector3(radius*0.29,0.025,0.14),CHALK).rotation.y = angle
	for i in 5:
		P.part(root,Vector3(-2+i,0.28,-18),Vector3(0.98,0.55,4),P.WOOD)
	PROP.mount(root,"bunker_armchair",Vector3(0,1.3,-18),Vector3(1.7,1.5,1.6))
	P.part(root,Vector3(0,1.8,-18.8),Vector3(2,2.8,0.17),RUST)
	P.label(root,Vector3(0,3.45,-18),"МАРКА ПЕРВАЯ",18)
	PROP.mount(root,"retro_sofa",Vector3(16,0.46,-13),Vector3(2.6,0.92,1.2))
	for i in 7:
		PROP.mount(root,"bunker_crate",Vector3(15+(i%3)*1.15,0.46+floori(i/3.0)*0.92,-20),Vector3(1.1,0.92,1.1))
	for x in [-24,-16]:
		P.wall(root,Vector3(x,0.8,13),Vector3(0.15,1.6,8),"wall_shared_utility_pipes")
	for z in [9,17]:
		for i in 17:
			if z==17 and i in [7,8,9]:
				continue
			P.part(root,Vector3(-24+i*0.5,0.95,z),Vector3(0.07,1.9,0.07),P.STEEL)
		for x in [-22.5,-17.5]:
			P.solid(root,Vector3(x,0.9,z),Vector3(3.2,1.8,0.12))
	for i in 3:
		PROP.mount(root,"bunker_sandbags",Vector3(-21+i,0.24,10),Vector3(1,0.48,0.7))
	var voices := P.label(root,Vector3(-20,2,13),"За решёткой кто-то дышит",12)
	voices.add_to_group("bath_captives")
	for i in 2:
		var prisoner := Node3D.new()
		root.add_child(prisoner)
		prisoner.add_to_group("bath_captives")
		prisoner.position = Vector3(-21+i*2,0,12)
		ActorVisual.mount(prisoner,prisoner,["male_a" if i==0 else "female_d",Color("726961"),1.72],false)
