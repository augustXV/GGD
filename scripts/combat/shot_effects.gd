extends RefCounted

# Gameplay pellets, not separate physics bodies. One ammo cost and one noise event per shot.
const MASK := 1 | 4 | (1<<18)
static var _spark_material: StandardMaterial3D
static var _flash_material: StandardMaterial3D

# Legacy test hook; production calls CombatRules directly.
static func fire(actor: PlayerController, aim: Vector3, assisted: bool = false, cursor := Vector2.INF) -> Dictionary:
	return load("res://scripts/combat/combat_rules.gd").fire(actor, aim, assisted, cursor)

static func present(actor: PlayerController, outcome: Dictionary, assisted: bool = false) -> void:
	var forward: Vector3 = outcome.direction
	var origin := actor.visual_pivot.global_position
	var effects := Node3D.new()
	effects.name = "ShotEffects"
	actor.get_parent().add_child(effects)
	var muzzle := origin
	var held := actor.visual_pivot.get_node_or_null("ActorVisual/HeldWeaponVisual") as Node3D
	var candidate := origin + forward * 0.40 + actor.visual_pivot.global_basis.x * 0.22
	if held != null and held.is_visible_in_tree():
		candidate = held.call("front_point") if held.has_method("front_point") else held.to_global(Vector3(0.0, 0.055, -0.595))
	var clear := PhysicsRayQueryParameters3D.create(origin, candidate, MASK, [actor.get_rid()])
	if actor.get_world_3d().direct_space_state.intersect_ray(clear).is_empty():
		muzzle = candidate
	if held != null and held.has_method("kick"):
		held.call("kick")
	_flash(effects, muzzle, forward)
	_draw_paths(effects, muzzle, outcome)
	AudioManager.play_at("shot", muzzle, -5.0 if assisted else -2.0, 48.0)
	for impact: Dictionary in outcome.impacts:
		_impact(effects,impact.at,impact.normal,impact.organic)
	actor.get_tree().create_timer(0.50).timeout.connect(effects.queue_free)

# Short-lived traces use the resolved endpoints, including obstruction hits.
const TRACE_COLORS := {
	"air": Color("c2dfe68a"), "industrial": Color("ffac56dc"),
	"gauss": Color("77e9ffff"), "anomaly": Color("bc8affef"),
	"fire": Color("ff762e9c"), "lab": Color("b1ec6dac")
}

static func _draw_paths(parent: Node3D, muzzle: Vector3, outcome: Dictionary) -> void:
	var family: String = outcome.get("family", "powder")
	if not TRACE_COLORS.has(family): return
	var material := _material(TRACE_COLORS[family], true)
	var width := 0.035
	var duration := 0.09
	match family:
		"industrial": width = 0.085
		"gauss", "anomaly": width = 0.055
		"fire":
			width = 0.34
			duration = 0.19
		"lab":
			width = 0.09
			duration = 0.15
	for endpoint: Vector3 in outcome.paths:
		_trace(parent, muzzle, endpoint, material, width, duration)
	if not outcome.echo.is_empty():
		_trace(parent, outcome.echo[0], outcome.echo[1], material, width, duration)

static func _trace(parent: Node3D, start: Vector3, end: Vector3, material: StandardMaterial3D, width: float, duration: float) -> void:
	var length := start.distance_to(end)
	if length < 0.05: return
	var trace := _ball(parent, start.lerp(end, 0.5), Vector3(width, width, length), material)
	var up := Vector3.RIGHT if absf(start.direction_to(end).y) > 0.99 else Vector3.UP
	trace.look_at(end, up)
	var tween := trace.create_tween()
	tween.tween_property(trace, "scale", Vector3(0.001, 0.001, length), duration)
	tween.tween_callback(trace.queue_free)

static func _material(color: Color, emission: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = emission
	if emission:
		m.emission = color
		m.emission_energy_multiplier = 2.0
	return m

static func _ball(parent: Node3D, at: Vector3, dim: Vector3, material: StandardMaterial3D) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 6
	mesh.rings = 3
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	node.global_position = at
	node.scale = dim
	return node

static func _flash(parent: Node3D, at: Vector3, direction: Vector3) -> void:
	if _flash_material == null:
		_flash_material = _material(Color(1.0, 0.65, 0.22, 1.0), true)
	var flash := _ball(parent, at + direction * 0.12, Vector3(0.19, 0.18, 0.45), _flash_material)
	flash.look_at(at + direction * 2.0, Vector3.UP)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.65, 0.36)
	light.light_energy = 2.5
	light.omni_range = 2.4
	light.shadow_enabled = true
	parent.add_child(light)
	light.global_position = at
	var fade := parent.get_tree().create_timer(0.085)
	fade.timeout.connect(flash.queue_free)
	fade.timeout.connect(light.queue_free)
	_puff(parent, at + direction * 0.24, direction * 0.26 + Vector3.UP * 0.18, Color(0.43, 0.43, 0.40, 0.22), 0.12, 0.36)

static func _puff(parent: Node3D, at: Vector3, drift: Vector3, color: Color, start: float, finish: float) -> void:
	var mat := _material(color)
	var smoke := _ball(parent, at, Vector3.ONE * start, mat)
	var tween := parent.create_tween().set_parallel(true)
	tween.tween_property(smoke, "global_position", at + drift, 0.38)
	tween.tween_property(smoke, "scale", Vector3.ONE * finish, 0.38)
	tween.tween_property(mat, "albedo_color", Color(color.r, color.g, color.b, 0.0), 0.42)

static func _impact(parent: Node3D, at: Vector3, normal: Vector3, organic: bool) -> void:
	var color := Color(0.28, 0.18, 0.16, 0.42) if organic else Color(0.62, 0.57, 0.48, 0.38)
	_puff(parent, at, normal * 0.12 + Vector3.UP * 0.22, color, 0.07, 0.30)
	if organic:
		return
	if _spark_material == null:
		_spark_material = _material(Color(1.0, 0.72, 0.38, 0.93), true)
	for i in 3:
		var spark := _ball(parent, at, Vector3(0.018, 0.018, 0.07), _spark_material)
		var direction := (normal + Vector3(float(i - 1) * 0.6, 0.35 + i * 0.24, float(1 - i) * 0.4)).normalized()
		spark.look_at(at + direction, Vector3.UP if absf(direction.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT)
		var tween := parent.create_tween().set_parallel(true)
		tween.tween_property(spark, "global_position", at + direction * 0.40, 0.14)
		tween.tween_property(spark, "scale", Vector3.ZERO, 0.14)
