class_name HudController
extends CanvasLayer

@export var economy_config: EconomyConfig
@export var player: PlayerController

@onready var ammo_lbl: Label = $Root/AmmoPlate/AmmoLabel
@onready var game_over_panel: PanelContainer = $Root/GameOverPanel
@onready var reason_lbl: Label = $Root/GameOverPanel/Margin/VBox/ReasonLabel
@onready var stats_lbl: Label = $Root/GameOverPanel/Margin/VBox/StatsLabel
@onready var restart_btn: Button = $Root/GameOverPanel/Margin/VBox/RestartButton

var _squad_widget: SquadHudWidget = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EconomyManager.resources_changed.connect(_on_resources_changed)
	GameManager.game_over.connect(_on_game_over)
	ExpeditionManager.expedition_started.connect(_on_expedition_started)
	ExpeditionManager.squad_dismissed.connect(_on_expedition_ended)
	if economy_config != null:
		EconomyManager.load_from_config(economy_config)
	_on_resources_changed(EconomyManager.get_all())
	if player == null:
		player = get_tree().get_first_node_in_group("player") as PlayerController

	_squad_widget = SquadHudWidget.new()
	$Root.add_child(_squad_widget)
	_squad_widget.base_player = player
	$Root.add_child(preload("res://scripts/ui/backpack_overlay.gd").new())
	game_over_panel.hide()
	restart_btn.pressed.connect(_on_restart_pressed)

func _on_resources_changed(res: Dictionary) -> void:
	ammo_lbl.text = "Патроны  %d" % int(res.get("ammo", 0))

func _on_expedition_started(_sector_name: String) -> void:
	call_deferred("_bind_squad_leader_signals")

func _on_expedition_ended() -> void:
	var base_player := get_tree().get_first_node_in_group("player") as PlayerController
	if base_player != null:
		_squad_widget.base_player = base_player
		player = base_player

func _bind_squad_leader_signals() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if ExpeditionManager.squad_manager != null:
		if not ExpeditionManager.squad_manager.leader_changed.is_connected(_on_squad_leader_changed):
			ExpeditionManager.squad_manager.leader_changed.connect(_on_squad_leader_changed)
		var leader: PlayerController = ExpeditionManager.squad_manager.get_active_leader()
		if leader != null:
			player = leader

func _on_squad_leader_changed(new_leader: PlayerController, _index: int) -> void:
	player = new_leader

func _on_game_over(reason: String) -> void:
	reason_lbl.text = reason
	stats_lbl.text = "Прожито дней: %d\nУничтожено противников: %d" % [GameManager.current_day, GameManager.kill_count]
	game_over_panel.show()
	get_tree().paused = true

func _on_restart_pressed() -> void:
	GameManager.restart_game()
