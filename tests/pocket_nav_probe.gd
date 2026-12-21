extends Node

var _frame: int = 0
var _attempt: int = 0

func _ready() -> void:
	var packed: PackedScene = load("res://scenes/main_test.tscn") as PackedScene
	var main: Node = packed.instantiate()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred("current_scene", main)

func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 60:
		ExpeditionManager.start_expedition("shallow")
	if _frame == 120:
		var sector: ExpeditionSector = ExpeditionManager.active_sector
		var has_pockets: bool = false
		for cluster: ExpeditionCluster in sector.clusters:
			if not cluster.def.pockets.is_empty():
				has_pockets = true
		if not has_pockets and _attempt < 8:
			_attempt += 1
			ExpeditionManager.evacuate()
			ExpeditionManager.start_expedition("shallow")
			_frame = 110
			return
		var fails: int = 0
		var checked: int = 0
		var map: RID = sector.get_world_3d().navigation_map
		for cluster: ExpeditionCluster in sector.clusters:
			var rect: Rect2 = cluster.def.rect_at(Vector2(cluster.position.x, cluster.position.z))
			for pocket: Rect2 in cluster.def.pockets:
				var world_pocket := Rect2(rect.position + pocket.position, pocket.size)
				var target := Vector3(world_pocket.get_center().x, 0.5, world_pocket.get_center().y) + sector.global_position
				var from: Vector3 = cluster.global_position + Vector3(0.0, 0.5, 0.0)
				var path: PackedVector3Array = NavigationServer3D.map_get_path(map, from, target, true)
				checked += 1
				if path.size() < 2 or path[path.size() - 1].distance_to(target) > 1.5:
					fails += 1
					print("POCKET NAV FAIL cluster %d" % cluster.cluster_index)
		var last: ExpeditionCluster = sector.clusters[sector.clusters.size() - 1]
		var cross: PackedVector3Array = NavigationServer3D.map_get_path(map, sector.get_entry_position(), last.global_position + Vector3(0.0, 0.5, 0.0), true)
		var cross_ok: bool = cross.size() >= 2 and cross[cross.size() - 1].distance_to(last.global_position + Vector3(0.0, 0.5, 0.0)) < 2.0
		if not cross_ok:
			fails += 1
		print("CROSS-CLUSTER NAV: %s (%d points)" % ["OK" if cross_ok else "FAIL", cross.size()])
		print("POCKET NAV: %s (%d pockets)" % ["OK" if fails == 0 else "FAIL", checked])
		get_tree().quit(1 if fails > 0 else 0)