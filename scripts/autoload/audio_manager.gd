extends Node

const MIX_RATE: int = 22050
const POOL_SIZE: int = 8

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _siren_player: AudioStreamPlayer
var _ambient_player: AudioStreamPlayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_generate_streams()
	for i: int in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		add_child(player)
		_pool.append(player)

	_siren_player = AudioStreamPlayer.new()
	_siren_player.stream = _streams["siren"] as AudioStreamWAV
	_siren_player.volume_db = -10.0
	add_child(_siren_player)

	_ambient_player = AudioStreamPlayer.new()
	_ambient_player.stream = _streams["ambient"] as AudioStreamWAV
	_ambient_player.volume_db = -18.0
	add_child(_ambient_player)
	_ambient_player.play()

	GameManager.phase_changed.connect(_on_phase_changed)

func _exit_tree() -> void:
	if _siren_player != null:
		_siren_player.stop()
	if _ambient_player != null:
		_ambient_player.stop()
	for player: AudioStreamPlayer in _pool:
		player.stop()

func play_sfx(sfx_id: String, volume_db: float = -6.0) -> void:
	if not _streams.has(sfx_id):
		return
	for player: AudioStreamPlayer in _pool:
		if not player.playing:
			player.stream = _streams[sfx_id] as AudioStreamWAV
			player.volume_db = volume_db
			player.pitch_scale = randf_range(0.94, 1.06)
			player.play()
			return

func _on_phase_changed(phase: int, _day: int) -> void:
	if phase == GameManager.Phase.SIREN or phase == GameManager.Phase.SAMOSBOR:
		_siren_player.pitch_scale = 1.0 if phase == GameManager.Phase.SIREN else 0.8
		if not _siren_player.playing:
			_siren_player.play()
	else:
		_siren_player.stop()

func _make_stream(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		var v: int = clampi(int(samples[i] * 32767.0), -32768, 32767)
		bytes.encode_s16(i * 2, v)
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = bytes
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = samples.size()
	return stream

func _generate_streams() -> void:
	_streams["siren"] = _gen_siren()
	_streams["ambient"] = _gen_ambient()
	_streams["shot"] = _gen_noise_burst(0.14, 9.0, 0.9)
	_streams["melee"] = _gen_noise_burst(0.2, 4.0, 0.5, true)
	_streams["step"] = _gen_noise_burst(0.06, 14.0, 0.25)
	_streams["door_hit"] = _gen_door_hit()
	_streams["enemy_death"] = _gen_tone_sweep(0.55, 200.0, 55.0, 0.6)
	_streams["transform"] = _gen_tone_sweep(0.9, 90.0, 440.0, 0.55)
	_streams["hurt"] = _gen_tone_sweep(0.2, 300.0, 120.0, 0.5)

func _gen_siren() -> AudioStreamWAV:
	var duration: float = 2.4
	var count: int = int(duration * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase_acc: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / MIX_RATE
		var freq: float = 620.0 + 260.0 * sin(TAU * t / duration)
		phase_acc += TAU * freq / MIX_RATE
		samples[i] = 0.5 * sin(phase_acc) + 0.12 * sin(phase_acc * 2.0)
	return _make_stream(samples, true)

func _gen_ambient() -> AudioStreamWAV:
	var duration: float = 4.0
	var count: int = int(duration * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var noise_smooth: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / MIX_RATE
		var drone: float = 0.3 * sin(TAU * 48.0 * t) + 0.2 * sin(TAU * 57.0 * t + 0.7)
		noise_smooth = lerpf(noise_smooth, randf_range(-1.0, 1.0), 0.02)
		var swell: float = 0.75 + 0.25 * sin(TAU * t / duration)
		samples[i] = (drone + noise_smooth * 0.35) * swell
	return _make_stream(samples, true)

func _gen_noise_burst(duration: float, decay: float, amp: float, smoothed: bool = false) -> AudioStreamWAV:
	var count: int = int(duration * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var smooth: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / MIX_RATE
		var env: float = exp(-decay * t)
		if smoothed:
			env = sin(PI * t / duration)
		var raw: float = randf_range(-1.0, 1.0)
		if smoothed:
			smooth = lerpf(smooth, raw, 0.15)
			raw = smooth
		samples[i] = raw * env * amp
	return _make_stream(samples)

func _gen_door_hit() -> AudioStreamWAV:
	var duration: float = 0.3
	var count: int = int(duration * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i: int in range(count):
		var t: float = float(i) / MIX_RATE
		var thump: float = sin(TAU * 85.0 * t) * exp(-12.0 * t)
		var clang: float = randf_range(-1.0, 1.0) * exp(-22.0 * t) * 0.5
		samples[i] = (thump + clang) * 0.85
	return _make_stream(samples)

func _gen_tone_sweep(duration: float, freq_from: float, freq_to: float, amp: float) -> AudioStreamWAV:
	var count: int = int(duration * MIX_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase_acc: float = 0.0
	for i: int in range(count):
		var t: float = float(i) / MIX_RATE
		var k: float = t / duration
		var freq: float = lerpf(freq_from, freq_to, k)
		phase_acc += TAU * freq / MIX_RATE
		var env: float = sin(PI * k)
		samples[i] = (sin(phase_acc) + 0.3 * randf_range(-1.0, 1.0)) * env * amp
	return _make_stream(samples)
