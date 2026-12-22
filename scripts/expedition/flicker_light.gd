extends OmniLight3D

var _base: float = 1.6
var _t: float = 0.0

func _ready() -> void:
	_base = light_energy

func _process(delta: float) -> void:
	_t += delta
	var flick: float = 0.75 + 0.25 * sin(_t * 13.0) * sin(_t * 7.3)
	if randf() < 0.01:
		flick = 0.1
	light_energy = _base * flick * float(get_meta("lit_boost", 1.0))
