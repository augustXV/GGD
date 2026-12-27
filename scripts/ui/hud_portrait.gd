extends RefCounted

# Render the same licensed character model once, not a live second scene.
static func create() -> SubViewport:
	var viewport := SubViewport.new()
	viewport.name = "PortraitRender"
	viewport.size = Vector2i(132, 156)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.gui_disable_input = true
	return viewport

static func populate(viewport: SubViewport, data: ResidentData) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#34312b")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#d4c5ab")
	environment.ambient_light_energy = 0.65
	var world := WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	var actor := Node3D.new()
	viewport.add_child(actor)
	var spec: Array = ActorVisual.person(data, data == null)
	var visual := ActorVisual.mount(actor, actor, spec, false)
	if visual != null:
		visual.remove_from_group("actor_visuals")
		visual.set_process(false)
		if is_instance_valid(visual._animator):
			visual._animator.advance(0)
			visual._animator.pause()
	var key := DirectionalLight3D.new()
	key.light_color = Color("#fff0da")
	key.light_energy = 1.4
	key.rotation_degrees = Vector3(-30, 145, 0)
	viewport.add_child(key)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var broad_head: bool = str(spec[0]) in ["warden", "guard", "scavenger", "woman_survivor", "hazmat"]
	camera.size = maxf(0.64, float(spec[2]) * (0.56 if broad_head else 0.40))
	var target := Vector3(0, float(spec[2]) * 0.88, 0)
	if visual != null:
		for node: Node in visual.find_children("*", "Skeleton3D", true, false):
			var rig := node as Skeleton3D
			var head := rig.find_bone("Head")
			if head >= 0:
				rig.force_update_all_bone_transforms()
				target = rig.to_global(rig.get_bone_global_pose(head).origin) + Vector3.UP * float(spec[2]) * (0.16 if broad_head else 0.05)
				break
	viewport.add_child(camera)
	camera.position = target + Vector3(0.36, 0.06, -2.4)
	camera.look_at(target)
	camera.make_current()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
