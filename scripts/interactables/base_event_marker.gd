extends InteractableBase

var event_id: int = 0
var clue_index: int = 0
var inspected: bool = false

func _ready() -> void:
	add_to_group("base_event_markers")
	collision_layer = PhysicsManager.TRIGGER_LAYER
	collision_mask = 0
	var shape_node := CollisionShape3D.new()
	var shape_box := BoxShape3D.new()
	shape_box.size = Vector3(0.5, 0.7, 0.5)
	shape_node.shape = shape_box
	shape_node.position.y = 0.35
	add_child(shape_node)
	var marker := MeshInstance3D.new()
	var mesh_box := BoxMesh.new()
	mesh_box.size = Vector3(0.32, 0.22, 0.32)
	marker.mesh = mesh_box
	marker.position.y = 0.14
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.88, 0.68, 0.22)
	mat.emission_enabled = true
	mat.emission = Color(0.55, 0.35, 0.08)
	marker.material_override = mat
	add_child(marker)
	if preload("res://scripts/visual/prop_visual.gd").mount(self, "bunker_papers", marker.position, mesh_box.size) != null:
		marker.hide()
	var label := Label3D.new()
	label.text = "Улика / извещение"
	label.position.y = 0.8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 25
	label.pixel_size = 0.012
	add_child(label)

func get_prompt_text() -> String:
	return "След отмечен" if inspected else "[SPACE] Осмотреть: " + display_name

func interact(actor: Node3D) -> void:
	if inspected or not is_instance_valid(actor) or actor.global_position.distance_to(global_position) > 3.0:
		return
	if BaseEventManager.inspect_clue(event_id, clue_index):
		inspected = true
		AudioManager.play_at("clue",global_position,-8.0,13.0)
		_notify_prompt_updated()
		visible = false
		collision_layer = 0