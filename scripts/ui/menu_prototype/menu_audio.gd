extends Node

const FOLEY := {
	&"switch": preload("res://assets/ui/menu_prototype/mechanical_switch.wav"),
	&"paper": preload("res://assets/ui/menu_prototype/paper_move.wav"),
	&"stamp": preload("res://assets/ui/menu_prototype/stamp_impact.wav"),
	&"distant": preload("res://assets/audio/siren_0.wav")
}
const AMBIENCE := [
	preload("res://assets/audio/ambient_0.wav"),
	preload("res://assets/audio/samosbor_ambient_0.wav")
]

var loops: Array[AudioStreamPlayer] = []
var effects: Dictionary = {}
var master := 0.8
var ambience := 0.65
var room_mix := 0.0

func _ready() -> void:
	for source: AudioStream in AMBIENCE:
		var p := AudioStreamPlayer.new()
		var stream := source.duplicate() as AudioStream
		if stream is AudioStreamWAV:
			var wav := stream as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * wav.mix_rate)
		p.stream = stream
		p.volume_db = -80
		add_child(p)
		loops.append(p)
		if DisplayServer.get_name() != "headless":
			p.play()
	for key in FOLEY:
		var p := AudioStreamPlayer.new()
		p.stream = FOLEY[key]
		p.max_polyphony = 3
		add_child(p)
		effects[key] = p

func set_mix(desk: float) -> void:
	room_mix = clampf(desk, 0, 1)
	var volume := maxf(0.0001, master * ambience)
	if loops.size() == 2:
		loops[0].volume_db = linear_to_db(maxf(0.0001, volume * (1.0 - room_mix))) - 22.0
		loops[1].volume_db = linear_to_db(maxf(0.0001, volume * room_mix)) - 23.0
	for p: AudioStreamPlayer in effects.values():
		p.volume_db = linear_to_db(maxf(0.0001, master)) - (28.0 if p == effects.get(&"distant") else 7.0)

func play(key: StringName) -> void:
	if effects.has(key) and DisplayServer.get_name() != "headless":
		(effects[key] as AudioStreamPlayer).play()

func _exit_tree() -> void:
	for p in loops:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	for p: AudioStreamPlayer in effects.values():
		if is_instance_valid(p):
			p.stop()
			p.stream = null
