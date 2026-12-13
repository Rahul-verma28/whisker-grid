extends Node
## Autoload "Sfx": adaptive music, sound effects and vibration, each switchable in Settings.
##
## Music is two sample-locked loops of identical length: the calm melody and a percussion
## layer. set_intensity(0..1) fades the percussion in (vertical layering), e.g. as the
## player gets close to finishing a level.

const EFFECTS := ["click", "mark", "erase", "place", "region", "wrong", "star", "hint", "unlock", "win", "lose",
	"voice_mew", "voice_giggle", "voice_boop", "voice_yawn",
	"pop", "shimmer", "star_land", "coin", "heart_break"]

const MUSIC_DB := -13.0
const LAYER_MAX_DB := -15.0
const SILENT_DB := -60.0

var music_on := true
var sfx_on := true
var vibe_on := true
var music_vol := 1.0     # 0..1, on top of the mix levels
var sfx_vol := 1.0

var _music: AudioStreamPlayer
var _layer: AudioStreamPlayer
var _intensity := 0.0
var _layer_tween: Tween
var _pool: Array = []
var _next := 0
var _streams := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for e in EFFECTS:
		_streams[e] = load("res://assets/audio/%s.wav" % e)
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_music = _loop_player("res://assets/audio/music.ogg", MUSIC_DB)
	_layer = _loop_player("res://assets/audio/music_layer.ogg", SILENT_DB)


func _loop_player(path: String, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var stream := load(path) as AudioStreamOggVorbis
	if stream:
		stream.loop = true
	p.stream = stream
	p.volume_db = db
	add_child(p)
	return p


func play(effect: String, pitch := 1.0, volume_db := 0.0) -> void:
	if not sfx_on or not _streams.has(effect):
		return
	var p: AudioStreamPlayer = _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = _streams[effect]
	p.pitch_scale = pitch
	p.volume_db = volume_db + _vol_db(sfx_vol)
	p.play()


## Musical pitch for combo streaks: each step is one semitone up (capped at an octave).
func semitones(steps: int) -> float:
	return pow(2.0, clampi(steps, 0, 12) / 12.0)


static func _vol_db(v: float) -> float:
	return linear_to_db(maxf(v, 0.001))


func set_music_volume(v: float) -> void:
	music_vol = clampf(v, 0.0, 1.0)
	if _music and _music.playing:
		_music.volume_db = MUSIC_DB + _vol_db(music_vol)
		_apply_intensity(0.1)


func vibrate(ms: int) -> void:
	if vibe_on:
		Input.vibrate_handheld(ms)


func set_music(on: bool) -> void:
	music_on = on
	if on and not _music.playing:
		_music.play()
		_layer.play()                 # same length + same start = always in sync
		_music.volume_db = -40.0
		create_tween().tween_property(_music, "volume_db", MUSIC_DB + _vol_db(music_vol), 1.5)
		_apply_intensity(0.1)
	elif not on:
		_music.stop()
		_layer.stop()


## 0 = melody only, 1 = full percussion layer. Fades smoothly.
func set_intensity(v: float) -> void:
	v = clampf(v, 0.0, 1.0)
	if is_equal_approx(v, _intensity):
		return
	_intensity = v
	_apply_intensity(1.2)


func _apply_intensity(seconds: float) -> void:
	if _layer_tween:
		_layer_tween.kill()
	var db := SILENT_DB if _intensity <= 0.01 else lerpf(-30.0, LAYER_MAX_DB, sqrt(_intensity)) + _vol_db(music_vol)
	_layer_tween = create_tween()
	_layer_tween.tween_property(_layer, "volume_db", db, seconds).set_trans(Tween.TRANS_SINE)
