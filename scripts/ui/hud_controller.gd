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
var _reticle := Node2D.new()
var _pulse := 0.0
var _kick := 0.0
var _mark := PlayerController.ShotContact.MISS

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_reticle.name = "AimReticle"
	_reticle.hide()
	add_child(_reticle)
	_reticle.draw.connect(_draw_reticle)
	_reticle.position = _reticle.get_global_mouse_position()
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
	_action.theme_type_variation="ActiveChoice"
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
	_pulse = 0.0
	_reticle.hide()
	_feedback_text = ""
	_feedback_left = 0.0
	_recovering = false
	_refresh_weapon()
	_show_action("")
	if is_instance_valid(player):
		player.interaction_prompt_changed.connect(_show_action)
		player.attack_feedback.connect(_show_feedback)
		_refresh_weapon()
		if is_instance_valid(player._current_target):
			_show_action(player._current_target.get_prompt_text())

func _show_action(prompt: String) -> void:
	_action.text = prompt.replace("[SPACE]", "[Пробел]").replace("[Space]", "[Пробел]")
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
			_mark = player.last_shot_contact
			match _mark:
				PlayerController.ShotContact.TARGET: _feedback_text = "Попадание"
				PlayerController.ShotContact.FIXTURE: _feedback_text = "Светильник разбит"
				PlayerController.ShotContact.ALLY: _feedback_text = "Свой на линии огня"
				PlayerController.ShotContact.COVER: _feedback_text = "Препятствие"
				_: _feedback_text = "Мимо цели"
			_pulse = 1.0
			_kick = clampf(float(Armory.weapon(player).get("stats", {}).get("recoil", 1.0)), 0.5, 1.6)
			_reticle.queue_redraw()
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

func _draw_reticle() -> void:
	var gap := 9.0 + 10.0 * _pulse * _pulse * _kick
	var ink := Color("14191dec")
	var tint := Color("ede6cc")
	var hit := _mark == PlayerController.ShotContact.TARGET
	if _pulse > 0.0:
		match _mark:
			PlayerController.ShotContact.TARGET: tint = Color("ff9368")
			PlayerController.ShotContact.ALLY: tint = Color("ffc44c")
			PlayerController.ShotContact.COVER: tint = Color("aab6bd")
			PlayerController.ShotContact.FIXTURE: tint = Color("81deef")
	for axis: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		_reticle.draw_line(axis * (gap-1), axis * (gap+6), ink, 4.0, true)
		_reticle.draw_line(axis * gap, axis * (gap+5), tint, 2.0, true)
		if hit and _pulse > 0.0:
			var diagonal := axis.rotated(PI / 4.0)
			_reticle.draw_line(diagonal * 4, diagonal * 10, Color(tint, _pulse), 2.0, true)

func _update_reticle(delta: float) -> void:
	if _pulse > 0.0:
		_pulse = maxf(0.0, _pulse - delta * 4.0)
		_reticle.queue_redraw()
	var hovered := get_viewport().gui_get_hovered_control()
	_reticle.visible = is_instance_valid(player) and player.can_player_input() \
		and not player.has_meta("archive_unarmed") and not Armory.weapon(player).is_empty() \
		and (hovered == null or hovered.mouse_filter != Control.MOUSE_FILTER_STOP)

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_reticle.position = get_final_transform().affine_inverse() * event.position

func _process(delta: float) -> void:
	_update_reticle(delta)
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
		if Armory.C.fire_profile(gun).automatic:
			state = "АВТО · " + state
		ammo_lbl.text = "%s  %d/%d\n%s" % [s.calibre, mini(reserve, s.capacity-gun.used), reserve, state]
	if _feedback_left > 0.0 and not _feedback_text.is_empty():
		ammo_lbl.text += "\n" + _feedback_text
