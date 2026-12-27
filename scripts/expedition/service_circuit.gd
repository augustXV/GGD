extends RefCounted

var state: Dictionary

func _init(memory: Dictionary) -> void:
	if not memory.has("service"):
		memory.service = {
			"power": false, "damper": true, "water": 0.85, "feed": true,
			"drain": false, "collector": 0.0, "heat": true, "leak": true,
			"temperature": -8.0, "fixed": false, "open": false, "delivered": false
		}
	state = memory.service

func spores() -> bool:
	return state.power and state.damper

func pressure() -> int:
	return (2 if state.leak else 4) if state.heat else 0

func tick(dt: float) -> void:
	var inflow := 0.035 if state.feed else 0.0
	var outflow := (0.16 if state.power else 0.0) + (0.085 if state.drain else 0.0)
	var available: float = state.water + inflow * dt
	var drained := minf(available, outflow * dt)
	state.water = minf(1.0, available - drained)
	state.collector += drained
	state.temperature = move_toward(state.temperature, 12.0 if pressure() == 4 else -8.0, 2.0 * dt)

func blocked_reason() -> String:
	if state.water > 0.15:
		return "Высокая вода. Запустите насос или откройте слив."
	if state.temperature < 1.0:
		return "Затвор обледенел. Восстановите отопление."
	return ""

func repair() -> bool:
	if state.heat or not state.leak:
		return false
	state.leak = false
	return true
