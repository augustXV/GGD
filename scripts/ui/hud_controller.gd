class_name HudController
extends CanvasLayer

@export var economy_config: EconomyConfig
@export var player: PlayerController

@onready var ammo_lbl: Label = $Root/AmmoPlate/AmmoLabel
@onready var game_over_panel: PanelContainer = $Root/GameOverPanel
@onready var reason_lbl: Label = $Root/GameOverPanel/Margin/VBox/ReasonLabel
@onready var stats_lbl: Label = $Root/GameOverPanel/Margin/VBox/StatsLabel
@onready var restart_btn: Button = $Root/GameOverPanel/Margin/VBox/RestartButton

var _action := Button.new()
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
	_action.name = "InteractionPrompt"
	_action.focus_mode = Control.FOCUS_NONE
	_action.anchor_left = 0.22
	_action.anchor_right = 0.78
	_action.anchor_top = 1.0
	_action.anchor_bottom = 1.0
	_action.offset_top = -64
	_action.offset_bottom = -22
	_action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action.add_theme_font_size_override("font_size",16)
	_action.add_theme_color_override("font_color",Color("e5d4ae"))
	_action.pressed.connect(_use_action)
	$Root.add_child(_action)
	_bind_player(player)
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
		_bind_player(base_player)

func _bind_squad_leader_signals() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if ExpeditionManager.squad_manager != null:
		if not ExpeditionManager.squad_manager.leader_changed.is_connected(_on_squad_leader_changed):
			ExpeditionManager.squad_manager.leader_changed.connect(_on_squad_leader_changed)
		var leader: PlayerController = ExpeditionManager.squad_manager.get_active_leader()
		if leader != null:
			_bind_player(leader)

func _on_squad_leader_changed(new_leader: PlayerController, _index: int) -> void:
	_bind_player(new_leader)

func _bind_player(actor: PlayerController) -> void:
	if is_instance_valid(player) and player.interaction_prompt_changed.is_connected(_show_action):
		player.interaction_prompt_changed.disconnect(_show_action)
	player = actor
	_show_action("")
	if is_instance_valid(player):
		player.interaction_prompt_changed.connect(_show_action)
		if is_instance_valid(player._current_target):
			_show_action(player._current_target.get_prompt_text())

func _show_action(prompt: String) -> void:
	_action.text = prompt
	_action.visible = not prompt.is_empty()

func _use_action() -> void:
	if not is_instance_valid(player) or get_tree().paused:
		return
	var event := InputEventAction.new()
	event.action = "interact"
	event.pressed = true
	player._unhandled_input(event)

func _on_game_over(reason: String) -> void:
	reason_lbl.text = reason
	stats_lbl.text = "Прожито дней: %d\nУничтожено противников: %d" % [GameManager.current_day, GameManager.kill_count]
	game_over_panel.show()
	get_tree().paused = true

func _on_restart_pressed() -> void:
	GameManager.restart_game()

var _weapon_timer := 0.0

func _process(delta: float) -> void:
	_weapon_timer -= delta
	if _weapon_timer>0 or not is_instance_valid(player): return
	_weapon_timer = 0.12
	var gun := Armory.weapon(player)
	if gun.is_empty():
		ammo_lbl.text = "Без оружия"
		return
	var s: Dictionary = gun.stats
	var reserve := Armory.reserve(s.ammo)
	var state := "Нагрев %d%%"%gun.heat
	if gun.wait>0: state = "Готовность %.1f с"%gun.wait
	elif gun.hot: state = "Перегрев"
	elif gun.jam: state = "[R] Клин"
	elif s.min_hp<=0: state = "[P] Поломка"
	elif gun.used>=s.capacity: state = "[R] Зарядить"
	ammo_lbl.text = "%s  %d/%d\n%s"%[s.calibre,mini(reserve,s.capacity-gun.used),reserve,state]
