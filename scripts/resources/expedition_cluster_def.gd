class_name ExpeditionClusterDef
extends Resource

@export var archetype: String = "section"
@export var size := Vector2(24.0, 16.0)
@export var exits_north: bool = true
@export var exits_south: bool = true
@export var exits_east: bool = true
@export var exits_west: bool = true
@export var wall_material: String = "wall_exp_ruined_soot"
@export var pocket_material: String = "wall_base_apartment_wallpaper"
@export var pockets: Array[Rect2] = []
@export var enemy_bonus: int = 0
@export var loot_bonus: Dictionary = {}
@export var is_dead_end: bool = false

func has_exit(dir: Vector2i) -> bool:
	if dir == Vector2i.UP:
		return exits_north
	if dir == Vector2i.DOWN:
		return exits_south
	if dir == Vector2i.RIGHT:
		return exits_east
	if dir == Vector2i.LEFT:
		return exits_west
	return false

func rect_at(center: Vector2) -> Rect2:
	return Rect2(center - size * 0.5, size)
