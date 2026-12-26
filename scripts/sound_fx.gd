extends Node
class_name SoundFX

## Procedural 16-bit mono PCM sound effects generator with a pooled AudioStreamPlayer bank.
## Fully self-contained (no external audio assets required) and safe in headless mode.

const MIX_RATE: int = 22050
const POOL_SIZE: int = 10

var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0

var _stream_shoot: AudioStreamWAV
var _stream_hit: AudioStreamWAV
var _stream_destroy: AudioStreamWAV
var _stream_damage: AudioStreamWAV
var _stream_ui_click: AudioStreamWAV
var _stream_wave_clear: AudioStreamWAV
var _stream_game_over: AudioStreamWAV


func _ready() -> void:
	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SFXPlayer_%d" % i
		player.volume_db = -6.0
		add_child(player)
		_players.append(player)

	_stream_shoot = _make_shoot()
	_stream_hit = _make_hit()
	_stream_destroy = _make_destroy()
	_stream_damage = _make_damage()
	_stream_ui_click = _make_ui_click()
	_stream_wave_clear = _make_wave_clear()
	_stream_game_over = _make_game_over()


func play_shoot() -> void:
	_play(_stream_shoot, randf_range(0.96, 1.05), -8.0)


func play_hit(combo: int = 1) -> void:
	var pitch: float = clampf(1.0 + float(maxi(combo - 1, 0)) * 0.08, 1.0, 1.5)
	_play(_stream_hit, pitch, -6.0)


func play_destroy() -> void:
	_play(_stream_destroy, randf_range(0.94, 1.06), -4.5)


func play_damage() -> void:
	_play(_stream_damage, 1.0, -3.0)


func play_ui_click() -> void:
	_play(_stream_ui_click, 1.0, -9.0)


func play_wave_clear() -> void:
	_play(_stream_wave_clear, 1.0, -5.0)


func play_game_over() -> void:
	_play(_stream_game_over, 1.0, -5.0)


func _play(stream: AudioStreamWAV, pitch: float, volume_db: float) -> void:
	if stream == null or _players.is_empty():
		return
	var player: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	player.stream = stream
	player.pitch_scale = pitch
	player.volume_db = volume_db
	player.play()


func _build_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var count: int = samples.size()
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in range(count):
		var clamped: float = clampf(samples[i], -1.0, 1.0)
		var pcm: int = int(round(clamped * 32767.0))
		data.encode_s16(i * 2, pcm)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav


func _make_shoot() -> AudioStreamWAV:
	var duration: float = 0.10
	var count: int = int(duration * float(MIX_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i in range(count):
		var t: float = float(i) / float(count)
		var freq: float = lerpf(980.0, 210.0, pow(t, 0.55))
		phase += TAU * freq / float(MIX_RATE)
		var env: float = (1.0 - t) * (1.0 - t)
		var tone: float = sin(phase) * 0.65 + sin(phase * 2.0) * 0.25
		samples[i] = tone * env * 0.7
	return _build_wav(samples)


func _make_hit() -> AudioStreamWAV:
	var duration: float = 0.12
	var count: int = int(duration * float(MIX_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i in range(count):
		var t: float = float(i) / float(count)
		var freq: float = lerpf(580.0, 920.0, t)
		phase += TAU * freq / float(MIX_RATE)
		var env: float = exp(-t * 9.0) * minf(t * 40.0, 1.0)
		var tone: float = sin(phase) * 0.6 + sin(phase * 1.5) * 0.35
		samples[i] = tone * env * 0.8
	return _build_wav(samples)


func _make_destroy() -> AudioStreamWAV:
	var duration: float = 0.22
	var count: int = int(duration * float(MIX_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4201
	var phase_low: float = 0.0
	var phase_high: float = 0.0
	for i in range(count):
		var t: float = float(i) / float(count)
		var freq_low: float = lerpf(160.0, 48.0, t)
		var freq_high: float = lerpf(840.0, 320.0, t)
		phase_low += TAU * freq_low / float(MIX_RATE)
		phase_high += TAU * freq_high / float(MIX_RATE)
		var thump_env: float = exp(-t * 7.5)
		var noise_env: float = exp(-t * 14.0)
		var noise: float = rng.randf_range(-1.0, 1.0) * 0.35 * noise_env
		var shimmer: float = sin(phase_high) * 0.25 * exp(-t * 11.0)
		samples[i] = (sin(phase_low) * 0.65 * thump_env + noise + shimmer) * 0.9
	return _build_wav(samples)


func _make_damage() -> AudioStreamWAV:
	var duration: float = 0.25
	var count: int = int(duration * float(MIX_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i in range(count):
		var t: float = float(i) / float(count)
		var freq: float = 135.0 if fmod(t * 12.0, 1.0) < 0.5 else 98.0
		phase += TAU * freq / float(MIX_RATE)
		var saw: float = 2.0 * (fmod(phase / TAU, 1.0)) - 1.0
		var env: float = (1.0 - t) * minf(t * 30.0, 1.0)
		samples[i] = (saw * 0.45 + sin(phase * 0.5) * 0.4) * env * 0.85
	return _build_wav(samples)


func _make_ui_click() -> AudioStreamWAV:
	var duration: float = 0.04
	var count: int = int(duration * float(MIX_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i in range(count):
		var t: float = float(i) / float(count)
		phase += TAU * 1150.0 / float(MIX_RATE)
		var env: float = exp(-t * 18.0) * minf(t * 60.0, 1.0)
		samples[i] = sin(phase) * env * 0.65
	return _build_wav(samples)


func _make_wave_clear() -> AudioStreamWAV:
	var notes: Array[float] = [523.25, 659.25, 783.99]
	var note_dur: float = 0.13
	var total_dur: float = 0.40
	var count: int = int(total_dur * float(MIX_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	for n in range(notes.size()):
		var start_i: int = int(float(n) * note_dur * float(MIX_RATE))
		var note_len: int = int(0.18 * float(MIX_RATE))
		var freq: float = notes[n]
		var phase: float = 0.0
		for k in range(note_len):
			var idx: int = start_i + k
			if idx >= count:
				break
			var t: float = float(k) / float(note_len)
			phase += TAU * freq / float(MIX_RATE)
			var env: float = exp(-t * 5.0) * minf(t * 35.0, 1.0)
			samples[idx] += (sin(phase) * 0.55 + sin(phase * 2.0) * 0.15) * env * 0.55
	return _build_wav(samples)


func _make_game_over() -> AudioStreamWAV:
	var notes: Array[float] = [392.00, 311.13, 261.63]
	var note_dur: float = 0.17
	var total_dur: float = 0.55
	var count: int = int(total_dur * float(MIX_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	for n in range(notes.size()):
		var start_i: int = int(float(n) * note_dur * float(MIX_RATE))
		var note_len: int = int(0.28 * float(MIX_RATE))
		var freq: float = notes[n]
		var phase: float = 0.0
		for k in range(note_len):
			var idx: int = start_i + k
			if idx >= count:
				break
			var t: float = float(k) / float(note_len)
			phase += TAU * freq / float(MIX_RATE)
			var env: float = exp(-t * 3.8) * minf(t * 30.0, 1.0)
			samples[idx] += (sin(phase) * 0.55 + sin(phase * 1.5) * 0.18) * env * 0.5
	return _build_wav(samples)
