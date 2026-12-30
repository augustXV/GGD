extends Node
const MODEL := preload("res://scripts/visual/armory_weapon_model.gd")
const C := preload("res://scripts/combat/armory_catalog.gd")
var failed := 0
var checks := 0

func check(ok: bool, title: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error("FAIL: " + title)

func _ready() -> void:
	call_deferred("_run")

func gun_for(family: String, catalog: Dictionary) -> Dictionary:
	var gun := {"family":family,"maker":"Test artisan","parts":{}}
	for slot in C.SLOTS:
		gun.parts[slot] = catalog[family + "_" + slot + "_0"].duplicate()
		gun.parts[slot].hp = 100
	return gun

func fingerprint(anchor: Node3D) -> int:
	var records := []
	for mesh: MeshInstance3D in anchor.find_children("*","MeshInstance3D",true,false):
		var material := mesh.material_override as StandardMaterial3D
		records.append([mesh.mesh.get_aabb(),mesh.transform,material.albedo_color if material else Color.WHITE])
	return hash(records)

func check_profiles(display: Node3D, catalog: Dictionary) -> void:
	# Compare the envelope in coarse bands, ignoring all material differences.
	var profiles := {}
	for family: String in C.FAMILIES:
		var gun := gun_for(family,catalog)
		display.set_weapon(gun,true)
		var bounds := AABB()
		for slot in ["barrel","cooler"]:
			var anchor: Node3D = display.slot_nodes[slot]
			for mesh: MeshInstance3D in anchor.find_children("*","MeshInstance3D",true,false):
				bounds = bounds.merge(anchor.transform * mesh.transform * mesh.get_aabb())
		var profile := Vector3i((bounds.size * 20.0).round())
		check(not profiles.has(profile),"Distinct compact profile " + family)
		profiles[profile] = family
		check(absf(display.get_node("DisplayFront").position.z - bounds.position.z) < 0.04,"Front follows profile " + family)
		check(display.find_children("*","MeshInstance3D",true,false).size() <= 15,"Compact mesh budget " + family)

func _run() -> void:
	var catalog := C.catalog()
	var display := MODEL.new()
	add_child(display)
	var observed := {}
	for key: String in catalog:
		var part: Dictionary = catalog[key].duplicate()
		part.hp = 100
		var family: String = part.family
		if family == "*":
			for option: String in C.FAMILIES:
				if C.fits(option,part):
					family = option
					break
		var gun := gun_for(family,catalog)
		gun.parts[part.slot] = part
		var before := gun.duplicate(true)
		display.set_weapon(gun)
		check(gun == before,"Read-only preview " + key)
		check(display.slot_nodes.size()==C.SLOTS.size(),"All 11 slots " + key)
		var marker: Node3D = display.slot_nodes[part.slot]
		check(marker.get_meta("visual_id")==key,"Correct visual ID " + key)
		check(marker.get_child_count()>0 and marker.has_node("DecorAnchor"),"Visible prop and nested decoration marker " + key)
		var shell := marker.get_child(0) as MeshInstance3D
		var material := shell.material_override as StandardMaterial3D
		check(material.albedo_texture == MODEL.SURFACES.get(part.slot, MODEL.ENAMEL), "Slot texture " + key)
		check(marker.find_children("*","CollisionObject3D",true,false).is_empty(),"Purely visual " + key)
		var sig := fingerprint(marker)
		if not observed.has(part.slot):
			observed[part.slot] = {}
		check(not observed[part.slot].has(sig),"Distinct visible shape and material " + key)
		observed[part.slot][sig] = key
		await get_tree().process_frame
	check(catalog.size()==164,"All 154 ordinary and 10 special resources")
	check_profiles(display,catalog)
	var gun := gun_for("powder",catalog)
	display.set_weapon(gun)
	var original: Node3D = display.slot_nodes.frame
	var original_signature := fingerprint(original)
	var second: Node3D = display.slot_nodes.grip
	display.set_weapon(gun)
	check(display.slot_nodes.frame==original,"No redundant rebuild")
	gun.parts.frame.hp = 42
	display.set_weapon(gun)
	check(display.slot_nodes.frame!=original and display.slot_nodes.grip==second,"Only altered wear slot refreshed")
	check(fingerprint(display.slot_nodes.frame)!=original_signature,"Visible wear")
	check(display.slot_nodes.frame.get_meta("condition")==2,"Correct wear tier")
	var worn := fingerprint(display.slot_nodes.frame)
	gun.parts.frame.field_repaired = true
	display.set_weapon(gun)
	check(display.slot_nodes.frame.get_meta("patched") and fingerprint(display.slot_nodes.frame)!=worn,"Patch visible")
	var home: Vector3 = display.slot_nodes.grip.position
	display.set_exploded(1)
	check(display.slot_nodes.grip.position != home,"Display explode")
	display.set_exploded(0)
	check(display.slot_nodes.grip.position.is_equal_approx(home),"Display reassemble")
	display.set_selected("frame")
	var meshes: Array[Node] = display.slot_nodes.frame.find_children("*","MeshInstance3D",true,false)
	check(meshes[0].material_overlay!=null,"Selected visual highlight")
	display.set_selected("")
	check(meshes[0].material_overlay==null,"Highlight cleared")
	gun.parts.frame.artisan = "Artisan A"
	display.set_weapon(gun)
	var marked: Node3D = display.slot_nodes.frame
	gun.maker = "Another owner"
	display.set_weapon(gun)
	check(display.slot_nodes.frame==marked,"Original artisan mark survives owner metadata change")
	check(MODEL._meshes.size()==3,"Three shared meshes across all variants")
	var shell_mesh: Mesh = MODEL._meshes.box
	check(shell_mesh.get_aabb().size.is_equal_approx(Vector3.ONE),"Rounding preserves shell dimensions")
	var arrays := shell_mesh.surface_get_arrays(0)
	var rounded := true
	for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		if vertex.length() > 0.81:
			rounded = false
	check(rounded,"Shell corners are inset")
	check(MODEL._meshes.band.radial_segments >= 12 and MODEL._meshes.facet.radial_segments >= 12,"Smooth curved profiles")
	display.set_weapon(gun,true)
	check(display.slot_nodes.frame.get_child_count()==1,"Compact representation")
	display.set_weapon({})
	check(display.slot_nodes.is_empty(),"Clears lost/no weapon")
	check(display.has_node("DisplayGrip") and display.has_node("DisplayFront") and display.has_node("DisplaySupport"),"Cosmetic anchors available")
	print("ARMORY VISUAL RESULT: ",checks," checks, ",failed," failures")
	get_tree().quit(failed)
