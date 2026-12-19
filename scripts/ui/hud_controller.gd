class_name HudController
extends CanvasLayer

@export var economy_config: EconomyConfig
@export var player: PlayerController

@onready var food_lbl: Label = $Root/TopBar/ResourcesBox/FoodLabel
@onready var fuel_lbl: Label = $Root/TopBar/ResourcesBox/FuelLabel
@onready var parts_lbl: Label = $Root/TopBar/ResourcesBox/PartsLabel
@onready var meds_lbl: Label = $Root/TopBar/ResourcesBox/MedsLabel
@onready var ammo_lbl: Label = $Root/TopBar/ResourcesBox/AmmoLabel
@onready var prompt_lbl: Label = $Root/PromptLabel
@onready var status_lbl: Label = $Root/StatusLabel

var _status_tween: Tween

func _ready() -> void:
	EconomyManager.resources_changed.connect(_on_resources_changed)
	EconomyManager.status_message.connect(_on_status_message)
	if economy_config != null:
		EconomyManager.load_from_config(economy_config)
	else:
		_on_resources_changed(EconomyManager.get_all())

	if player == null:
		player = get_tree().get_first_node_in_group("player") as PlayerController
	if player != null:
		player.interaction_prompt_changed.connect(_on_prompt_changed)

	prompt_lbl.visible = false
	status_lbl.visible = false

func _on_resources_changed(res: Dictionary) -> void:
	food_lbl.text = "Пайки: %d" % int(res.get("food", 0))
	fuel_lbl.text = "Топливо: %d" % int(res.get("fuel", 0))
	parts_lbl.text = "Детали: %d" % int(res.get("parts", 0))
	meds_lbl.text = "Химия: %d" % int(res.get("meds", 0))
	ammo_lbl.text = "Патроны: %d" % int(res.get("ammo", 0))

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
