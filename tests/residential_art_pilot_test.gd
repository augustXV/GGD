extends Node

const PILOT := preload("res://scripts/expedition/residential_art_pilot.gd")
const SURFACE := preload("res://scripts/building/base_surface.gd")
var failures := 0

func _ready() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok:
		failures += 1

func active_palette(node: GeometryInstance3D) -> bool:
	var material: Material
	if node is CSGBox3D:
		material = node.material
	elif node is MeshInstance3D:
		material = node.material_override
	if not material is ShaderMaterial or material.shader not in [SURFACE.SURFACE_SHADER,SURFACE.WALL_SHADER]:
		return false
	var value: Variant = node.get_instance_shader_parameter("residential_palette")
	return value is Vector4 and value.w > 0.0

func count(scope: Node) -> int:
	var total := 0
	for node: GeometryInstance3D in scope.find_children("*","GeometryInstance3D",true,false):
		if active_palette(node):
			total += 1
	return total

# Selected GLBs retain their imported material outside the residential sector;
# no shared material mutation or leftover local filtered copy may escape it.
func filtered_furniture(scope: Node) -> int:
	var total := 0
	for prop in scope.find_children("Prop_*","Node3D",true,false):
		if not PILOT.FURNITURE_TINT.has(prop.get_meta("prop_key","")):
			continue
		for mesh: MeshInstance3D in prop.find_children("*","MeshInstance3D",true,false):
			if mesh.mesh == null:
				continue
			for i in mesh.mesh.get_surface_count():
				var source := mesh.mesh.surface_get_material(i) as StandardMaterial3D
				var active := mesh.get_active_material(i) as StandardMaterial3D
				if source != null and active != null and source != active and active.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC:
					total += 1
	return total

func _run() -> void:
	check(SURFACE.residential_art_version(PackedStringArray())==2,"No flags selects approved V2")
	check(SURFACE.residential_art_version(PackedStringArray(["--residential-art-original"]))==0,"Explicit A selects original")
	check(SURFACE.residential_art_version(PackedStringArray(["--residential-art-pilot-v1"]))==1,"Explicit V1")
	check(SURFACE.residential_art_version(PackedStringArray(["--residential-art-pilot"]))==1,"Legacy V1")
	check(SURFACE.residential_art_version(PackedStringArray(["--residential-art-pilot-v2","--residential-art-pilot-v1"]))==2,"Explicit V2 wins over V1")
	check(SURFACE.residential_art_version(PackedStringArray(["--residential-art-original","--residential-art-pilot-v2"]))==0,"Original override wins")
	print("RESIDENTIAL_ART_VERSION ",PILOT.version())
	GameManager.current_floor_id = "54321"
	var main := preload("res://scenes/main_test.tscn").instantiate()
	get_tree().root.add_child(main)
	get_tree().current_scene = main
	for i in 25:
		await get_tree().physics_frame
	check(count(main)==0 and filtered_furniture(main)==0,"Base retains original materials")
	EconomyManager.add_resource("fuel",30)
	check(ExpeditionManager.start_expedition("shallow","RESIDENTIAL",[],true,"54320","",false,54320),"Real residential raid")
	var s := ExpeditionManager.active_sector
	if s == null:
		get_tree().quit(1)
		return
	var touched := 0
	var softened := 0
	var same_assets := true
	var local_regions := 0
	var other := 0
	for room: ModularRoom in s.generator._placed_rooms:
		if room.get_meta("room_style","")=="apartments":
			touched += count(room)
			if PILOT.version()==2:
				for node in room.find_children("*","MeshInstance3D",true,false):
					if node.is_in_group("audio_floor_tiles"):
						var region: Variant = node.get_instance_shader_parameter("residential_region")
						if region is Vector4 and region.z>0.0:
							local_regions += 1
				for prop in room.find_children("Prop_*","Node3D",true,false):
					if not PILOT.FURNITURE_TINT.has(prop.get_meta("prop_key","")):
						continue
					for mesh: MeshInstance3D in prop.find_children("*","MeshInstance3D",true,false):
						if mesh.mesh==null: continue
						for i in mesh.mesh.get_surface_count():
							var source := mesh.mesh.surface_get_material(i) as StandardMaterial3D
							var active := mesh.get_active_material(i) as StandardMaterial3D
							if source==null or active==null or source==active: continue
							softened += 1
							same_assets = same_assets and active.albedo_texture==source.albedo_texture and active.transparency==source.transparency and active.roughness==source.roughness and active.metallic==source.metallic and active.albedo_color.a==source.albedo_color.a and active.texture_filter==BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		else:
			other += count(room)
	check((touched>0)==PILOT.enabled() and other==0,"Opt-in confined to apartment modules, surfaces=%d" % touched)
	if PILOT.version()==2:
		check(softened>0 and same_assets and local_regions>0,"V2 retains original opaque furniture textures and physics materials; %d filtered surfaces, %d local floor fields" % [softened,local_regions])
	check(s.visible and s.lighting.pool.size()==14,"Sector visible, original light pool")
	for light: OmniLight3D in s.lighting.pool:
		check(light.shadow_enabled,"Original shadow casting")
	while s.nav_region.is_baking() or s.nav_region.navigation_mesh.get_polygon_count()==0:
		await get_tree().process_frame
	check(s.nav_region.navigation_mesh.get_polygon_count()==6659,"Original fixed-seed nav polygons")
	ExpeditionManager.evacuate()
	for i in 10:
		await get_tree().physics_frame
	check(count(main)==0 and filtered_furniture(main)==0,"No pilot values leak to base on return")
	EconomyManager.add_resource("fuel",30)
	check(ExpeditionManager.start_expedition("shallow","INDUSTRIAL",[],true,"54322","",false,54322),"Neighboring INDUSTRIAL raid")
	s = ExpeditionManager.active_sector
	if s == null:
		get_tree().quit(1)
		return
	check(count(s)==0 and filtered_furniture(s)==0,"No residential palette or furniture changes on INDUSTRIAL")
	check(s.lighting.pool.size()==14,"INDUSTRIAL retains original light pool")
	while s.nav_region.is_baking() or s.nav_region.navigation_mesh.get_polygon_count()==0:
		await get_tree().process_frame
	check(s.nav_region.navigation_mesh.get_polygon_count()>0,"Neighboring biome navigation ready")
	ExpeditionManager.evacuate()
	for i in 10:
		await get_tree().physics_frame
	check(count(main)==0 and filtered_furniture(main)==0,"Base unchanged after second raid")
	get_tree().quit(1 if failures else 0)
