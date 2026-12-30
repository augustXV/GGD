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
var _feedback_text := ""
var _feedback_left := 0.0
var _feedback_cue_left := 0.0
var _recovering := false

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

func _on_resources_changed(_res: Dictionary) -> void:
	_refresh_weapon()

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
	if is_instance_valid(player) and player.attack_feedback.is_connected(_show_feedback):
		player.attack_feedback.disconnect(_show_feedback)
	player = actor
	_feedback_text = ""
	_feedback_left = 0.0
	_recovering = false
	_show_action("")
	if is_instance_valid(player):
		player.interaction_prompt_changed.connect(_show_action)
		player.attack_feedback.connect(_show_feedback)
		_refresh_weapon()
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

func _show_feedback(result: int, reason: int, contact: bool) -> void:
	var prefix := ""
	match reason:
		Armory.PrepareResult.EMPTY, Armory.PrepareResult.RESOURCE: prefix = "Нет патронов"
		Armory.PrepareResult.HOT: prefix = "Перегрев"
		Armory.PrepareResult.JAMMED: prefix = "Клин [R]"
		Armory.PrepareResult.SERVICE: prefix = "Обслуживание"
		Armory.PrepareResult.BROKEN: prefix = "Поломка [P]"
		Armory.PrepareResult.ARCHIVE, Armory.PrepareResult.NO_EQUIPMENT: prefix = "Без оружия"
	match result:
		PlayerController.AttackResult.RANGED:
			_feedback_text = "Попадание" if contact else "Мимо цели"
		PlayerController.AttackResult.MELEE:
			_feedback_text = ("Ближний бой: контакт" if contact else "Ближний бой: мимо")
			if not prefix.is_empty(): _feedback_text = prefix + "\n" + _feedback_text
		_:
			_feedback_text = prefix if not prefix.is_empty() else "Действие недоступно"
			if _feedback_cue_left <= 0.0:
				AudioManager.play_sfx("ui_cancel", -13.0)
				_feedback_cue_left = 0.45
	_feedback_left = 1.15
	_refresh_weapon()

func _process(delta: float) -> void:
	if get_tree().paused: return
	_feedback_cue_left = maxf(0.0, _feedback_cue_left-delta)
	_feedback_left = maxf(0.0, _feedback_left-delta)
	_weapon_timer -= delta
	if _weapon_timer > 0.0: return
	_weapon_timer = 0.12
	_refresh_weapon()

func _refresh_weapon() -> void:
	if not is_instance_valid(player): return
	var gun := Armory.weapon(player)
	if gun.is_empty():
		ammo_lbl.text = "Без оружия\nПатроны  %d" % EconomyManager.get_amount("ammo")
		_recovering = false
	else:
		var s: Dictionary = gun.stats
		var reserve := Armory.reserve(s.ammo)
		var state := "Нагрев %d%%" % gun.heat
		var recovering: bool = gun.wait > 0 or gun.hot
		if gun.wait > 0: state = "Обслуживание %.1f с" % gun.wait
		elif gun.hot: state = "Перегрев"
		elif gun.jam: state = "Клин [R]"
		elif s.min_hp <= 0: state = "Поломка [P]"
		elif gun.used >= s.capacity: state = "Перезарядка [R]"
		elif reserve <= 0: state = "Нет патронов"
		elif _recovering and not get_tree().paused:
			AudioManager.play_sfx("ui_confirm", -17.0)
			_feedback_text = "Готово"
			_feedback_left = 0.85
		_recovering = recovering
		ammo_lbl.text = "%s  %d/%d\n%s" % [s.calibre, mini(reserve, s.capacity-gun.used), reserve, state]
	if _feedback_left > 0.0 and not _feedback_text.is_empty():
		ammo_lbl.text += "\n" + _feedback_text
