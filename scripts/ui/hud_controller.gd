class_name HudController
extends CanvasLayer

@export var economy_config: EconomyConfig
@export var player: PlayerController

@onready var food_lbl: Label = $Root/TopBar/BarBox/ResourcesBox/FoodLabel
@onready var fuel_lbl: Label = $Root/TopBar/BarBox/ResourcesBox/FuelLabel
@onready var parts_lbl: Label = $Root/TopBar/BarBox/ResourcesBox/PartsLabel
@onready var meds_lbl: Label = $Root/TopBar/BarBox/ResourcesBox/MedsLabel
@onready var ammo_lbl: Label = $Root/TopBar/BarBox/ResourcesBox/AmmoLabel
@onready var day_lbl: Label = $Root/TopBar/BarBox/TimeBox/DayLabel
@onready var phase_lbl: Label = $Root/TopBar/BarBox/TimeBox/PhaseLabel
@onready var timer_lbl: Label = $Root/TopBar/BarBox/TimeBox/TimerLabel
@onready var hp_lbl: Label = $Root/HpLabel
@onready var contam_lbl: Label = $Root/ContamLabel
@onready var expedition_lbl: Label = $Root/ExpeditionLabel
@onready var prompt_lbl: Label = $Root/PromptLabel
@onready var status_lbl: Label = $Root/StatusLabel
@onready var game_over_panel: PanelContainer = $Root/GameOverPanel
@onready var reason_lbl: Label = $Root/GameOverPanel/Margin/VBox/ReasonLabel
@onready var stats_lbl: Label = $Root/GameOverPanel/Margin/VBox/StatsLabel
@onready var restart_btn: Button = $Root/GameOverPanel/Margin/VBox/RestartButton

var _status_tween: Tween
var _expedition_name: String = ""
var _squad_widget: SquadHudWidget = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EconomyManager.resources_changed.connect(_on_resources_changed)
	EconomyManager.status_message.connect(_on_status_message)
	GameManager.phase_changed.connect(_on_phase_changed)
	GameManager.time_updated.connect(_on_time_updated)
	GameManager.game_over.connect(_on_game_over)
	ExpeditionManager.expedition_started.connect(_on_expedition_started)
	ExpeditionManager.expedition_ended.connect(_on_expedition_ended)
	if economy_config != null:
		EconomyManager.load_from_config(economy_config)
	else:
		_on_resources_changed(EconomyManager.get_all())

	if player == null:
		player = get_tree().get_first_node_in_group("player") as PlayerController
	if player != null:
		player.interaction_prompt_changed.connect(_on_prompt_changed)
		player.hp_changed.connect(_on_hp_changed)
		player.contamination_changed.connect(_on_contamination_changed)
		_on_hp_changed(player.current_hp, player.weapon_config.max_hp)
		_on_contamination_changed(player.contamination)

	_squad_widget = SquadHudWidget.new()
	$Root.add_child(_squad_widget)

	prompt_lbl.visible = false
	status_lbl.visible = false
	expedition_lbl.visible = false
	game_over_panel.visible = false
	restart_btn.pressed.connect(_on_restart_pressed)
	_on_phase_changed(GameManager.current_phase, GameManager.current_day)
	_on_time_updated(GameManager.seconds_left)

func _on_resources_changed(res: Dictionary) -> void:
	var cap: int = EconomyManager.get_storage_cap()
	food_lbl.text = "Пайки: %d/%d" % [int(res.get("food", 0)), cap]
	fuel_lbl.text = "Топливо: %d/%d" % [int(res.get("fuel", 0)), cap]
	parts_lbl.text = "Детали: %d/%d" % [int(res.get("parts", 0)), cap]
	meds_lbl.text = "Химия: %d/%d" % [int(res.get("meds", 0)), cap]
	ammo_lbl.text = "Патроны: %d/%d" % [int(res.get("ammo", 0)), cap]

func _on_phase_changed(phase: int, day: int) -> void:
	day_lbl.text = "День %d" % day
	phase_lbl.text = GameManager.get_phase_name()
	match phase:
		GameManager.Phase.SIREN:
			phase_lbl.modulate = Color(1.0, 0.85, 0.3)
		GameManager.Phase.SAMOSBOR:
			phase_lbl.modulate = Color(1.0, 0.3, 0.3)
		_:
			phase_lbl.modulate = Color(0.7, 0.85, 0.7)
	if ExpeditionManager.is_expedition_active:
		_update_expedition_label()

func _on_expedition_started(sector_name: String) -> void:
	_expedition_name = sector_name
	expedition_lbl.visible = true
	_update_expedition_label()
	call_deferred("_bind_squad_leader_signals")

func _on_expedition_ended() -> void:
	expedition_lbl.visible = false
	_expedition_name = ""
	var base_player: PlayerController = get_tree().get_first_node_in_group("player") as PlayerController
	if base_player != null:
		_rebind_hud_to_player(base_player)

func _bind_squad_leader_signals() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if ExpeditionManager.squad_manager != null:
		if not ExpeditionManager.squad_manager.leader_changed.is_connected(_on_squad_leader_changed):
			ExpeditionManager.squad_manager.leader_changed.connect(_on_squad_leader_changed)
		var leader: PlayerController = ExpeditionManager.squad_manager.get_active_leader()
		if leader != null:
			_rebind_hud_to_player(leader)

func _on_squad_leader_changed(new_leader: PlayerController, _index: int) -> void:
	_rebind_hud_to_player(new_leader)

func _rebind_hud_to_player(target_player: PlayerController) -> void:
	if is_instance_valid(player):
		if player.interaction_prompt_changed.is_connected(_on_prompt_changed):
			player.interaction_prompt_changed.disconnect(_on_prompt_changed)
		if player.hp_changed.is_connected(_on_hp_changed):
			player.hp_changed.disconnect(_on_hp_changed)
		if player.contamination_changed.is_connected(_on_contamination_changed):
			player.contamination_changed.disconnect(_on_contamination_changed)
	player = target_player
	if is_instance_valid(player):
		player.interaction_prompt_changed.connect(_on_prompt_changed)
		player.hp_changed.connect(_on_hp_changed)
		player.contamination_changed.connect(_on_contamination_changed)
		_on_hp_changed(player.current_hp, player.weapon_config.max_hp)
		_on_contamination_changed(player.contamination)

func _update_expedition_label() -> void:
	var threat: String = "спокойно"
	if ExpeditionManager.threat_level == 1:
		threat = "СИРЕНА! Эвакуируйтесь!"
	elif ExpeditionManager.threat_level >= 2:
		threat = "САМОСБОР! СМЕРТЕЛЬНО!"
	expedition_lbl.text = "ВЫЛАЗКА: %s  |  Угроза: %s" % [_expedition_name, threat]
	if ExpeditionManager.threat_level >= 1:
		expedition_lbl.modulate = Color(1.0, 0.4, 0.4)
	else:
		expedition_lbl.modulate = Color(0.9, 0.85, 0.5)

func _on_time_updated(seconds_left: float) -> void:
	var total: int = ceili(seconds_left)
	timer_lbl.text = "%02d:%02d" % [total / 60, total % 60]

func _on_hp_changed(current_hp: int, max_hp: int) -> void:
	hp_lbl.text = "HP: %d/%d" % [current_hp, max_hp]
	if current_hp <= max_hp / 3:
		hp_lbl.modulate = Color(1.0, 0.35, 0.35)
	else:
		hp_lbl.modulate = Color(0.85, 0.85, 0.85)

func _on_contamination_changed(value: int) -> void:
	contam_lbl.text = "Фон: %d%%" % value
	if value >= ExpeditionManager.config.player_contamination_hp_threshold:
		contam_lbl.modulate = Color(1.0, 0.35, 0.35)
	elif value > 30:
		contam_lbl.modulate = Color(0.9, 0.8, 0.3)
	else:
		contam_lbl.modulate = Color(0.7, 0.85, 0.7)

func _on_game_over(reason: String) -> void:
	reason_lbl.text = reason
	stats_lbl.text = "Прожито дней: %d\nОдержимых уничтожено: %d" % [GameManager.current_day, GameManager.kill_count]
	game_over_panel.visible = true
	get_tree().paused = true

func _on_restart_pressed() -> void:
	GameManager.restart_game()

func _on_prompt_changed(text: String) -> void:
	prompt_lbl.text = text
	prompt_lbl.visible = not text.is_empty()

func _on_status_message(text: String) -> void:
	status_lbl.text = text
	status_lbl.visible = true
	status_lbl.modulate.a = 1.0
	if _status_tween != null and _status_tween.is_valid():
		_status_tween.kill()
	_status_tween = create_tween()
	_status_tween.tween_interval(2.2)
	_status_tween.tween_property(status_lbl, "modulate:a", 0.0, 0.4)
	_status_tween.tween_callback(func() -> void: status_lbl.visible = false)
