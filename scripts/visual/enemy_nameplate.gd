extends Label3D

var _body: Node3D
var _title := ""
var _last_state := -1

static func mount(body: Node3D, title: String, height: float) -> Label3D:
	var parent := body.get_node_or_null("ActorVisual") as Node3D
	if parent == null:
		parent = body
	var existing := parent.get_node_or_null("EnemyName") as Label3D
	if existing != null:
		return existing
	var label := new()
	label.name = "EnemyName"
	label.text = title
	label._body = body
	label._title = title
	label.font_size = 32
	label.outline_size = 7
	label.pixel_size = 0.011
	label.modulate = Color("#e6d6a9")
	label.outline_modulate = Color("#191612")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.visibility_range_end = 55.0
	label.position.y = height + 0.20
	parent.add_child(label)
	return label

# The isometric camera changes its orthographic size; keep text compact at every zoom.
func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	if is_instance_valid(_body) and _body.has_method("combat_readability"):
		var state := int(_body.call("combat_readability"))
		if state != _last_state:
			_last_state = state
			text = _title + (["", "\n! АТАКА", "\nПАУЗА"][state])
			modulate = [Color("#e6d6a9"), Color("#f0a05c"), Color("#9fc9b4")][state]
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var factor := camera.size / 14.0 * 800.0 / maxf(get_viewport().get_visible_rect().size.y, 1.0)
		if not is_equal_approx(scale.x, factor):
			scale = Vector3.ONE * factor