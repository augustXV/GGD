extends RefCounted

const P := preload("res://scripts/expedition/interior_parts.gd")
const PROP := preload("res://scripts/visual/prop_visual.gd")
const SKIN := Color("cbb19a")
const COAT := Color("393a38")
const LEATHER := Color("59222b")
const BRASS := Color("b59153")

static func oval(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 16
	mesh.rings = 9
	var shape := P.part(parent,at,Vector3.ONE,color)
	shape.mesh = mesh
	shape.scale = size
	return shape

static func office(root: Node3D) -> Node3D:
	var chair := Node3D.new()
	root.add_child(chair)
	chair.position = Vector3(0,0,-0.62)
	P.part(chair,Vector3(0,1.55,-0.62),Vector3(2.45,3,0.55),LEATHER)
	for s: int in [-1,1]:
		P.part(chair,Vector3(s*1.07,0.76,0),Vector3(0.37,1.52,1.65),LEATHER)
		P.part(chair,Vector3(s*1.09,1.46,0.8),Vector3(0.31,0.16,0.12),Color("c79846")).rotation.z = s*0.27
	var torso := Node3D.new()
	torso.name = "Poverev"
	chair.add_child(torso)
	torso.position.y = 1.02
	oval(torso,Vector3(0,0.62,0),Vector3(2.37,2.4,1.84),COAT)
	oval(torso,Vector3(0,1.27,0.45),Vector3(1.32,1.12,1.08),P.DARK)
	oval(torso,Vector3(0,1.73,0.44),Vector3(1.32,1.32,1.19),SKIN)
	oval(torso,Vector3(0,1.37,0.85),Vector3(0.91,0.43,0.51),SKIN.darkened(0.13))
	oval(torso,Vector3(0,1.68,1.07),Vector3(0.27,0.23,0.26),SKIN)
	oval(torso,Vector3(0,1.49,1.1),Vector3(0.33,0.078,0.09),Color("90544a"))
	for s: int in [-1,1]:
		oval(torso,Vector3(s*0.37,1.59,0.81),Vector3(0.54,0.59,0.53),SKIN)
		oval(torso,Vector3(s*0.66,1.89,0.42),Vector3(0.2,0.32,0.18),SKIN)
		oval(torso,Vector3(s*0.16,1.88,1.01),Vector3(0.113,0.06,0.062),P.DARK)
		P.part(torso,Vector3(s*0.18,1.97,1.01),Vector3(0.32,0.052,0.076),COAT).rotation.z = s*0.23
		P.part(torso,Vector3(s*0.45,0.85,0.82),Vector3(0.23,1.02,0.1),COAT.lightened(0.14)).rotation.z = -s*0.43
		oval(torso,Vector3(s*1.03,0.72,0.33),Vector3(0.78,1.15,0.75),COAT)
		var arm := Node3D.new()
		arm.name = "StampArm" if s == 1 else "LeftArm"
		torso.add_child(arm)
		arm.position = Vector3(s*1.13,0.46,0.68)
		oval(arm,Vector3(0,0,0.45),Vector3(0.59,0.56,1.15),Color("191a1c"))
		oval(arm,Vector3(0,0,1.06),Vector3(0.5,0.38,0.48),SKIN)
		for finger in 4:
			oval(arm,Vector3(finger*0.09-0.14,-0.055,1.25),Vector3(0.1,0.17,0.2),SKIN)
		if s == 1:
			P.part(arm,Vector3(0,-0.19,1.11),Vector3(0.15,0.4,0.15),P.WOOD)
			P.part(arm,Vector3(0,-0.38,1.11),Vector3(0.46,0.1,0.34),P.DARK)
	var desk := P.part(root,Vector3(0,0.9,0.96),Vector3.ONE,P.WOOD)
	var top := CylinderMesh.new()
	top.top_radius = 1
	top.bottom_radius = 1
	top.height = 0.2
	desk.mesh = top
	desk.scale = Vector3(3.45,1,1.42)
	for s in [-1,1]:
		P.part(root,Vector3(1.88*s,0.44,1),Vector3(0.58,0.88,1.3),P.WOOD)
		PROP.mount(root,"bunker_papers",Vector3(1.12*s,1.03,1.17),Vector3(0.83,0.06,0.62))
	P.part(root,Vector3(0,1.14,2.14),Vector3(1.9,0.28,0.05),BRASS)
	var sign := P.label(root,Vector3(0,1.15,2.18),"ЖЭК-0   •   ПОВЕРЬЕВ В.В.",9)
	sign.pixel_size = 0.0046
	sign.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	PROP.mount(root,"bunker_lamp",Vector3(-2.15,1.51,1.12),Vector3(0.72,1.02,0.63))
	var lamp := OmniLight3D.new()
	root.add_child(lamp)
	lamp.position = Vector3(-1.8,2.7,2)
	lamp.light_color = Color("ffc073")
	lamp.light_energy = 5
	lamp.omni_range = 12
	return torso

static func hall(root: Node3D) -> void:
	var slab := P.solid(root,Vector3.DOWN*0.2,Vector3(84,0.4,84))
	var parquet := ShaderMaterial.new()
	parquet.shader = preload("res://assets/textures/archive_parquet.gdshader")
	P.part(slab,Vector3.ZERO,Vector3(84,0.4,84),P.WOOD).material_override = parquet
	var rng := RandomNumberGenerator.new()
	rng.seed = 418
	for side: int in [-1,1]:
		P.wall(root,Vector3(42*side,2,0),Vector3(0.35,4,84),"wall_shared_concrete_panel",true)
		P.wall(root,Vector3(0,2,42*side),Vector3(84,4,0.35),"wall_shared_concrete_panel",true)
		for row in range(-32,33,8):
			for x in [15,25,35]:
				var pos := Vector3(side*x,0,row)
				var bank := P.solid(root,pos+Vector3.UP*1.44,Vector3(5,2.88,1.3))
				for i in 3:
					PROP.mount(bank,"bunker_bookshelf" if row%16 else "bunker_locker",Vector3((i-1)*1.62,0,0),Vector3(1.59,2.88,1.3))
				P.label(bank,Vector3(0,1.69,0),"ДЕЛО № %03d" % rng.randi_range(1,999),9)
				P.scuff(root,pos + Vector3(0,0.02,2.2),rng,3)
		for row in [-27,-17,-10,12,22,32]:
			var at := Vector3(side*rng.randf_range(7.7,9.6),0,row)
			var height := rng.randi_range(7,15)
			P.solid(root,at+Vector3.UP*height*0.11,Vector3(2.3,height*0.22,1.65))
			for i in height:
				var folder := P.part(root,at+Vector3.UP*(i*0.22+0.11),Vector3(2.3,0.21,1.65),Color("887452") if i%2 else Color("b3a078"))
				folder.rotation.y = rng.randf_range(-0.16,0.16)
				P.part(folder,Vector3(0,0,0.83),Vector3(1.93,0.145,0.015),P.IVORY)
			P.part(root,at+Vector3.UP*height*0.11,Vector3(0.04,height*0.22+0.03,1.72),P.DARK)
		for i in 7:
			PROP.mount(root,"bunker_cylinder",Vector3(side*(4.8+i*0.32),0.21,-3.5),Vector3(0.29,0.41,0.29))
		PROP.mount(root,"bunker_pipe",Vector3(11*side,1.25,-5),Vector3(2.5,0.32,0.69))
		P.label(root,Vector3(11*side,1.8,-5),"Пневмопочта · раструб сплющен",6)
	for z in [-36,-19,19,36]:
		var light := OmniLight3D.new()
		light.position = Vector3(0,4,z)
		light.light_color = Color("99afbb")
		light.light_energy = 1.35
		light.omni_range = 17
		root.add_child(light)
