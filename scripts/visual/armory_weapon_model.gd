extends Node3D
## Non-functional, stylized inventory props. Coordinates are only game display space.
const C := preload("res://scripts/combat/armory_catalog.gd")
const ASSET_ROOT := "res://assets/weapons/armory_visual/"
const ENAMEL := preload("res://assets/weapons/textures/armory/enamel.png")
const COPPER := preload("res://assets/weapons/textures/armory/band.png")
const SURFACES := {
	"sight": preload("res://assets/weapons/textures/armory/sight.png"),
	"drive": preload("res://assets/weapons/textures/armory/drive.png"),
	"aux": preload("res://assets/weapons/textures/armory/warning.png"),
	"chamber": preload("res://assets/weapons/textures/armory/chamber.png"),
	"grip": preload("res://assets/weapons/textures/armory/rubber.png"),
	"stock": preload("res://assets/weapons/textures/armory/stock.png"),
	"cooler": preload("res://assets/weapons/textures/armory/cooler.png"),
	"power": preload("res://assets/weapons/textures/armory/coil.png"),
	"feed": preload("res://assets/weapons/textures/armory/cell.png"),
	"barrel": preload("res://assets/weapons/textures/armory/cooler.png"),
}
const FAMILY_COLORS := ["677064","77908e","6f6050","8d5739","566a77","91a99b","744d7f"]
const MAKER_COLORS := ["547c85","7c6a4e","64724f","aaa18a","8c948a","8b697c"]
const ACCENTS := ["c3a368","638499","b2794b","92a586","b9b4a2","9a769b"]
# Forward extent of the decorative end pieces, relative to the barrel marker.
const TIPS := {"powder":0.19, "air":0.34, "industrial":0.18, "fire":0.24, "gauss":0.41, "lab":0.16, "anomaly":0.33}
# This is an abstract display composition, intentionally not a real assembly.
const MOUNTS := {
	"frame": Vector3(0,0.025,0.02),
	"chamber": Vector3(-0.048,0.050,-0.060),
	"barrel": Vector3(0,0.038,-0.215),
	"drive": Vector3(0.042,0.062,0.052),
	"feed": Vector3(0,-0.052,-0.075),
	"grip": Vector3(0,-0.103,0.095),
	"stock": Vector3(0,0.006,0.239),
	"sight": Vector3(0,0.099,-0.012),
	"power": Vector3(0.069,0.011,0.130),
	"cooler": Vector3(0,0.081,-0.164),
	"aux": Vector3(-0.069,0.003,-0.125)
}
const SPREAD := {
	"frame": Vector3.ZERO, "chamber": Vector3(-0.25,0.18,-0.07),
	"barrel": Vector3(0,0,-0.29), "drive": Vector3(0.26,0.23,0.06),
	"feed": Vector3(0,-0.28,-0.14), "grip": Vector3(0,-0.29,0.17),
	"stock": Vector3(0,0,0.29), "sight": Vector3(0,0.34,0),
	"power": Vector3(0.29,-0.10,0.19), "cooler": Vector3(0.09,0.29,-0.20),
	"aux": Vector3(-0.29,-0.09,-0.17)
}
static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}
static var _assets: Dictionary = {}
static var _catalog: Dictionary = C.catalog()
static var _highlight: StandardMaterial3D
var slot_nodes: Dictionary = {}
var _signatures: Dictionary = {}
var _selected := ""
var _explode := 0.0

func set_weapon(gun: Dictionary, compact: bool = false) -> void:
	_ensure_markers()
	$DisplayFront.position.z = -0.34
	var parts: Dictionary = gun.get("parts", {})
	var family := str(gun.get("family", "powder"))
	var default_artisan := str(gun.get("maker", ""))
	for slot: String in C.SLOTS:
		if not parts.has(slot) or not parts[slot] is Dictionary:
			_remove_slot(slot)
			continue
		var p: Dictionary = parts[slot]
		var artisan := posmod(str(p.get("artisan",default_artisan)).hash(), ACCENTS.size())
		var key := str(p.get("key", ""))
		var condition := _wear(int(p.get("hp", 100)))
		var patched := bool(p.get("field_repaired", false))
		var signature: Array = [key, condition, patched, family, artisan, compact]
		if _signatures.get(slot, []) != signature:
			_remove_slot(slot)
			var anchor := Marker3D.new()
			anchor.name = "Part_" + slot
			anchor.set_meta("slot", slot)
			add_child(anchor)
			slot_nodes[slot] = anchor
			_signatures[slot] = signature
			anchor.position = MOUNTS[slot] + SPREAD[slot] * _explode
			var replacement := _custom_asset(key)
			if replacement != null:
				var instance := replacement.instantiate()
				anchor.add_child(instance)
				# Custom meshes receive the same per-piece condition treatment.
				if condition > 0 or patched:
					for mesh: MeshInstance3D in anchor.find_children("*", "MeshInstance3D", true, false):
						mesh.material_overlay = _finish(Color("685348"), 0.87, 0.12 + condition * 0.09)
			else:
				_decorate(anchor, slot, p, family, artisan, condition, patched, compact)
			_apply_selection(slot)
		var marker: Node3D = slot_nodes[slot]
		if slot == "barrel" and _custom_asset(key) == null:
			$DisplayFront.position.z = MOUNTS.barrel.z - TIPS.get(family,0.125)
		marker.set_meta("visual_id", key)
		marker.set_meta("part_id", p.get("id", -1))
		marker.set_meta("condition", condition)
		marker.set_meta("patched", patched)

func _ensure_markers() -> void:
	if has_node("DisplayGrip"):
		return
	for label: String in ["DisplayGrip","DisplayFront","DisplaySupport"]:
		var marker := Marker3D.new()
		marker.name = label
		marker.position = {
			"DisplayGrip": Vector3(0,-0.103,0.095),
			"DisplayFront": Vector3(0,0.038,-0.34),
			"DisplaySupport": Vector3(0,-0.045,-0.14)
		}[label]
		add_child(marker)

func _remove_slot(slot: String) -> void:
	if slot_nodes.has(slot):
		var node: Node = slot_nodes[slot]
		remove_child(node)
		node.queue_free()
		slot_nodes.erase(slot)
	_signatures.erase(slot)

func set_selected(slot: String) -> void:
	if slot == _selected:
		return
	var previous := _selected
	_selected = slot
	_apply_selection(previous)
	_apply_selection(slot)

func _apply_selection(slot: String) -> void:
	if not slot_nodes.has(slot):
		return
	if _highlight == null:
		_highlight = _finish(Color("e9c56b"), 0.56, 0.29)
		_highlight.emission_enabled = true
		_highlight.emission = Color("e9c56b")
		_highlight.emission_energy_multiplier = 0.55
	for mesh: MeshInstance3D in slot_nodes[slot].find_children("*", "MeshInstance3D", true, false):
		# Preserve an imported prop's wear overlay when deselecting.
		if not mesh.has_meta("condition_overlay"):
			mesh.set_meta("condition_overlay", mesh.material_overlay)
		mesh.material_overlay = _highlight if slot == _selected else mesh.get_meta("condition_overlay")

func set_exploded(amount: float) -> void:
	_explode = clampf(amount,0,1)
	for slot: String in slot_nodes:
		slot_nodes[slot].position = MOUNTS[slot] + SPREAD[slot] * _explode

static func _wear(hp: int) -> int:
	return 0 if hp >= 80 else (1 if hp >= 50 else (2 if hp >= 25 else 3))

static func _custom_asset(key: String) -> PackedScene:
	if not _catalog.has(key):
		return null
	if not _assets.has(key):
		_assets[key] = null
		for ext in [".glb", ".tscn"]:
			var path: String = ASSET_ROOT + key + ext
			if ResourceLoader.exists(path):
				_assets[key] = load(path) as PackedScene
				break
	return _assets[key]

func _decorate(anchor: Marker3D, slot: String, p: Dictionary, family: String, artisan: int, condition: int, patched: bool, compact: bool) -> void:
	var key := str(p.get("key",""))
	var part_family := str(p.get("family", family))
	var fam := maxi(0,C.FAMILIES.keys().find(part_family if part_family != "*" else family))
	var maker := clampi(int(p.get("maker",0)),0,MAKER_COLORS.size()-1)
	var grade := clampi(int(p.get("grade",0)),0,2)
	var special := C.SPECIAL.keys().find(key)
	var variation := fam * 2 + grade if special < 0 else 14 + special
	var body := Color(MAKER_COLORS[maker]).lerp(Color(FAMILY_COLORS[fam]),0.38)
	var accent := Color(ACCENTS[(artisan + maker + grade) % ACCENTS.size()])
	body = body.lerp(Color("574038"), condition * 0.16).darkened(condition * 0.045)
	if compact and patched:
		body = body.lerp(Color("486a75"),0.32)
	var surface: Texture2D = SURFACES.get(slot, ENAMEL)
	var tint := body.lightened(0.52 if slot in ["grip","power","feed"] else 0.18)
	var dark := _finish(Color("35322d").lerp(Color("684535"),condition * 0.12),0.87)
	# Stylized solid silhouettes only. No openings, interior geometry, or working joinery.
	var sizes := {
		"frame":Vector3(0.100,0.125,0.295),
		"chamber":Vector3(0.021,0.065,0.084),
		"barrel":Vector3(0.060,0.060,0.220),
		"drive":Vector3(0.032,0.054,0.077),
		"feed":Vector3(0.060,0.077,0.071),
		"grip":Vector3(0.044,0.113,0.061),
		"stock":Vector3(0.064,0.067,0.155),
		"sight":Vector3(0.044,0.035,0.060),
		"power":Vector3(0.034,0.061,0.088),
		"cooler":Vector3(0.075,0.036,0.087),
		"aux":Vector3(0.037,0.044,0.066)
	}
	var size: Vector3 = sizes[slot]
	if slot == "feed" and family == "powder":
		size.y *= 1.85
	elif slot == "frame" and family == "air":
		size *= Vector3(0.82,0.78,1.0)
	elif slot == "stock" and family == "industrial":
		size *= Vector3(1.3,1.55,1.0)
	var robust: float = [0.95,0.91,1.19,1.07,0.99,1.10,1.04][fam]
	size *= Vector3(robust, robust, 0.94 + float(variation) * 0.012)
	if grade == 1:
		size *= Vector3(1.18,1.12,1.06)
	elif grade == 2:
		size *= Vector3(1.30,1.20,1.05)
	# All silhouettes use sealed decorative shells.
	var shape := "box"
	if (fam in [1,4,5] and slot in ["frame","barrel","power","cooler"]) or (fam == 6 and slot in ["frame","chamber","aux"]):
		shape = "facet"
	elif grade == 2 or (grade == 1 and slot in ["chamber","drive","feed","stock","aux"]):
		shape = "facet"
	var rotation := Vector3(0,0,0)
	if slot == "grip":
		rotation.x = -0.22 if grade == 0 else -0.34
	if fam == 6 and slot in ["power","aux","sight"]:
		rotation.z = 0.23 if slot == "aux" else -0.19
	var finish := _finish(tint, 0.66 + condition * 0.08, 1.0, surface, shape == "box")
	_piece(anchor,shape,Vector3.ZERO,size,finish,rotation)
	# Large identifying forms stay visible in the raid, even without the small trim.
	if slot == "barrel" or slot == "cooler":
		_profile(anchor, slot, family, dark, condition, compact)
	if compact:
		return
	var secondary := _finish(accent.lightened(0.42).lerp(Color("6d4b37"), condition * 0.12), 0.54, 1.0, COPPER, true)
	# Nested display anchor supports replacement ornamental meshes without adding game joints.
	var decor := Marker3D.new()
	decor.name = "DecorAnchor"
	decor.position = Vector3(0,size.y*0.50,0)
	anchor.add_child(decor)
	# Every ID has distinct accent geometry, with wear and signature purely cosmetic.
	var badge_size := Vector3(size.x * 0.43, minf(0.012,size.y * 0.20), size.z * (0.22 + 0.035 * float(variation % 5)))
	var top := 0.42 if shape == "facet" else 0.49
	var badge_at := Vector3(size.x*0.08, size.y*top+badge_size.y*0.34, size.z*(0.18 if variation%2==0 else -0.18))
	badge_at = Basis.from_euler(rotation) * badge_at
	_piece(decor,"box",badge_at-decor.position,badge_size,secondary,rotation)
	var covered := slot == "barrel" or (slot == "cooler" and family in ["air","fire","lab"])
	if not covered and (grade > 0 or slot in ["frame","stock","grip"]):
		var edge_size := Vector3(size.x * 1.08,size.y * 0.25,maxf(0.012,size.z * (0.06+0.02*grade)))
		var edge_at := Vector3(0,size.y*(top-0.08),-size.z*0.27)
		_piece(anchor,"box",Basis.from_euler(rotation)*edge_at,edge_size,dark,rotation)
	if condition >= 1:
		_piece(decor,"box",Vector3(-size.x*0.22,0.002,size.z*0.20),Vector3(size.x*0.23,0.003,size.z*0.20),_finish(Color("a38f7c").darkened(condition*0.11),0.9),rotation)
	if condition >= 2:
		_piece(decor,"box",Vector3(size.x*0.27,0.003,-size.z*0.24),Vector3(size.x*0.35,0.004,size.z*0.28),_finish(Color("875636").darkened(condition*0.07),0.96),rotation)
	if patched:
		_piece(anchor,"box",Vector3(0,size.y*0.45,-size.z*0.05),Vector3(size.x*1.12,size.y*0.25,size.z*0.28),_finish(Color("486a75"),0.95),rotation)
	if slot == "frame":
		# A simple persistent color-and-stripe maker mark, independent of ownership.
		for i in range(1 + artisan % 3):
			_piece(anchor,"box",Vector3(-size.x*0.52, size.y*0.17,size.z*(0.12+0.12*i)),Vector3(0.005,size.y*0.35,0.009),secondary)

static func _profile(anchor: Marker3D, slot: String, family: String, dark: Material, wear: int, compact: bool) -> void:
	var fade := 0.1 * wear
	var steel := _finish(Color("a4adaf").darkened(fade),0.72,1.0,SURFACES.cooler,true)
	if slot == "cooler":
		match family:
			"fire":
				var red := _finish(Color("d4582f").darkened(fade),0.62)
				for side in [-1,1]:
					_piece(anchor,"facet",Vector3(side*0.063,0.035,0.045),Vector3(0.124,0.14,0.274),red)
					if not compact:
						for z in [-0.005,0.095]:
							_piece(anchor,"band",Vector3(side*0.063,0.035,z),Vector3(0.126,0.142,0.026),dark)
			"lab":
				var mint := _finish(Color("77e3b2").darkened(fade),0.45)
				var upright := Vector3(PI/2,0,0)
				_piece(anchor,"band",Vector3(0,0.04,0),Vector3(0.144,0.134,0.076),steel,upright)
				_piece(anchor,"facet",Vector3(0,0.12,0),Vector3(0.146,0.146,0.215),mint,upright)
				_piece(anchor,"band",Vector3(0,0.212,0),Vector3(0.111,0.111,0.038),dark,upright)
				if not compact:
					_piece(anchor,"band",Vector3(0,0.126,0),Vector3(0.164,0.164,0.022),dark,upright)
		return
	var tip: float = TIPS.get(family,0.125)
	var trim := _finish(Color("e5d7b6").darkened(fade),0.64)
	if not compact:
		# Overlap the adjoining shells without parenting across replaceable slots.
		var collar := _finish(Color("89939c").darkened(fade),0.74,1.0,SURFACES.cooler)
		_piece(anchor,"facet",Vector3(0,0,0.084),Vector3(0.093,0.094,0.15),collar)
	match family:
		"powder":
			_piece(anchor,"band",Vector3(0,0,-tip+0.077),Vector3(0.086,0.085,0.154),steel)
			_piece(anchor,"band",Vector3(0,0,-tip+0.04),Vector3(0.098,0.097,0.032),trim)
			_piece(anchor,"box",Vector3(0,0.057,-tip+0.035),Vector3(0.028,0.048,0.035),dark)
		"air":
			_piece(anchor,"band",Vector3(0,0,-tip/2),Vector3(0.033,0.034,tip),trim)
			_piece(anchor,"facet",Vector3(0,0.062,-0.035),Vector3(0.093,0.092,0.32),_finish(Color("70b5cf").darkened(fade),0.48))
			if not compact:
				_piece(anchor,"band",Vector3(0,0.062,-0.085),Vector3(0.098,0.098,0.032),steel)
				_piece(anchor,"band",Vector3(0,0,-tip+0.033),Vector3(0.05,0.05,0.065),steel)
		"industrial":
			if not compact:
				_piece(anchor,"facet",Vector3(0,0,-0.065),Vector3(0.165,0.123,0.146),dark)
			_piece(anchor,"box",Vector3(0,0,-tip+0.06),Vector3(0.228,0.156,0.12),_finish(Color("edaa39").darkened(fade),0.89))
			for side in [-1,1]:
				_piece(anchor,"box",Vector3(side*0.11,0,-tip+0.058),Vector3(0.038,0.195,0.106),steel)
				if not compact:
					_piece(anchor,"box",Vector3(side*0.132,0,-tip+0.058),Vector3(0.016,0.093,0.078),_finish(Color.WHITE.darkened(fade),0.7,1.0,SURFACES.aux,true))
		"fire":
			_piece(anchor,"band",Vector3(0,0,-tip/2+0.025),Vector3(0.074,0.078,tip-0.05),steel)
			_piece(anchor,"facet",Vector3(0,0,-tip+0.05),Vector3(0.135,0.135,0.1),_finish(Color("ff903e").darkened(fade),0.83))
		"gauss":
			var winding := _finish(Color.WHITE.darkened(fade),0.5,1.0,COPPER)
			_piece(anchor,"band",Vector3(0,0,-tip/2),Vector3(0.076,0.078,tip),trim)
			for z in [-0.105,-0.20,-0.295]:
				_piece(anchor,"band",Vector3(0,0,z),Vector3(0.148,0.161,0.05),winding)
			if not compact:
				_piece(anchor,"band",Vector3(0,0,-tip+0.04),Vector3(0.09,0.09,0.079),steel)
		"lab":
			_piece(anchor,"facet",Vector3(0,0,-tip+0.082),Vector3(0.154,0.14,0.164),_finish(Color("ccdad1").darkened(fade),0.72,1.0,SURFACES.chamber))
		"anomaly":
			var violet := _finish(Color("c491ed").darkened(fade),0.52)
			for side in [-1,1]:
				_piece(anchor,"facet",Vector3(-side*0.045,side*0.065,-tip/2),Vector3(0.08,0.094,0.37),violet,Vector3(side*0.42,side*0.28,0))
			if not compact:
				_piece(anchor,"band",Vector3(0,0,-0.058),Vector3(0.134,0.151,0.078),steel)

static func _finish(color: Color, rough: float, alpha: float = 1.0, texture: Texture2D = null, box_uv: bool = false) -> StandardMaterial3D:
	var cache_key := "%s|%.2f|%.2f|%s|%s" % [color.to_html(),rough,alpha,texture.resource_path if texture else "",box_uv]
	if not _materials.has(cache_key):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(color.r,color.g,color.b,alpha)
		material.albedo_texture = texture
		if box_uv:
			# The rounded shell retains BoxMesh's 3 × 2 UV grid.
			material.uv1_scale = Vector3(3, 2, 1)
		material.roughness = rough
		material.metallic = 0.20 if alpha == 1.0 else 0.0
		if alpha < 1.0:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_materials[cache_key] = material
	return _materials[cache_key]

# Round a shared unit cube. Keep the centre of each enamel panel flat and
# match normals across UV seams by projecting onto the same inner cube.
static func _rounded_box() -> ArrayMesh:
	var box := BoxMesh.new()
	box.subdivide_width = 4
	box.subdivide_height = 4
	box.subdivide_depth = 4
	var arrays := box.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	const GRID := [0.0,0.08,0.18,0.82,0.92,1.0]
	const ATLAS := Vector2(3,2)
	for i in points.size():
		var p := points[i]
		for axis in 3:
			p[axis] = GRID[roundi((p[axis]+0.5)*5)] - 0.5
		var core := p.clampf(-0.32,0.32)
		normals[i] = (p-core).normalized()
		points[i] = core + normals[i]*0.18
		var tile := uv[i]*ATLAS
		for axis in 2:
			var step := roundi(tile[axis]*5) % 5
			tile[axis] += GRID[step] - step*0.2
		uv[i] = tile/ATLAS
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TANGENT] = null
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result

static func _piece(parent: Node3D, shape: String, at: Vector3, size: Vector3, material: Material, rotation: Vector3 = Vector3.ZERO) -> void:
	var cache_key := shape
	if not _meshes.has(cache_key):
		if shape == "box":
			_meshes[cache_key] = _rounded_box()
		else:
			var primitive := CapsuleMesh.new()
			primitive.radial_segments = 20
			primitive.rings = 4
			primitive.radius = 0.5
			primitive.height = 5.0 if shape == "band" else 1.0
			_meshes[cache_key] = primitive
	var piece := MeshInstance3D.new()
	piece.mesh = _meshes[cache_key]
	piece.material_override = material
	piece.position = at
	piece.rotation = rotation
	if shape != "box":
		# The local length is size.z, including when a module stands upright.
		piece.rotation.x += PI * 0.5
		piece.scale = Vector3(size.x,size.z / (piece.mesh as CapsuleMesh).height,size.y)
	else:
		piece.scale = size
	parent.add_child(piece)
