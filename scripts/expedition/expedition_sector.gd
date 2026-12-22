class_name ExpeditionSector
extends BuildingFloor

const CLUSTER_SCENE_PATH := "res://scenes/expedition/clusters/cluster_base.tscn"
const DEF_PATHS: Dictionary = {
	"entry": "res://data/expedition/cluster_entry.tres",
	"section": "res://data/expedition/cluster_section.tres",
	"hangar": "res://data/expedition/cluster_hangar.tres",
	"tech": "res://data/expedition/cluster_tech.tres",
	"anomaly": "res://data/expedition/cluster_anomaly.tres",
}
const ENEMY_SCENE_PATH := "res://scenes/enemy_possessed.tscn"
const BACKGROUND_TICK: float = 1.0
const NAV_INSET: float = 0.35

var sector_kind: String = "shallow"
var expedition_config: ExpeditionConfig
var placements: Array[Dictionary] = []
var clusters: Array[ExpeditionCluster] = []
var entry_cluster: ExpeditionCluster = null

var _damage_acc: float = 0.0
var _tick_acc: float = 0.0
var _exit_distances: Dictionary = {}
var _indicators: Array[Dictionary] = []

func build(kind: String, cfg: ExpeditionConfig) -> void:
	sector_kind = kind
	expedition_config = cfg
	floor_display_name = "Секретный сектор (вентиляция)" if kind == "secret" else "Сектор вылазки (%s)" % kind
	var defs: Dictionary = {}
	for key: String in DEF_PATHS.keys():
		defs[key] = load(str(DEF_PATHS[key]))
	var generator := ExpeditionClusterGenerator.new()
	placements = generator.generate(cfg, defs, kind)
	var cluster_scene: PackedScene = load(CLUSTER_SCENE_PATH) as PackedScene
	for i: int in range(placements.size()):
		var placement: Dictionary = placements[i]
		var cluster: ExpeditionCluster = cluster_scene.instantiate() as ExpeditionCluster
		add_child(cluster)
		var center: Vector2 = placement["center"]
		cluster.position = Vector3(center.x, 0.0, center.y)
		cluster.setup(placement["def"] as ExpeditionClusterDef, i, placement["links"] as Array[Dictionary])
		clusters.append(cluster)
	entry_cluster = clusters[0]
	_configure_loot()
	_build_navigation()
	_build_passage_indicators()
	_spawn_initial_enemies()
	GameManager.phase_changed.connect(_on_phase_changed_recolor)

func get_entry_position() -> Vector3:
	if entry_cluster != null:
		return entry_cluster.get_evac_position()
	return global_position + Vector3(0.0, 0.3, 0.0)

func light_cluster(cluster: ExpeditionCluster) -> void:
	cluster.set_lit(true)

func spawn_threat_wave(count: int) -> int:
	var cap: int = expedition_config.max_enemies + expedition_config.siren_extra_enemies + expedition_config.samosbor_extra_enemies
	var to_spawn: int = mini(count, maxi(0, cap - _count_own_enemies()))
	if to_spawn <= 0:
		return 0
	var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	var spawned: int = 0
	for i: int in range(to_spawn):
		var cluster: ExpeditionCluster = _random_cluster(false)
		if cluster == null:
			break
		var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
		add_child(enemy)
		enemy.global_position = _spawn_point_in(cluster)
		spawned += 1
	return spawned

func _process(delta: float) -> void:
	if GameManager.is_game_over or expedition_config == null:
		return
	_tick_acc += delta
	if _tick_acc < BACKGROUND_TICK:
		return
	_tick_acc -= BACKGROUND_TICK
	var player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	if player == null or player.get_floor_index() != floor_index:
		return
	var rate: float = expedition_config.background_hp_per_sec
	if GameManager.is_samosbor_active():
		rate += expedition_config.samosbor_hp_per_sec
	_damage_acc += rate * BACKGROUND_TICK
	if _damage_acc >= 1.0:
		var dmg: int = int(_damage_acc)
		_damage_acc -= float(dmg)
		player.take_damage(dmg)

func _configure_loot() -> void:
	for cluster: ExpeditionCluster in clusters:
		for child: Node in cluster.get_children():
			var box: LootContainer = child as LootContainer
			if box == null:
				continue
			if sector_kind == "secret":
				box.loot_items = expedition_config.loot_secret.duplicate()
			if cluster.def.archetype == "section" and cluster.cluster_index == placements.size() - 1:
				box.bonus_find = expedition_config.story_find_reward.duplicate()
				box.bonus_message = "Сюжетная находка: журнал пропавшей экспедиции. Блок должен узнать правду."

func _spawn_initial_enemies() -> void:
	var enemy_packed: PackedScene = load(ENEMY_SCENE_PATH) as PackedScene
	for cluster: ExpeditionCluster in clusters:
		if cluster.def.archetype == "entry":
			continue
		var count: int = 1 + cluster.def.enemy_bonus
		if cluster.def.archetype == "anomaly":
			count = 1
		for i: int in range(count):
			if _count_own_enemies() >= expedition_config.max_enemies:
				return
			var enemy: PossessedEnemy = enemy_packed.instantiate() as PossessedEnemy
			add_child(enemy)
			enemy.global_position = _spawn_point_in(cluster)

func _spawn_point_in(cluster: ExpeditionCluster) -> Vector3:
	var half: Vector2 = cluster.def.size * 0.5 - Vector2(1.5, 1.5)
	return cluster.global_position + Vector3(randf_range(-half.x, half.x), 0.3, randf_range(-half.y, half.y))

func _random_cluster(include_entry: bool) -> ExpeditionCluster:
	var candidates: Array[ExpeditionCluster] = []
	for cluster: ExpeditionCluster in clusters:
		if include_entry or cluster.def.archetype != "entry":
			candidates.append(cluster)
	if candidates.is_empty():
		return null
	return candidates[randi() % candidates.size()]

func _count_own_enemies() -> int:
	var count: int = 0
	for node: Node in get_tree().get_nodes_in_group("enemies"):
		var enemy: PossessedEnemy = node as PossessedEnemy
		if enemy != null and enemy.get_floor_index() == floor_index:
			count += 1
	return count

func _build_navigation() -> void:
	var region := NavigationRegion3D.new()
	region.navigation_mesh = NavGrid.to_mesh(NavGrid.from_regions(_nav_regions()), 0.5)
	add_child(region)

func _nav_regions() -> Array[Rect2]:
	var regions: Array[Rect2] = []
	var i: float = NAV_INSET
	for idx: int in range(placements.size()):
		var placement: Dictionary = placements[idx]
		var cluster_def: ExpeditionClusterDef = placement["def"]
		var rect: Rect2 = cluster_def.rect_at(placement["center"])
		if cluster_def.pockets.is_empty():
			regions.append(rect.grow(-i))
		else:
			regions.append(Rect2(rect.position.x + i, -1.5 + i, rect.size.x - 2.0 * i, 3.0 - 2.0 * i))
			for pocket: Rect2 in cluster_def.pockets:
				var world_pocket := Rect2(rect.position + pocket.position, pocket.size)
				regions.append(world_pocket.grow(-i))
				var cx: float = world_pocket.get_center().x
				if pocket.position.y > 0.0:
					regions.append(Rect2(cx - 0.8, world_pocket.position.y - i, 1.6, 2.0 * i))
				else:
					regions.append(Rect2(cx - 0.8, world_pocket.end.y - i, 1.6, 2.0 * i))
		for link: Dictionary in placement["links"]:
			var dir: Vector2i = link["dir"]
			if dir != Vector2i.RIGHT and dir != Vector2i.DOWN:
				continue
			var other: Dictionary = placements[int(link["other"])]
			var other_rect: Rect2 = (other["def"] as ExpeditionClusterDef).rect_at(other["center"])
			var mid: Vector2 = link["mid"]
			var pw: float = expedition_config.passage_width * 0.5 - 0.2
			if dir == Vector2i.RIGHT:
				regions.append(Rect2(rect.end.x - i, mid.y - pw, other_rect.position.x + i - rect.end.x + i, 2.0 * pw))
			else:
				regions.append(Rect2(mid.x - pw, rect.end.y - i, 2.0 * pw, other_rect.position.y + i - rect.end.y + i))
	return regions

func _build_passage_indicators() -> void:
	_exit_distances = _bfs_distances()
	var mat_red: StandardMaterial3D = _make_indicator_material(Color(1.0, 0.15, 0.1))
	var mat_blue: StandardMaterial3D = _make_indicator_material(Color(0.2, 0.5, 1.0))
	var mat_green: StandardMaterial3D = _make_indicator_material(Color(0.25, 1.0, 0.35))
	var lamp_y: float = expedition_config.wall_height + 0.3
	for i: int in range(placements.size()):
		var placement: Dictionary = placements[i]
		var archetype: String = (placement["def"] as ExpeditionClusterDef).archetype
		for link: Dictionary in placement["links"]:
			var dir: Vector2i = link["dir"]
			if dir != Vector2i.RIGHT and dir != Vector2i.DOWN:
				continue
			var other_idx: int = link["other"]
			var other_archetype: String = (placements[other_idx]["def"] as ExpeditionClusterDef).archetype
			var mat: StandardMaterial3D = null
			var toward_exit: bool = false
			if archetype == "anomaly" or other_archetype == "anomaly" or archetype == "hangar" or other_archetype == "hangar":
				mat = mat_red
			elif archetype == "tech" or other_archetype == "tech":
				mat = mat_blue
			elif int(_exit_distances.get(other_idx, 999)) < int(_exit_distances.get(i, 999)):
				mat = mat_green
				toward_exit = true
			if mat == null:
				continue
			var mid: Vector2 = link["mid"]
			var lamp := CSGBox3D.new()
			lamp.size = Vector3(0.7, 0.25, 0.7)
			lamp.material = mat
			lamp.position = Vector3(mid.x, lamp_y, mid.y)
			add_child(lamp)
			var glow := OmniLight3D.new()
			glow.light_color = mat.emission
			glow.light_energy = 0.9
			glow.omni_range = 3.5
			glow.position = Vector3(mid.x, lamp_y, mid.y)
			add_child(glow)
			_indicators.append({"mesh": lamp, "light": glow, "toward_exit": toward_exit})

func _bfs_distances() -> Dictionary:
	var distances: Dictionary = {0: 0}
	var queue: Array[int] = [0]
	while not queue.is_empty():
		var idx: int = queue.pop_front()
		for link: Dictionary in placements[idx]["links"]:
			var other: int = link["other"]
			if not distances.has(other):
				distances[other] = int(distances[idx]) + 1
				queue.append(other)
	return distances

func _make_indicator_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.5
	return mat

func _on_phase_changed_recolor(phase: int, _day: int) -> void:
	var urgent: bool = phase != GameManager.Phase.DAY
	var color: Color = Color(1.0, 0.7, 0.15) if urgent else Color(0.25, 1.0, 0.35)
	for indicator: Dictionary in _indicators:
		if not bool(indicator["toward_exit"]):
			continue
		var mesh: CSGBox3D = indicator["mesh"] as CSGBox3D
		var light: OmniLight3D = indicator["light"] as OmniLight3D
		if mesh != null and mesh.material is StandardMaterial3D:
			var mat: StandardMaterial3D = mesh.material as StandardMaterial3D
			mat.albedo_color = color
			mat.emission = color
		if light != null:
			light.light_color = color
