extends RefCounted

const LIBRARY := preload("res://scripts/expedition/worksite_variants.gd")

# A separate stream keeps catalogue edits out of the room's encounter RNG.
static func select_profile(seed_value: int, corner: int, activity: String, style: String, biome: String, allowed: Dictionary) -> Dictionary:
	var random := RandomNumberGenerator.new()
	random.seed = hash([seed_value,corner,activity,"worksite"])
	var production := activity in ["sew","sort","cast","seed","freeze"]
	var layouts := ["open","pair","through"]
	if corner < 2:
		layouts.append("passage")
	var profile := {
		"layout":layouts[random.randi_range(0,layouts.size()-1)],
		"shape":"any","annex":"sort" if production and allowed.has("sort") else activity,
		"pattern":"rows" if production else "banks",
		"annex_pattern":"perimeter","spacing":24.0,"equipment":[activity]
	}
	var total := 0
	var selected := {}
	for option: Dictionary in LIBRARY.PROFILES.get(activity,[]):
		if option.get("layout","open") not in layouts:
			continue
		if style not in option.get("styles",[style]) or biome not in option.get("biomes",[biome]):
			continue
		if not allowed.has(option.get("annex",profile.annex)):
			continue
		var weight := maxi(0,int(option.get("weight",1)))
		total += weight
		if weight > 0 and random.randi_range(1,total) <= weight:
			selected = option
	profile.merge(selected,true)
	profile.spacing = clampf(profile.spacing,18.0,30.0)
	var equipment := []
	for kind in profile.equipment:
		if allowed.has(kind):
			equipment.append(kind)
	profile.equipment = equipment if not equipment.is_empty() else [activity]
	return profile

# WorksiteLayout._fits adds 0.67 m on each side. Reserve a narrow spine
# between door approaches. Bend into the full rectangle before crossing an L.
static func aisles(area: Dictionary, targets: Array) -> Array[Rect2]:
	var paths: Array[Rect2] = []
	var bounds := Rect2(area.start,area.end-area.start)
	var hub: Vector2 = (area.notch+area.end)*0.5
	for target: Vector3 in targets:
		var p: Vector2 = Vector2(target.x,target.z)*area.side
		if not bounds.has_point(p) or (p.x<area.notch.x and p.y<area.notch.y):
			continue
		var elbow := Vector2(hub.x,p.y)
		if p.y < area.notch.y or (p.x >= area.notch.x and absf(p.y-hub.y)>absf(p.x-hub.x)):
			elbow = Vector2(p.x,hub.y)
		for segment in [[p,elbow],[elbow,hub]]:
			var a: Vector2 = segment[0]*area.side
			var b: Vector2 = segment[1]*area.side
			paths.append(Rect2(a,b-a).abs().grow(0.1))
	return paths

# Return candidates in local coordinates. Banks face a shared aisle, rows
# face the same direction, perimeter units leave the middle for traffic.
static func stations(length: float, width: float, pattern: String) -> Array:
	var rows := maxi(1,floori(width/3.65))
	var columns := maxi(1,floori(length/3.75))
	var points := []
	for row in rows:
		var depth := width*(row+0.5)/rows
		var facing := 1
		if pattern != "rows" and depth > width*0.5:
			facing = -1
		if pattern == "banks" and rows > 1:
			depth += signf(depth-width*0.5)*0.32
		for column in columns:
			var pos := length*(column+0.5)/columns
			if pattern == "perimeter":
				if row>0 and row<rows-1 and column>0 and column<columns-1:
					continue
				if rows>1:
					depth = lerpf(1.6,width-1.6,float(row)/(rows-1))
				if columns>1:
					pos = lerpf(2.0,length-2.0,float(column)/(columns-1))
			points.append(Vector3(pos,depth,facing))
	return points
