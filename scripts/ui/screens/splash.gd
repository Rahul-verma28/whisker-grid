class_name Splash
extends Control
## Boot screen: the logo's letters bounce in one by one, the friend peeks out from behind the
## logo plate, and a real progress bar follows the threaded loading of the heavy assets
## (3D friends, music). Tips rotate underneath while it loads.
##
##   var s := Splash.new(selected)
##   add_child(s)
##   s.start(paths)          # await s.loaded
##   s.finish()              # fades out and frees itself

signal loaded

const TIPS := [
	"Tap a cell to mark it ×. Double-tap to place a friend.",
	"Every row, column and colour hides exactly one friend.",
	"Friends never touch, not even diagonally.",
	"Stuck? Hints explain the logic, not just the answer.",
	"Pinch to zoom on the big 8×8 boards and up.",
	"A new daily puzzle arrives every day at midnight.",
]
const TITLE := "Whisker Grid"
const MIN_TIME := 0.45

var friend := "cat"
var _t := 0.0
var _paths: Array = []
var _progress := 0.0
var _shown := 0.0
var _tip := 0
var _tip_t := 0.0
var _done := false
var _sync := false        # single-threaded builds (web): load one asset per frame instead
var _sync_i := 0
var _font: Font
var _ui: Font


func _init(friend_id := "cat") -> void:
	friend = friend_id
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 60
	_font = Tokens.font("display", 700)
	_ui = Tokens.font("ui", 650)
	_tip = randi() % TIPS.size()


func start(paths: Array) -> void:
	_paths = []
	_sync = OS.has_feature("nothreads") or (OS.has_feature("web") and not OS.has_feature("threads"))
	for p in paths:
		if not ResourceLoader.exists(p):
			continue
		if _sync or ResourceLoader.load_threaded_request(p) == OK:
			_paths.append(p)
	set_process(true)


func _process(delta: float) -> void:
	_t += delta
	_tip_t += delta
	if _tip_t > 2.4:
		_tip_t = 0.0
		_tip = (_tip + 1) % TIPS.size()
	if not _done and _sync:
		if _t > 1.05 and _sync_i < _paths.size():    # after the logo lands (a load blocks the frame)
			load(_paths[_sync_i])
			_sync_i += 1
		_progress = 0.9 * _sync_i / maxf(1.0, _paths.size())
		if _sync_i >= _paths.size() and _t >= MIN_TIME:
			_done = true
			loaded.emit()
	elif not _done:
		var total := 0.0
		var pr := []
		for p in _paths:
			match ResourceLoader.load_threaded_get_status(p, pr):
				ResourceLoader.THREAD_LOAD_LOADED, ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
					total += 1.0
				_:
					total += float(pr[0]) if pr.size() > 0 else 0.0
		_progress = total / maxf(1.0, _paths.size()) * 0.9
		if (total >= _paths.size() and _t >= MIN_TIME) or _t > 8.0:     # never hang on a slow loader
			_done = true
			for p in _paths:
				ResourceLoader.load_threaded_get(p)      # keep them in the cache
			_progress = 0.9
			loaded.emit()
	_shown = lerpf(_shown, _progress, 1.0 - exp(-delta * 8.0))
	queue_redraw()


## Called by the app once screens are built: fill the bar, then fade away.
func finish() -> void:
	_progress = 1.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw := create_tween()
	tw.tween_interval(0.1)
	tw.tween_property(self, "modulate:a", 0.0, 0.24).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(queue_free)


func set_progress(v: float) -> void:
	_progress = maxf(_progress, v)


func _draw() -> void:
	var s := size
	var bg := Pal.c("bg")
	var accent := Pal.c("accent")
	var ink := Pal.c("ink")
	var card := Pal.c("card")
	draw_rect(Rect2(Vector2.ZERO, s), bg)
	var c := Vector2(s.x / 2.0, s.y * 0.42)
	# soft radial glow (vertex colours: no rings)
	var fan := PackedVector2Array([c])
	var cols := PackedColorArray([Color(accent, 0.2)])
	for i in 49:
		var a := TAU * i / 48.0
		fan.append(c + Vector2(cos(a), sin(a)) * s.x * 0.7)
		cols.append(Color(accent, 0.0))
	for i in 48:
		draw_polygon(PackedVector2Array([fan[0], fan[i + 1], fan[i + 2]]), PackedColorArray([cols[0], cols[i + 1], cols[i + 2]]))

	# the friend rises from behind the logo plate (eased, then a little bob)
	var rise := Tokens.ease_out_back(clampf((_t - 0.55) / 0.5, 0.0, 1.0))
	var bob := sin(_t * 2.6) * 4.0 if _t > 1.1 else 0.0
	var tex := Characters.icon(friend)
	var fs := Vector2(230, 230)
	var plate := Rect2(c + Vector2(-300, -64), Vector2(600, 150))
	var head_y := plate.position.y + 70.0 - rise * 134.0 + bob
	draw_set_transform(Vector2(c.x, head_y), sin(_t * 1.7) * 0.05 * rise, Vector2.ONE)
	draw_texture_rect(tex, Rect2(-fs / 2.0, fs), false)
	draw_set_transform(Vector2.ZERO)

	# logo plate
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(60)
	sb.anti_aliasing_size = 1.2
	sb.bg_color = Tokens.lip(card)
	var pop := Tokens.ease_out_back(clampf(_t / 0.35, 0.0, 1.0))
	var pr := Rect2(plate.get_center() - plate.size * pop / 2.0, plate.size * pop)
	draw_style_box(sb, Rect2(pr.position + Vector2(0, 10), pr.size))
	sb.bg_color = card
	draw_style_box(sb, pr)

	# letters drop in with a stagger and land with a squash
	var size_px := 88
	var total_w := _font.get_string_size(TITLE, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var x := c.x - total_w / 2.0
	var base := plate.get_center().y + size_px * 0.34
	for i in TITLE.length():
		var ch := TITLE[i]
		var w := _font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		var lt := clampf((_t - 0.12 - i * 0.05) / 0.45, 0.0, 1.0)
		if lt > 0.0 and ch != " ":
			var y := base - (1.0 - Tokens.ease_out_bounce(lt)) * 160.0
			var sq := 1.0 + 0.18 * sin(clampf((lt - 0.55) / 0.45, 0.0, 1.0) * PI) * (1.0 - lt)
			draw_set_transform(Vector2(x + w / 2.0, y), 0.0, Vector2(sq, 2.0 - sq))
			draw_string(_font, Vector2(-w / 2.0, 0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, Color(accent, lt * 4.0))
			draw_set_transform(Vector2.ZERO)
		x += w

	# progress bar + tip
	var bar := Rect2(Vector2(s.x * 0.2, s.y * 0.72), Vector2(s.x * 0.6, 22))
	sb.set_corner_radius_all(11)
	sb.bg_color = Color(ink, 0.08)
	draw_style_box(sb, bar)
	sb.bg_color = accent
	draw_style_box(sb, Rect2(bar.position, Vector2(maxf(22.0, bar.size.x * _shown), bar.size.y)))
	sb.bg_color = Color(1, 1, 1, 0.3)
	draw_style_box(sb, Rect2(bar.position + Vector2(8, 4), Vector2(maxf(0.0, bar.size.x * _shown - 16.0), 6)))
	var a := clampf(minf(_tip_t / 0.3, (2.4 - _tip_t) / 0.3), 0.0, 1.0)
	var tip: String = TIPS[_tip]
	draw_multiline_string(_ui, Vector2(s.x * 0.1, bar.end.y + 62), tip, HORIZONTAL_ALIGNMENT_CENTER, s.x * 0.8, 26, 3,
		Color(Pal.c("soft"), a))
