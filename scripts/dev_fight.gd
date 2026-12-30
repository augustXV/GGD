extends Node
## Temporary combat laboratory. Uses stock actor, AI, armory, HUD and physics.
const PLAYER := preload("res://scenes/player.tscn")
const POSSESSED := preload("res://scenes/enemy_possessed.tscn")
const CAMERA := preload("res://scenes/iso_camera.tscn")
const HUD := preload("res://scenes/hud.tscn")
const DOOR := preload("res://scenes/interactables/blast_door.tscn")
const RESIDENTS := [preload("res://data/residents/marina.tres"), preload("res://data/residents/palych.tres")]
const DEFAULTS := {"seed": 54320, "squad": 3, "enemies": 1, "kind": 0, "scenario": 0, "hp": 100, "ammo": 24, "weapon": 0, "meds": 6, "contamination": 0, "light": 0, "phase": 0}
var arena: Node3D
var rig: IsoCameraRig
var squad: SquadManager
var hud: HudController
var door: BlastDoor
var region: NavigationRegion3D
var foes: Array[Node3D] = []
var panel: PanelContainer
var fields: Dictionary = {}
var log_text: Label
var summary: Label
var entries: Array[String] = []
var events: Array[Dictionary] = []
var options: Dictionary = DEFAULTS.duplicate()
var busy := false
var ready_for_test := false
var _refresh := 0.0
var _frame_samples: Array[float] = []
var _input_started := -1
var _last_input_ms := -1.0
var _last_shots := 0
var _last_kills := 0
var _last_ammo := 0
var _step := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_panel()
	GameManager.noise_made.connect(_on_noise)
	EconomyManager.status_message.connect(func(message: String): _record("status", message))
	call_deferred("_start")

func _start() -> void:
	await rebuild(DEFAULTS)
	ready_for_test = true
	panel.show()
	get_tree().paused = true

func _build_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	var toggle := Button.new()
	toggle.text = "F2 | Fight lab"
	toggle.position = Vector2(12, 12)
	toggle.focus_mode = Control.FOCUS_NONE
	layer.add_child(toggle)
	toggle.pressed.connect(func(): _toggle_panel())
	panel = PanelContainer.new()
	panel.position = Vector2(12, 44)
	panel.custom_minimum_size.x = 340
	layer.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(365, 590)
	panel.add_child(scroll)
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = 345
	scroll.add_child(form)
	var title := Label.new()
	title.text = "FIGHT CORE / TEMPORARY SESSION"
	form.add_child(title)
	_number(form, "seed", "Seed", 1, 2147483647)
	_number(form, "squad", "Squad", 1, 3)
	_number(form, "enemies", "Enemies", 0, 20)
	_choice(form, "kind", "Enemy", ["Possessed", "Slimeneek", "Lampovik", "Mixed"])
	_choice(form, "scenario", "Layout", ["Open room", "Wall / doorway", "Close encounter", "Anomaly"])
	_number(form, "hp", "Starting HP (%)", 1, 100)
	var models := []
	for family in Armory.C.FAMILIES:
		models.append("Самопал" if family == "powder" else Armory.C.FAMILIES[family][1])
	_choice(form, "weapon", "Leader weapon", models)
	_number(form, "ammo", "Ammo", 0, 30)
	_number(form, "meds", "Chemistry / meds", 0, 30)
	_number(form, "contamination", "Contamination", 0, 100)
	_choice(form, "light", "Light", ["Ambient + flashlight", "Dark + flashlight", "Dark / flashlight off"])
	_choice(form, "phase", "Phase (local only)", ["DAY", "SIREN", "SAMOSBOR"])
	var reset := Button.new()
	reset.text = "Create / reset scenario"
	form.add_child(reset)
	reset.pressed.connect(func(): _apply_panel.call_deferred())
	var step := Button.new()
	step.text = "Step one physics tick"
	form.add_child(step)
	step.pressed.connect(func():
		if not busy and not GameManager.is_game_over:
			_step = true
			get_tree().paused = false)
	summary = Label.new()
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(summary)
	log_text = Label.new()
	log_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_text.custom_minimum_size.x = 320
	form.add_child(log_text)
	panel.hide()

func _row(form: VBoxContainer, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	form.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row

func _number(form: VBoxContainer, key: String, title: String, low: int, high: int) -> void:
	var box := SpinBox.new()
	box.min_value = low
	box.max_value = high
	box.value = DEFAULTS[key]
	fields[key] = box
	_row(form, title).add_child(box)

func _choice(form: VBoxContainer, key: String, title: String, choices: Array) -> void:
	var box := OptionButton.new()
	for choice: String in choices:
		box.add_item(choice)
	box.select(DEFAULTS[key])
	fields[key] = box
	_row(form, title).add_child(box)

func _apply_panel() -> void:
	var preset: Dictionary = {}
	for key: String in fields:
		var control: Control = fields[key]
		preset[key] = int(control.value) if control is SpinBox else control.selected
	await rebuild(preset)
	panel.hide()

func _toggle_panel() -> void:
	if busy: return
	panel.visible = not panel.visible
	get_tree().paused = panel.visible or GameManager.is_game_over

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F2:
		_toggle_panel()
		get_viewport().set_input_as_handled()
	elif not busy and not get_tree().paused and event.is_action_pressed("attack"):
		_input_started = Time.get_ticks_usec()
		_clear_pending_input.call_deferred()

func _clear_pending_input() -> void:
	_input_started = -1



func _physics_process(_delta: float) -> void:
	if _step:
		_step = false
		_pause_after_step.call_deferred()

func _pause_after_step() -> void:
	if panel.visible: get_tree().paused = true

func _record(kind: String, message: String) -> void:
	if busy: return
	events.append({"type": kind, "message": message, "tick": Engine.get_physics_frames()})
	if events.size() > 200: events.pop_front()
	entries.append("%s: %s" % [kind, message])
	if entries.size() > 5: entries.pop_front()

func _on_noise(_pos: Vector3, radius: float) -> void:
	_record("noise", "%.1f" % radius)
	if _input_started >= 0:
		_last_input_ms = (Time.get_ticks_usec() - _input_started) / 1000.0
		_record("input", "Observed attack noise in %.3f ms" % _last_input_ms)
		_input_started = -1

func _process(delta: float) -> void:
	if busy or not is_instance_valid(squad): return
	if not get_tree().paused:
		_frame_samples.append(delta * 1000.0)
		if _frame_samples.size() > 600: _frame_samples.pop_front()
	_refresh += delta
	if _refresh < 0.2: return
	_refresh = 0.0
	var shots := 0
	for gun: Dictionary in Armory.guns.values(): shots += int(gun.shots)
	if shots != _last_shots:
		_record("shots", "%d (+%d)" % [shots, shots - _last_shots])
		_last_shots = shots
	var leader := squad.get_active_leader()
	var ammo := Armory.ready_rounds(leader) if is_instance_valid(leader) else 0
	if ammo != _last_ammo:
		_record("ammo", str(ammo))
		_last_ammo = ammo
	if GameManager.kill_count != _last_kills:
		_last_kills = GameManager.kill_count
		_record("kills", str(_last_kills))
	var p: PackedFloat32Array = PackedFloat32Array(_frame_samples)
	p.sort()
	var p95 := p[int((p.size() - 1) * 0.95)] if not p.is_empty() else 0.0
	summary.text = "Seed %d | alive %d | shots %d | ammo %d\nFPS %d | frame p95 %.2f ms | CPU process %.2f / physics %.2f ms\nRAM %.1f MiB (static) | input→noise %.2f ms" % [options.seed, get_tree().get_nodes_in_group("enemies").size(), shots, ammo, Engine.get_frames_per_second(), p95, Performance.get_monitor(Performance.TIME_PROCESS)*1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0, OS.get_static_memory_usage()/1048576.0, _last_input_ms]
	log_text.text = "\n".join(entries)

func _block(parent: Node3D, at: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	cube.material = mat
	mesh.mesh = cube
	body.add_child(mesh)
	parent.add_child(body)
	body.position = at
	return body

func rebuild(preset: Dictionary) -> bool:
	if busy: return false
	busy = true
	get_tree().paused = false
	if is_instance_valid(arena):
		arena.process_mode = Node.PROCESS_MODE_DISABLED
		# No active ExpeditionSector in the lab: detach its temporary squad before reset_run.
		ExpeditionManager.squad_manager = null
		ExpeditionManager.is_expedition_active = false
		arena.queue_free()
		await get_tree().process_frame
	GameManager.reset_run()
	DialogueManager.close_dialogue()
	options = DEFAULTS.duplicate()
	options.merge(preset, true)
	seed(int(options.seed))
	GameManager.set_combat_seed(int(options.seed))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(options.seed)
	arena = Node3D.new()
	arena.name = "FightArena"
	arena.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(arena)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#181c20")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#b7c0c6")
	environment.ambient_light_energy = 0.64 if options.light == 0 else 0.10
	env.environment = environment
	arena.add_child(env)
	var light := OmniLight3D.new()
	light.position = Vector3(1, 3.2, 0)
	light.light_color = Color("#dfbc8e")
	light.light_energy = 1.8 if options.light == 0 else 0.0
	light.omni_range = 10.0
	light.shadow_enabled = true
	arena.add_child(light)
	region = NavigationRegion3D.new()
	var nav := NavigationMesh.new()
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask = 1
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.agent_radius = 0.5
	nav.agent_height = 2.0
	nav.agent_max_climb = 0.5
	region.navigation_mesh = nav
	arena.add_child(region)
	_block(region, Vector3(0,-0.15,0), Vector3(24,0.3,20), Color("#55534e"))
	for x: float in [-12.0,12.0]:
		_block(region, Vector3(x,0.75,0), Vector3(0.35,1.5,20), Color("#76766a"))
	for z: float in [-10.0,10.0]:
		_block(region, Vector3(0,0.75,z), Vector3(24,1.5,0.35), Color("#76766a"))
	if options.scenario == 1:
		_block(region, Vector3(0,1.2,-4), Vector3(0.40,2.4,8), Color("#777970"))
		_block(region, Vector3(0,1.2,4.7), Vector3(0.40,2.4,2.8), Color("#777970"))
		door = DOOR.instantiate() as BlastDoor
		arena.add_child(door)
		door.position = Vector3(0,0,1.65)
		door.close()
	else:
		door = null
	region.bake_navigation_mesh(false)
	if options.scenario == 3:
		var zone := AnomalyZone.new()
		zone.collision_layer = 0
		zone.collision_mask = 2
		var collider := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(4,2,4)
		collider.shape = shape
		zone.add_child(collider)
		var marker := MeshInstance3D.new()
		var tile := PlaneMesh.new()
		tile.size = Vector2(4,4)
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#31584a")
		tile.material = material
		marker.mesh = tile
		marker.position.y = 0.03
		zone.add_child(marker)
		arena.add_child(zone)
		zone.position = Vector3(-2,0,0)
	rig = CAMERA.instantiate() as IsoCameraRig
	arena.add_child(rig)
	rig.register_floor(0, Vector3.ZERO)
	rig.configure_floors(0,0)
	var members: Array[PlayerController] = []
	for i: int in range(int(options.squad)):
		var person := PLAYER.instantiate() as PlayerController
		person.camera_rig = rig
		if i == 0:
			person.resident_data = ResidentData.new()
			person.resident_data.is_warden = true
			person.resident_data.resident_name = Armory.WARDEN
		else:
			person.resident_data = RESIDENTS[i-1].duplicate()
		arena.add_child(person)
		person.position = Vector3(-5.0 - (i * 1.2),0.05, (i-1)*1.4)
		person.current_hp = maxi(1,roundi(person.weapon_config.max_hp * float(options.hp)/100.0))
		person.contamination = int(options.contamination)
		person.set_flashlight_enabled(options.light != 2)
		person.hp_changed.connect(func(hp: int, _max_hp: int): _record("HP", "%d: %d" % [i+1,hp]))
		person.contamination_changed.connect(func(value: int): _record("contamination", "%d: %d" % [i+1,value]))
		if i == 0 and options.weapon > 0 and options.weapon < Armory.C.FAMILIES.size():
			var family: String = Armory.C.FAMILIES.keys()[options.weapon]
			var pieces := {}
			for slot in Armory.C.SLOTS:
				pieces[slot] = Armory.make_part(family + "_" + slot + "_0")
			var gun := Armory._assemble(family, pieces, Armory.C.FAMILIES[family][1], "Fight lab")
			Armory.assign(gun.id, Armory.owner_name(person))
			Armory.ammo[gun.stats.ammo] = int(options.ammo)
		Armory.deploy(person)
		members.append(person)
	for a: PlayerController in members:
		for b: PlayerController in members:
			if a != b: a.add_collision_exception_with(b)
	squad = SquadManager.new()
	arena.add_child(squad)
	squad.setup_squad(members, rig, Vector3(-8,0,5))
	squad.leader_changed.connect(func(_actor: PlayerController, index: int): _record("leader", str(index+1)))
	ExpeditionManager.squad_manager = squad
	ExpeditionManager.is_expedition_active = true
	ExpeditionManager.current_profile = "fight_lab"
	ExpeditionManager.carried_supplies = {"parts": 6}
	rig.global_position = members[0].global_position
	hud = HUD.instantiate() as HudController
	hud.player = members[0]
	arena.add_child(hud)
	EconomyManager.add_resource("ammo",int(options.ammo)-EconomyManager.get_amount("ammo"))
	EconomyManager.add_resource("meds",int(options.meds)-EconomyManager.get_amount("meds"))
	ExpeditionManager.expedition_started.emit("Fight laboratory")
	foes.clear()
	for i: int in range(int(options.enemies)):
		var kind: int = int(options.kind)
		if kind == 3: kind = i % 3
		var enemy: Node3D
		match kind:
			1: enemy = SlimeneekEnemy.new()
			2: enemy = LampovikEnemy.new()
			_: enemy = POSSESSED.instantiate()
		arena.add_child(enemy)
		var x := 3.0 + float(i % 4) * 1.7
		var z := float(floori(float(i) / 4.0)) * 1.65 - 2.8 + rng.randf_range(-0.15,0.15)
		if options.scenario == 2:
			x = -3.4 + float(i % 4) * 1.7
			z += 1.4
		enemy.position = Vector3(x,0.05,z)
		foes.append(enemy)
	GameManager.current_phase = int(options.phase) as GameManager.Phase
	GameManager.seconds_left = 600.0
	GameManager.phase_changed.emit(GameManager.current_phase, GameManager.current_day)
	entries.clear()
	events.clear()
	_frame_samples.clear()
	_last_shots = 0
	_last_kills = 0
	_last_ammo = int(options.ammo)
	_input_started = -1
	_last_input_ms = -1
	for i: int in range(3): await get_tree().physics_frame
	busy = false
	_record("reset","seed %d / %d squad / %d enemies" % [options.seed, members.size(), foes.size()])
	return true

func snapshot() -> Dictionary:
	var actors: Array = []
	for actor: PlayerController in squad.members:
		var gun := Armory.weapon(actor)
		actors.append([actor.current_hp,actor.contamination,int(gun.get("shots",0)),str(actor.resident_data.resident_name)])
	var enemies: Array = []
	for enemy: Node3D in foes:
		if is_instance_valid(enemy):
			enemies.append([enemy.get_script().resource_path,enemy.position,enemy.get("current_hp")])
	return {"actors": actors, "enemies": enemies, "ammo": EconomyManager.get_amount("ammo"), "kills": GameManager.kill_count, "nav_polygons": region.navigation_mesh.get_polygon_count()}
