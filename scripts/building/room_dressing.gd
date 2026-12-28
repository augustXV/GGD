extends RefCounted

const PROP := preload("res://scripts/visual/prop_visual.gd")
const WALL := preload("res://scripts/building/wall_attachment.gd")

# Empty packaging, cracked plaster, forgotten papers and small domestic odds
# and ends. Not supplies or carryable furniture: no new collisions or loot.
const LITTER := {
	"home": [["bunker_papers", Vector3(0.37,0.035,0.28)], ["retro_can",Vector3(0.10,0.09,0.16)], ["bunker_carton", Vector3(0.28,0.07,0.22)], ["retro_duck",Vector3(0.15,0.14,0.16)]],
	"utility": [["bunker_rope",Vector3(0.34,0.11,0.32)], ["bunker_papers",Vector3(0.42,0.035,0.30)], ["bunker_carton",Vector3(0.32,0.08,0.27)], ["custom_debris",Vector3(0.31,0.14,0.24)]],
	"damaged": [["custom_debris",Vector3(0.43,0.15,0.32)], ["bunker_papers",Vector3(0.36,0.025,0.31)], ["retro_can",Vector3(0.11,0.09,0.16)], ["bunker_carton",Vector3(0.32,0.06,0.26)]],
}
const COUNTER := [
	["dining_teapot",Vector3(0.27,0.24,0.24)],
	["retro_kettle",Vector3(0.28,0.29,0.24)],
	["dining_pitcher",Vector3(0.18,0.29,0.22)],
	["dining_pot",Vector3(0.31,0.22,0.27)],
	["dining_mug",Vector3(0.13,0.12,0.13)],
	["dining_plate",Vector3(0.27,0.045,0.27)],
]

static func rng_for(seed_value: int, address: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed_value,address,"room_dressing"])
	return rng

# Mount to a correctly centered pivot, so yaw never offsets the normalized GLB.
static func prop(parent: Node3D, key: String, center: Vector3, size: Vector3, yaw := 0.0) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "Dressing_" + key
	pivot.position = center
	pivot.rotation.y = yaw
	parent.add_child(pivot)
	var mounted := PROP.mount(pivot,key,Vector3.ZERO,size)
	if mounted == null:
		pivot.queue_free()
		return null
	pivot.add_to_group("room_dressing")
	pivot.set_meta("decor_key",key)
	for mesh: MeshInstance3D in mounted.find_children("*","MeshInstance3D",true,false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return pivot

# Only call along walls or beside existing fixtures, never in door approaches.
static func litter(parent: Node3D, at: Vector3, theme: String, rng: RandomNumberGenerator, count := 2) -> void:
	var entries: Array = LITTER[theme]
	var first := rng.randi_range(0,entries.size()-1)
	for index in range(count):
		var item: Array = entries[(first+index)%entries.size()]
		var size: Vector3 = item[1]
		var shift := Vector3(0.42 * index,0,rng.randf_range(-0.09,0.09))
		prop(parent,item[0],at+shift+Vector3.UP*(0.012+size.y*0.5),size,rng.randf_range(-PI,PI))

static func kitchen(parent: Node3D, surface: Vector3, rng: RandomNumberGenerator) -> void:
	var entry: Array = COUNTER[rng.randi_range(0,3)]
	var size: Vector3 = entry[1]
	prop(parent,entry[0],surface+Vector3.UP*size.y*0.5,size,rng.randf_range(-0.6,0.6))
	entry = COUNTER[rng.randi_range(4,5)]
	size = entry[1]
	prop(parent,entry[0],surface+Vector3(0.40,size.y*0.5,0),size)

static func stock_shelf(body: Node3D, size: Vector3, center := Vector3.ZERO) -> void:
	# Shelf tops in the 1.8 m bunker_shelf GLB are at 0.175, 0.625, 1.075 and 1.525 m.
	var across := size.x>size.z
	var width := maxf(size.x,size.z)
	var depth := minf(size.x,size.z)
	var variant := posmod(hash([body.position,center,body.get_parent_node_3d().position if body.get_parent_node_3d() else Vector3.ZERO]),4)
	for level in 4:
		if level==variant:
			continue
		var box := level<2 or variant==0
		var dim := Vector3(width*0.36,size.y*(0.19 if box else 0.08),depth*0.74)
		var x := width*(0.2 if (level+variant)%2 else -0.2)
		var y := size.y*((0.175+0.45*level)/1.8-0.5)+dim.y/2
		var offset := Vector3(x,y,0) if across else Vector3(0,y,x)
		prop(body,"bunker_carton" if box else "bunker_rope",center+offset,dim,0.0 if across else PI/2)

# Attached to actual wall geometry; uses the same fade as existing signage.
static func wall_prop(parent: Node3D, at: Vector3, normal: Vector3, key: String, size: Vector3, search_root: Node3D = null) -> void:
	var mount := WALL.mount(parent,at,normal,size.y,true,search_root)
	if mount == null:
		return
	mount.add_to_group("dressing_wall_mounts")
	prop(mount,key,Vector3(0,0,size.z*0.5),size)

static func public_wall(parent: Node3D, at: Vector3, normal: Vector3, theme: String, rng: RandomNumberGenerator, scope: Node3D) -> void:
	if theme == "utility":
		var choices := [["bunker_fusebox",Vector3(0.48,0.59,0.19)],["bunker_vent",Vector3(0.58,0.38,0.09)],["bunker_fire_extinguisher",Vector3(0.25,0.68,0.21)]]
		var entry: Array = choices[rng.randi_range(0,choices.size()-1)]
		wall_prop(parent,at,normal,entry[0],entry[1],scope)
	else:
		wall_prop(parent,at,normal,"bunker_clock",Vector3(0.34,0.34,0.10),scope)
