extends Node
## Local recorder mix. The simulation owns breathing phase, effort and suspended silt.
## Inhale / exhaust are separate stems, never a wall-clock loop.
const CLIPS := [
	"current", "in0", "in1", "in2", "in3",
	"out0", "out1", "out2", "out3", "out4",
	"fin0", "fin1", "impact", "start", "low", "marker", "light"
]
const COOLDOWN := {"impact": 0.68, "light": 0.11, "marker": 0.32, "low": 4.0, "start": 0.3}
var _players := {}
var _gain := {}
var _cooldowns := {}
var _random := RandomNumberGenerator.new()
var _last_in := -1
var _last_out := -1
var _previous := -1.0
var _rate := 1.0
var _stroke := 0.0
var _side := 0
var _quiet := false
var _finished := false
var _flow := -52.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_random.seed = 50901437
	for id in CLIPS:
		var p := AudioStreamPlayer.new()
		p.name = id
		p.stream = load("res://audio/%s.wav" % id)
		_players[id] = p
		add_child(p)
	var loop: AudioStreamWAV = _players.current.stream
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_begin = 0
	loop.loop_end = int(round(loop.get_length() * loop.mix_rate))

func _gain_db(id: String, db: float) -> void:
	_gain[id] = db
	_players[id].volume_db = -100.0 if _quiet else db

func _play(id: String, gain_db: float, pitch: float) -> void:
	var p: AudioStreamPlayer = _players[id]
	_gain_db(id, gain_db)
	p.pitch_scale = pitch
	p.play()

func set_quiet(value: bool) -> void:
	_quiet = value
	for id in _gain:
		_gain_db(id, _gain[id])

func cue(id: String) -> void:
	if _finished or not COOLDOWN.has(id) or _cooldowns.get(id, 0.0) > 0.0:
		return
	_cooldowns[id] = COOLDOWN[id]
	var mechanical := id == "light" or id == "impact"
	_play(id, _random.randf_range(-1.4, 0.0) if mechanical else 0.0,
		_random.randf_range(0.91, 1.06) if mechanical else 1.0)

func tick(dt: float, phase: float, effort: float, silt: float) -> void:
	if _finished or dt <= 0.0 or get_tree().paused:
		return
	for id in _cooldowns:
		_cooldowns[id] -= dt
	if not _players.current.playing:
		_play("current", _flow, 1.0)
	_flow = lerpf(_flow, 2.0 + 3.0 * effort + 1.6 * silt, 1.0 - exp(-dt * 3.0))
	_gain_db("current", _flow)
	# Estimate cycle speed smoothly. Set pitch only at the next valve opening.
	if _previous >= 0.0:
		var step := fposmod(phase - _previous, 1.0)
		if step < 0.12:
			_rate = lerpf(_rate, clampf(step * 5.0 / dt, 0.84, 1.32), 1.0 - exp(-dt * 3.0))
	if phase < _previous or (_previous < 0.0 and phase < 0.18):
		_last_in = (_last_in + _random.randi_range(1, 3)) % 4
		_play("in%d" % _last_in, _random.randf_range(-0.8, 0.7) + effort * 1.8,
			_rate * _random.randf_range(0.981, 1.023))
	if _previous < 0.48 and phase >= 0.48 and (_previous >= 0.0 or phase < 0.60):
		_last_out = (_last_out + _random.randi_range(1, 4)) % 5
		_play("out%d" % _last_out, _random.randf_range(-0.8, 0.3) + effort * 1.1,
			_rate * _random.randf_range(0.967, 1.024))
	_previous = phase
	_stroke -= dt
	if effort > 0.12 and _stroke <= 0.0:
		_stroke = _random.randf_range(1.04, 1.39) * lerpf(1.44, 0.82, effort)
		_side = 1 - _side
		_play("fin%d" % _side, -11.0 + effort * 11.0 + silt, _random.randf_range(0.90, 1.08))

## Call before ending a fixed-frame capture so Godot can drain the last buffer.
func finish() -> void:
	_finished = true
	for p in _players.values():
		p.stream_paused = false
		p.stop()

