class_name ActorVisual
extends Node3D

const ASSET_ROOT := "res://assets/characters/"
static var _skin_cache: Dictionary = {}

# These cache keys contain the original imported material's instance ID.
# Once that source has been freed, the key can never be reused. A material
# still attached to a live actor retains its own reference independently.
static func prune_stale_skin_materials() -> int:
	var removed := 0
	for key in _skin_cache.keys():
		var source_id := int(str(key).get_slice(":",0))
		if not is_instance_id_valid(source_id):
			_skin_cache.erase(key)
			removed += 1
	return removed

# Each named resident retains identity on the base and during a raid.
const PERSONS := {
	"semyonich_intro": ["worker", Color("#666b59"), 1.76],
	"anya_intro": ["mod_woman_suit", Color("#676c65"), 1.64],
	"arkasha_intro": ["male_a", Color("#626879"), 1.74],
	"valya_intro": ["female_d", Color("#79665e"), 1.58],
	"borya_intro": ["hoodie", Color("#5a6254"), 1.71],
	"demid_intro": ["guard", Color("#6a7469"), 1.93],
	"gromov_intro": ["swat", Color("#777b63"), 1.81],
	"ignaty_intro": ["mod_business", Color("#34342e"), 1.78],
	"klava_intro": ["mod_woman_casual", Color("#74636a"), 1.67],
	"kostya_intro": ["hazmat", Color("#656d64"), 1.75],
	"kovalev_intro": ["male_c", Color("#adb5ad"), 1.76],
	"lifter_intro": ["mod_farmer", Color("#706a57"), 1.83],
	"lyokha_intro": ["mod_youth", Color("#666e76"), 1.48],
	"marina_intro": ["female_b", Color("#8a9991"), 1.66],
	"narek_intro": ["male_d", Color("#a19a7c"), 1.72],
	"nyura_intro": ["mod_woman_dress", Color("#5f6257"), 1.53],
	"palych_intro": ["mod_adventurer", Color("#796451"), 1.68],
	"payalnik_intro": ["mod_technician", Color("#555b62"), 1.73],
	"petya_intro": ["mod_punk", Color("#777d68"), 1.65],
	"sashka_intro": ["male_b", Color("#675c50"), 1.42],
	"shnyr_intro": ["scavenger", Color("#9b9c78"), 1.75],
	"vitya_intro": ["mod_casual", Color("#6e6f57"), 1.72],
	"zhora_intro": ["warden", Color("#797a64"), 1.85],
	"zolotov_misha_intro": ["mod_elder", Color("#6c6c62"), 1.69],
	"zolotova_nina_intro": ["female_c", Color("#82756c"), 1.62],
	"zoya_intro": ["mod_woman_adventurer", Color("#a1ad98"), 1.66],
}

var actor: Node3D
var model_key: String = ""
var model_height: float = 1.76
var face_motion: bool = true
var is_textured: bool = false
var _normalizer: Node3D
var _animator: AnimationPlayer
var _clips: Dictionary = {}
var _last_clip := ""
var _action_clip := ""
var _initial_y: float = 0.0
var _warden_pose: SkeletonModifier3D
var _hit_left := 0.0

func react_to_hit() -> void:
	_hit_left = 0.20

static func person(data: ResidentData, default_warden: bool = false) -> Array:
	if data != null and PERSONS.has(data.default_dialogue_id):
		return PERSONS[data.default_dialogue_id]
	if GameManager.liquidator and data and (data.is_warden or data.default_dialogue_id=="post_conscript"):
		return ["hazmat",Color("817d56" if data.is_warden else "656e53"),1.79]
	if default_warden or (data != null and data.is_warden):
		return ["upravdom", Color.WHITE, 1.80]
	return ["male_b", Color("#767b6b"), 1.73]

static func mount(body: Node3D, anchor: Node3D, specification: Array, face_velocity: bool = true, offset_y: float = 0.0) -> ActorVisual:
	var key: String = str(specification[0])
	var path := ASSET_ROOT + key + ".glb"
	if not ResourceLoader.exists(path):
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var visual := ActorVisual.new()
	visual.name = "ActorVisual"
	visual.actor = body
	visual.model_key = key
	visual.model_height = float(specification[2])
	visual.face_motion = face_velocity
	visual.position.y = offset_y
	visual._initial_y = offset_y
	anchor.add_child(visual)
	visual._build(packed, specification[1])
	if visual._normalizer == null:
		visual.queue_free()
		return null
	visual.add_to_group("actor_visuals")
	return visual

func _build(packed: PackedScene, tone: Color) -> void:
	_normalizer = Node3D.new()
	_normalizer.name = "ScaledModel"
	add_child(_normalizer)
	var model := packed.instantiate() as Node3D
	if model == null:
		_normalizer.queue_free()
		_normalizer = null
		return
	_normalizer.add_child(model)
	var valid := false
	var bounds := AABB()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh == null:
			continue
		# The source models include display weapons, which are not gameplay equipment.
		var mesh_name := str(mesh_node.name).to_lower()
		if (model_key == "hazmat" and not mesh_name.begins_with("character_hazmat")) or mesh_name in ["axe", "knife", "woodenbat_saw", "pistol", "rifle", "gun", "sword", "weapon"] or mesh_name.begins_with("weapon_"):
			mesh_node.hide()
			continue
		var relative := _normalizer.global_transform.affine_inverse() * mesh_node.global_transform
		var box: AABB = relative * mesh_node.get_aabb()
		bounds = bounds.merge(box) if valid else box
		valid = true
		_apply_skin(mesh_node, tone)
	if not valid or bounds.size.y <= 0.01:
		_normalizer.queue_free()
		_normalizer = null
		return
	var factor := model_height / bounds.size.y
	# Hazmat's skinned pose occupies only part of the imported bind-pose bounds.
	if model_key == "hazmat":
		factor *= 1.65
	_normalizer.scale = Vector3.ONE * factor
	_normalizer.rotation.y = PI
	_normalizer.position = Vector3(-bounds.get_center().x, -bounds.position.y, -bounds.get_center().z) * factor
	# The source glTF models face +Z and our movement convention is -Z.
	_normalizer.position.x *= -1.0
	_normalizer.position.z *= -1.0
	if actor is PlayerController:
		preload("res://scripts/visual/held_weapon_visual.gd").mount(actor, self, model)
	for node in model.find_children("*", "AnimationPlayer", true, false):
		_animator = node as AnimationPlayer
		break
	if is_instance_valid(_animator):
		_clips["idle"] = _find_clip(["idle", "standing"])
		_clips["walk"] = _find_clip(["walk", "walking", "crawl"])
		_clips["run"] = _find_clip(["run", "running", "walk"])
		_clips["down"] = _find_clip(["death", "die"])
		_clips["attack"] = _find_clip(["idle_attack", "punch", "attack", "punch_left", "bite"])
		_clips["crouch"] = _find_clip(["duck", "crouch"])
		_clips["crouch_walk"] = _find_clip(["crouchwalk"])
		_play("idle", true)
		if model_key == "upravdom" and actor is PlayerController:
			var held := get_node("HeldWeaponVisual")
			_warden_pose = preload("res://scripts/visual/warden_pose.gd").new()
			held.skeleton.add_child(_warden_pose)
			_warden_pose.setup(actor, held, _animator)

func _apply_skin(mesh_node: MeshInstance3D, tone: Color) -> void:
	# Preserve authored creature materials; role tinting would bleach purple slime and eye lights.
	if model_key.ends_with("_lore"):
		return
	for surface in range(mesh_node.mesh.get_surface_count()):
		var original := mesh_node.get_active_material(surface) as StandardMaterial3D
		if original == null:
			continue
		if model_key == "upravdom":
			# Keep the painted cloth, brass and glass as authored.
			is_textured = is_textured or original.albedo_texture != null
			continue
		var cache_key := "%d:%s:%s" % [original.get_instance_id(), tone.to_html(), model_key]
		if _skin_cache.has(cache_key):
			mesh_node.set_surface_override_material(surface, _skin_cache[cache_key])
			if original.albedo_texture != null:
				is_textured = true
			continue
		var material := original.duplicate() as StandardMaterial3D
		var label := original.resource_name.to_lower()
		material.roughness = maxf(material.roughness, 0.75)
		if original.albedo_texture != null:
			is_textured = true
			material.albedo_color = original.albedo_color * tone.lerp(Color.WHITE, 0.42)
		elif model_key == "hazmat" and label.contains("hazmat"):
			material.albedo_color = tone
		elif model_key == "female_b" and label.contains("hair"):
			material.albedo_color = Color("#665347")
		elif model_key.begins_with("mod_"):
			# Keep individual faces, mute contemporary costume colors to utility clothes.
			var head := str(mesh_node.name).to_lower().ends_with("_head")
			if label.contains("skin") or label.contains("eye"):
				material.albedo_color = original.albedo_color.darkened(0.08)
			elif head:
				if model_key == "mod_woman_dress" and label in ["red", "brown"]:
					material.albedo_color = Color("#8e8a7d")
				elif label.begins_with("red") or label == "earrings" or label == "gold":
					material.albedo_color = Color("#6d5143")
				else:
					material.albedo_color = original.albedo_color.darkened(0.16)
			else:
				var brightness := original.albedo_color.get_luminance()
				material.albedo_color = tone.lerp(Color("#292923"), (1.0 - brightness) * 0.47)
				if brightness > 0.7:
					material.albedo_color = tone.lightened(0.18)
		elif label.contains("shirt") or label.contains("dress") or label.contains("jacket") or label.contains("vest") or label.contains("purple") or label.contains("yellow") or label.contains("lightblue") or label.contains("swat") or label.contains("uniform"):
			material.albedo_color = tone
		elif label.contains("pants") or label.contains("shoes") or label.contains("grey") or label.contains("brown"):
			material.albedo_color = original.albedo_color.lerp(tone.darkened(0.36), 0.45)
		elif model_key in ["mushroom", "slime", "lamp", "mutant", "fused", "infected", "possessed", "human_possessed"]:
			material.albedo_color = original.albedo_color * tone
		else:
			material.albedo_color = original.albedo_color.darkened(0.10)
		_skin_cache[cache_key] = material
		mesh_node.set_surface_override_material(surface, material)

func _find_clip(preferred: Array) -> String:
	for desired: String in preferred:
		for clip: String in _animator.get_animation_list():
			var key := clip.to_lower().replace("|", "/")
			var tail := key.get_slice("/", key.get_slice_count("/") - 1)
			if tail == desired or tail.ends_with("_" + desired) or (tail.begins_with("zombie") and tail.ends_with(desired)):
				return clip
	return ""

func _play(role: String, looping: bool) -> void:
	if not is_instance_valid(_animator):
		return
	var clip: String = str(_clips.get(role, ""))
	if clip.is_empty():
		clip = str(_clips.get("idle", ""))
	if clip.is_empty() or (_last_clip == clip and _animator.is_playing()):
		return
	var animation := _animator.get_animation(clip)
	if animation != null:
		animation.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE
	if _warden_pose:
		_animator.speed_scale = 1.0
	_animator.play(clip, 0.12)
	_last_clip = clip

func perform_attack() -> void:
	if not is_instance_valid(_animator):
		return
	var clip := str(_clips.get("attack", ""))
	if clip.is_empty():
		return
	_action_clip = clip
	_play("attack", false)

func _process(delta: float) -> void:
	if not is_instance_valid(actor) or not is_visible_in_tree():
		return
	_hit_left = maxf(0.0, _hit_left - delta)
	# A short local flinch; no collision, animation clock or shared time changes.
	rotation.z = sin(_hit_left / 0.20 * PI) * 0.13
	var move := Vector3.ZERO
	if actor is CharacterBody3D:
		move = actor.velocity
		move.y = 0.0
	var speed := move.length()
	if face_motion and speed > 0.20:
		rotation.y = lerp_angle(rotation.y, atan2(-move.x, -move.z) - actor.global_rotation.y, minf(1.0, 10.0 * delta))
	if not is_instance_valid(_animator):
		return
	if _warden_pose:
		_warden_pose.sync_stride(delta)
	var ai := actor.get_node_or_null("SquadMateAI")
	var downed := ai != null and bool(ai.get("is_downed"))
	if downed:
		var clip := str(_clips.get("down", ""))
		if not clip.is_empty() and _last_clip != clip:
			_play("down", false)
		return
	if not _action_clip.is_empty() and _animator.is_playing() and _animator.current_animation == _action_clip:
		return
	_action_clip = ""
	var crouch := bool(actor.get_meta("visual_crouched", false))
	if crouch and not _clips["crouch"].is_empty() and not _clips["crouch_walk"].is_empty():
		_play("crouch_walk" if speed > 0.18 else "crouch", true)
		return
	scale.y = lerpf(scale.y, 0.70 if crouch else 1.0, minf(1.0, 12.0 * delta))
	if speed > 4.3:
		_play("run", true)
	elif speed > 0.18:
		_play("walk", true)
	else:
		_play("idle", true)
