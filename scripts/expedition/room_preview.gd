extends Node3D
const PLANNER := preload("res://scripts/expedition/expedition_planner.gd")
const LAYOUT := preload("res://scripts/expedition/expedition_room_layout.gd")
const PROFILE := preload("res://scripts/expedition/expedition_floor_profile.gd")
const CFG := preload("res://data/default_expedition_config.tres")
var planner := PLANNER.new()
var generator: ExpeditionGenerator
var camera: Camera3D
var modules: OptionButton
var biome: OptionButton
var variant: OptionButton
var seed_number: SpinBox
var module_rotation: OptionButton
var status: Label
var room: ModularRoom
var angle := 0
var zoom := 1.0

func _ready() -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("151a1f")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.65,0.68,0.72)
	environment.environment.ambient_light_energy = 0.75
	add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55,-35,0)
	light.light_energy = 0.8
	light.shadow_enabled = true
	add_child(light)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true
	add_child(camera)
	generator = ExpeditionGenerator.new()
	add_child(generator)
	var layer := CanvasLayer.new()
	add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(12,12)
	panel.custom_minimum_size.x = 330
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04,0.05,0.06,0.96)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel",style)
	layer.add_child(panel)
	var form := VBoxContainer.new()
	panel.add_child(form)
	var header := Label.new()
	header.text = "DEV · Room preview"
	form.add_child(header)
	modules = _options(form,"Module",[])
	for path in [CFG.entry_room_path] + Array(CFG.standard_room_paths) + Array(CFG.unique_room_paths):
		modules.add_item(str(path).get_file().get_basename())
		modules.set_item_metadata(modules.item_count-1,path)
	modules.select(1 if modules.item_count > 1 else 0)
	biome = _options(form,"Biome",PROFILE.ORDINARY+PROFILE.SPECIAL+["DEFAULT"])
	variant = _options(form,"Furnishing",["AUTO"]+PROFILE.STYLE_TITLES.keys().filter(func(id): return id != "atrium"))
	var row := HBoxContainer.new()
	form.add_child(row)
	var label := Label.new()
	label.text = "Seed"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	seed_number = SpinBox.new()
	seed_number.min_value = 1
	seed_number.max_value = 2147483647
	seed_number.value = 54320
	row.add_child(seed_number)
	module_rotation = _options(form,"Rotation",["0°","90°","180°","270°"])
	var build := Button.new()
	build.text = "Rebuild module"
	build.pressed.connect(func(): rebuild.call_deferred())
	form.add_child(build)
	var turn := Button.new()
	turn.text = "Rotate camera 90°"
	turn.pressed.connect(func(): angle = (angle+1)%4; _frame_room())
	form.add_child(turn)
	var zoom_row := HBoxContainer.new()
	form.add_child(zoom_row)
	for direction in [-1,1]:
		var button := Button.new()
		button.text = "Zoom +" if direction < 0 else "Zoom −"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func(): zoom = clampf(zoom + float(direction)*0.15,0.55,1.60); _frame_room())
		zoom_row.add_child(button)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.x = 300
	form.add_child(status)
	call_deferred("rebuild")

func _options(form: VBoxContainer, title: String, values: Array) -> OptionButton:
	var row := HBoxContainer.new()
	form.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var result := OptionButton.new()
	for value in values:
		result.add_item(str(value))
	row.add_child(result)
	return result

func rebuild() -> bool:
	var scene := load(str(modules.get_item_metadata(modules.selected))) as PackedScene
	var plan: Dictionary = planner.single(scene,module_rotation.selected)
	if plan.is_empty() or not generator.assemble_plan(plan):
		status.text = "Cannot build module. Check registered scene metadata."
		return false
	room = generator._placed_rooms[0]
	var chosen_biome := biome.get_item_text(biome.selected)
	room.set_meta("floor_biome",chosen_biome)
	var rng := RandomNumberGenerator.new()
	var cell := room.get_center_cell()
	rng.seed = int(hash([int(seed_number.value),cell.x,cell.y]))
	var chosen := PROFILE.style_for(chosen_biome,rng,"passage")
	if variant.selected != 0:
		chosen = variant.get_item_text(variant.selected)
	if room.grid_size != Vector2i.ONE:
		chosen = "atrium"
	if room.category != ModularRoom.RoomCategory.ENTRY_LIFT:
		var greenhouse_hall := chosen_biome=="GREENHOUSE" and room.grid_size!=Vector2i.ONE
		if greenhouse_hall:
			chosen = PROFILE.DATA.landmark_styles[chosen_biome]
			room.set_meta("irrigation_distance",0)
		LAYOUT.furnish(room,chosen,rng,greenhouse_hall)
		preload("res://scripts/expedition/residential_art_pilot.gd").apply([room])
	else:
		chosen = "entry (authored geometry)"
	status.text = "%s · %s\n%d × %d cells · %d sockets" % [room.room_id,chosen,room.grid_size.x,room.grid_size.y,room.get_sockets().size()]
	_frame_room()
	return true

func _frame_room() -> void:
	if not is_instance_valid(room):
		return
	var center := room.to_global(Vector3(float(room.grid_size.x-1)*21,0,float(room.grid_size.y-1)*21))
	var size := 42.0*maxi(room.grid_size.x,room.grid_size.y)
	camera.size = size*1.35*zoom
	camera.h_offset = -size*0.24*zoom
	var offset := Vector3(1.0,1.35,1.0).normalized().rotated(Vector3.UP,float(angle)*PI*0.5)*size*2
	camera.position = center+offset
	camera.look_at(center,Vector3.UP)
