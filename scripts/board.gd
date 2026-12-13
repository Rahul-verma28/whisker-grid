class_name Board
extends Control
## The puzzle board: draws regions as merged rounded pieces with a bevel and a per-region
## pattern (colour is never the only cue), handles touch, and owns all board "juice".
##
##   Tap        -> toggle ✕ (ink stroke draws on)
##   Double-tap -> place a friend (checked instantly: right ones pop out of the tile, wrong
##                 ones shake the tile and cost a heart)
##   Drag       -> paint ✕ (or erase if the drag starts on a ✕)
##   Pinch      -> zoom + pan on 8×8 and bigger boards (wheel / trackpad on desktop)

signal changed
signal solved
signal cat_placed(idx: int, correct: bool, broken_rule: String)
signal tapped(idx: int)

const EMPTY := 0
const MARK := 1
const CAT := 2
const DOUBLE_TAP_SEC := 0.32
const ZOOM_FROM_SIZE := 8
const ZOOM_MAX := 2.4

## Older code reads this; regions now use Pal.tiles() / Tokens.REGION_COLORS.
const PALETTE := [Color("#F7A68C"), Color("#EEC56A"), Color("#B6CF73"), Color("#7FD3A4"), Color("#6CCBCB"),
	Color("#86B7EC"), Color("#A7A3EE"), Color("#CE9BE3"), Color("#F09AC0"), Color("#D7B796")]

var n: int = 5
var regions: Array = []
var solution: Array = []
var colors: Array = []
var patterns: Array = []        # pattern name per region
var state: Array = []
var locked := false
var found_regions := {}         # region -> true
var auto_mark := false          # manual crossing by default; player crosses cells themselves
var drag_enabled := true        # the tutorial turns drag-painting off

var cat_tex: Texture2D
var _history: Array = []        # undo stack; action = Array of [idx, old, new]
var _redo: Array = []
var _action: Array = []
var _press_idx := -1
var _last_idx := -1
var _dragging := false
var _drag_value := -1
var _last_tap_idx := -1
var _last_tap_time := -10.0
var _last_tap_old := EMPTY

# animation clock (scaled by Engine.time_scale, so slow-mo slows the board too)
var _clock := 0.0
var _busy_until := 0.0
var _press := {}       # idx -> start
var _xdraw := {}       # idx -> start (✕ draw-on; may be in the future for ripples)
var _pop := {}         # idx -> start (friend pop-out)
var _shake := {}       # idx -> start
var _hop := {}         # idx -> start (friend wave)
var _shock: Array = [] # [idx, start]
var _shimmer := {}     # idx -> start
var _hint_idx := -1
var _hint_group: Array = []     # cells the hint talks about (softly lit while it shows)
var _hint_t := 0.0

# zoom / pan
var _zoom := 1.0
var _pan := Vector2.ZERO
var _touches := {}
var _pinch := false
var _pinch_d0 := 1.0
var _pinch_z0 := 1.0
var _pinch_c0 := Vector2.ZERO
var _pan0 := Vector2.ZERO

var _fx: Array = []    # pooled particle emitters
var _fx_next := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	if cat_tex == null:
		cat_tex = Characters.icon("cat")
	resized.connect(queue_redraw)
	for i in 8:
		var p := CPUParticles2D.new()
		p.emitting = false
		p.one_shot = true
		p.z_index = 3
		add_child(p)
		_fx.append(p)


func setup(puzzle: Dictionary, color_seed: int) -> void:
	n = puzzle["size"]
	regions = puzzle["regions"]
	solution = puzzle["solution"]
	var rng := RandomNumberGenerator.new()
	rng.seed = color_seed
	colors = Pal.tiles()
	patterns = Tokens.REGION_PATTERNS.duplicate()
	var order: Array = range(colors.size())
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = order[i]
		order[i] = order[j]
		order[j] = t
	colors = order.map(func(k): return colors[k])
	patterns = order.map(func(k): return Tokens.REGION_PATTERNS[k % Tokens.REGION_PATTERNS.size()])
	state = []
	state.resize(n * n)
	state.fill(EMPTY)
	found_regions.clear()
	_history.clear()
	_redo.clear()
	for d in [_press, _xdraw, _pop, _shake, _hop, _shimmer]:
		d.clear()
	_shock.clear()
	_hint_idx = -1
	_last_tap_idx = -1
	_zoom = 1.0
	_pan = Vector2.ZERO
	locked = false
	queue_redraw()
	changed.emit()


func region_color(region: int) -> Color:
	return colors[region % colors.size()]


func region_pattern(region: int) -> Texture2D:
	return Board.pattern_texture(patterns[region % patterns.size()])


func cell_center_global(idx: int) -> Vector2:
	return get_global_transform() * _to_screen(_cell_rect(idx).get_center())


func cat_count() -> int:
	return state.count(CAT)


func can_undo() -> bool:
	return not locked and not _history.is_empty()


func can_redo() -> bool:
	return not locked and not _redo.is_empty()


func has_marks() -> bool:
	return state.has(MARK)


# ------------------------------------------------------------------ geometry

func _cell_size() -> float:
	return floor((min(size.x, size.y) - 32.0) / n)


func _origin() -> Vector2:
	var cs := _cell_size()
	return ((size - Vector2(cs * n, cs * n)) / 2.0).floor()


func _cell_rect(idx: int) -> Rect2:
	var cs := _cell_size()
	return Rect2(_origin() + Vector2(idx % n, idx / n) * cs, Vector2(cs, cs))


func _offset() -> Vector2:
	return _pan + size / 2.0 * (1.0 - _zoom)


func _to_screen(p: Vector2) -> Vector2:
	return p * _zoom + _offset()


func _to_content(p: Vector2) -> Vector2:
	return (p - _offset()) / _zoom


func _cell_at(screen_pos: Vector2) -> int:
	var cs := _cell_size()
	var p := (_to_content(screen_pos) - _origin()) / cs
	if p.x < 0 or p.y < 0 or p.x >= n or p.y >= n:
		return -1
	return int(p.y) * n + int(p.x)


# ------------------------------------------------------------------ input

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _can_zoom() -> bool:
	return n >= ZOOM_FROM_SIZE


func _gui_input(event: InputEvent) -> void:
	if state.is_empty():
		return
	# ---- pinch zoom (touch), wheel / trackpad zoom (desktop)
	var st := event as InputEventScreenTouch
	var sd := event as InputEventScreenDrag
	if st:
		if st.pressed:
			_touches[st.index] = st.position
		else:
			_touches.erase(st.index)
		if _touches.size() >= 2 and _can_zoom() and not _pinch:
			_start_pinch()
		elif _touches.is_empty():
			_pinch = false
		return
	if sd:
		_touches[sd.index] = sd.position
		if _pinch and _touches.size() >= 2:
			_update_pinch()
		return
	var mg := event as InputEventMagnifyGesture
	if mg and _can_zoom():
		_zoom_at(mg.position, _zoom * mg.factor)
		accept_event()
		return
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and _can_zoom() and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_zoom_at(mb.position, _zoom * (1.12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12))
		accept_event()
		return
	if _pinch or locked:
		return
	# ---- taps and strokes
	var mm := event as InputEventMouseMotion
	if mb and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			var idx := _cell_at(mb.position)
			if idx < 0:
				return
			_press_idx = idx
			_last_idx = idx
			_dragging = false
			_action = []
			_press[idx] = _clock
			_busy(0.4)
			tapped.emit(idx)
			match int(state[idx]):
				EMPTY: _drag_value = MARK
				MARK: _drag_value = EMPTY
				_: _drag_value = -1
		elif _press_idx >= 0:
			if not _dragging:
				_tap(_press_idx)
			_commit()
			_press_idx = -1
		accept_event()
	elif mm and _press_idx >= 0 and drag_enabled:
		# walk the segment since the last event so fast swipes don't skip cells
		var from := mm.position - mm.relative
		var steps := maxi(1, ceili(mm.relative.length() / (_cell_size() * _zoom * 0.25)))
		for s in range(1, steps + 1):
			var idx := _cell_at(from.lerp(mm.position, float(s) / steps))
			if idx >= 0 and idx != _last_idx:
				if not _dragging:
					_dragging = true
					_last_tap_idx = -1
					_paint(_press_idx)
				_paint(idx)
				_last_idx = idx
		accept_event()


func _start_pinch() -> void:
	_pinch = true
	_cancel_stroke()
	var pts := _touches.values()
	_pinch_d0 = maxf(1.0, (pts[0] as Vector2).distance_to(pts[1]))
	_pinch_c0 = ((pts[0] as Vector2) + (pts[1] as Vector2)) / 2.0
	_pinch_z0 = _zoom
	_pan0 = _pan


func _update_pinch() -> void:
	var pts := _touches.values()
	var d := maxf(1.0, (pts[0] as Vector2).distance_to(pts[1]))
	var c := ((pts[0] as Vector2) + (pts[1] as Vector2)) / 2.0
	var z := clampf(_pinch_z0 * d / _pinch_d0, 1.0, ZOOM_MAX)
	# keep the content point under the pinch centre fixed, then follow the centre
	var content := (_pinch_c0 - (_pan0 + size / 2.0 * (1.0 - _pinch_z0))) / _pinch_z0
	_zoom = z
	_pan = c - content * z - size / 2.0 * (1.0 - z)
	_clamp_pan()
	queue_redraw()


func _zoom_at(screen_pos: Vector2, z: float) -> void:
	var content := _to_content(screen_pos)
	_zoom = clampf(z, 1.0, ZOOM_MAX)
	_pan = screen_pos - content * _zoom - size / 2.0 * (1.0 - _zoom)
	_clamp_pan()
	queue_redraw()


func _clamp_pan() -> void:
	var lim := size * (_zoom - 1.0) / 2.0
	_pan = _pan.clamp(-lim, lim)


func _cancel_stroke() -> void:
	for i in range(_action.size() - 1, -1, -1):
		state[_action[i][0]] = _action[i][1]
	_action = []
	_press_idx = -1
	_dragging = false
	queue_redraw()


func _tap(idx: int) -> void:
	if state[idx] == CAT:
		Sfx.play("pop", randf_range(0.95, 1.1), -6.0)
		return
	var t := _now()
	if idx == _last_tap_idx and t - _last_tap_time < DOUBLE_TAP_SEC:
		# second tap of a double-tap: undo the first tap's ✕, then try a friend
		_last_tap_idx = -1
		if not _history.is_empty():
			_history.pop_back()
		state[idx] = _last_tap_old
		_xdraw.erase(idx)
		try_cat(idx)
		return
	_last_tap_idx = idx
	_last_tap_time = t
	_last_tap_old = state[idx]
	var marking: bool = state[idx] == EMPTY
	_set_cell(idx, MARK if marking else EMPTY)
	Sfx.play("mark" if marking else "erase", randf_range(0.95, 1.08))
	Sfx.vibrate(8)


func _paint(idx: int) -> void:
	if _drag_value < 0:
		return
	if _drag_value == MARK and state[idx] == EMPTY:
		_set_cell(idx, MARK)
		Sfx.play("mark", randf_range(0.9, 1.15), -5.0)
	elif _drag_value == EMPTY and state[idx] == MARK:
		_set_cell(idx, EMPTY)
		Sfx.play("erase", randf_range(0.9, 1.15), -5.0)


func _set_cell(idx: int, value: int, record := true) -> void:
	if state[idx] == value:
		return
	if record:
		_action.append([idx, state[idx], value])
	state[idx] = value
	if value == MARK:
		_xdraw[idx] = _clock
		_busy(0.3)
	queue_redraw()
	changed.emit()


func _commit() -> void:
	if not _action.is_empty():
		_history.append(_action)
		_redo.clear()
	_action = []
	changed.emit()


## Places a friend if it's the right cell; otherwise reports which rule it broke.
func try_cat(idx: int) -> bool:
	if locked or state[idx] == CAT:
		return false
	var r := idx / n
	clear_hint()
	if int(solution[r]) == idx % n:
		state[idx] = CAT
		_xdraw.erase(idx)
		var reg: int = regions[idx]
		found_regions[reg] = true
		_strip_history(idx)
		_pop[idx] = _clock
		_shock.append([idx, _clock])
		_ripple_from(idx)
		_emit("sparkle", idx)
		_emit("dust", idx)
		Sfx.vibrate(30)
		_busy(1.2)
		cat_placed.emit(idx, true, "")
		changed.emit()
		if cat_count() == n:
			locked = true
			for i in n * n:
				if state[i] == CAT:
					_hop[i] = _clock + 0.5 + (i / n) * 0.09     # a bouncing wave, row by row
			_busy(2.5)
			solved.emit()
		elif auto_mark:
			_auto_mark(idx)
		return true
	state[idx] = MARK      # wrong spot: leave a ✕ so the player learns from it
	_strip_history(idx)
	_shake[idx] = _clock
	_xdraw[idx] = _clock + 0.12
	Sfx.vibrate(60)
	_busy(0.6)
	cat_placed.emit(idx, false, _broken_rule(idx))
	changed.emit()
	return false


## Row, column and region shimmer outward from the new friend; the other friends wave.
func _ripple_from(idx: int) -> void:
	var r := idx / n
	var c := idx % n
	for i in n * n:
		var ri := i / n
		var ci := i % n
		if ri == r or ci == c or regions[i] == regions[idx]:
			_shimmer[i] = _clock + Vector2(ri - r, ci - c).length() * 0.045
		if state[i] == CAT and i != idx:
			_hop[i] = _clock + 0.12 + Vector2(ri - r, ci - c).length() * 0.06


## Cells that can no longer hold a friend fade to ✕ in a staggered ripple.
func _auto_mark(idx: int) -> void:
	var r := idx / n
	var c := idx % n
	for i in n * n:
		if state[i] != EMPTY:
			continue
		var ri := i / n
		var ci := i % n
		if ri == r or ci == c or regions[i] == regions[idx] or (absi(ri - r) <= 1 and absi(ci - c) <= 1):
			state[i] = MARK
			_xdraw[i] = _clock + 0.18 + Vector2(ri - r, ci - c).length() * 0.04
	_busy(1.0)
	queue_redraw()
	changed.emit()


func _strip_history(idx: int) -> void:
	# friends and judged cells are final, so undo/redo should never touch them
	for stack in [_history, _redo]:
		for act in stack:
			for i in range(act.size() - 1, -1, -1):
				if act[i][0] == idx:
					act.remove_at(i)
	_history = _history.filter(func(a): return not a.is_empty())
	_redo = _redo.filter(func(a): return not a.is_empty())


func _broken_rule(idx: int) -> String:
	var r := idx / n
	var c := idx % n
	for i in n * n:
		if state[i] != CAT:
			continue
		var ri := i / n
		var ci := i % n
		if absi(ri - r) <= 1 and absi(ci - c) <= 1:
			return "touch"
		if ri == r or ci == c:
			return "line"
		if regions[i] == regions[idx]:
			return "color"
	return ""


# ------------------------------------------------------------------ actions

func undo() -> void:
	if not can_undo():
		return
	var act: Array = _history.pop_back()
	for i in range(act.size() - 1, -1, -1):
		if state[act[i][0]] != CAT:
			state[act[i][0]] = act[i][1]
	_redo.append(act)
	Sfx.play("erase", 0.9, -4.0)
	queue_redraw()
	changed.emit()


func redo() -> void:
	if not can_redo():
		return
	var act: Array = _redo.pop_back()
	for e in act:
		if state[e[0]] != CAT:
			state[e[0]] = e[2]
			if e[2] == MARK:
				_xdraw[e[0]] = _clock
	_history.append(act)
	Sfx.play("mark", 1.1, -4.0)
	_busy(0.3)
	queue_redraw()
	changed.emit()


func clear_marks() -> void:
	if locked:
		return
	_action = []
	for i in n * n:
		if state[i] == MARK:
			_set_cell(i, EMPTY)
	_commit()


## Reveals one correct friend. Returns its index, or -1 if nothing to do.
func hint() -> int:
	if locked:
		return -1
	for r in n:
		var good := r * n + int(solution[r])
		if state[good] != CAT:
			try_cat(good)
			return good
	return -1


## Pulsing gold ring on a cell (used while the companion explains a hint).
func show_hint(idx: int, group: Array = []) -> void:
	_hint_idx = idx
	_hint_group = group
	_hint_t = _clock
	set_process(true)


func clear_hint() -> void:
	_hint_idx = -1
	_hint_group = []
	queue_redraw()


# ------------------------------------------------------------------ particles

func _emit(kind: String, idx: int) -> void:
	var p: CPUParticles2D = _fx[_fx_next]
	_fx_next = (_fx_next + 1) % _fx.size()
	var cs := _cell_size() * _zoom
	var c := _to_screen(_cell_rect(idx).get_center())
	p.emitting = false
	match kind:
		"sparkle":
			p.texture = Board.sparkle_texture()
			p.position = c
			p.amount = Tokens.particles(12)
			p.lifetime = 0.7
			p.explosiveness = 0.95
			p.direction = Vector2.UP
			p.spread = 180.0
			p.gravity = Vector2(0, 160)
			p.initial_velocity_min = cs * 1.6
			p.initial_velocity_max = cs * 3.2
			p.damping_min = cs * 3.0
			p.damping_max = cs * 4.0
			p.angular_velocity_min = -220.0
			p.angular_velocity_max = 220.0
			p.scale_amount_min = cs / 90.0
			p.scale_amount_max = cs / 50.0
			var g := Gradient.new()
			g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
			g.colors = PackedColorArray([Color("#FFF6C8"), Color("#FFD966"), Color(1, 0.85, 0.4, 0.0)])
			p.color_ramp = g
		"dust":
			p.texture = Board.soft_dot_texture()
			p.position = c + Vector2(0, cs * 0.32)
			p.amount = Tokens.particles(10)
			p.lifetime = 0.55
			p.explosiveness = 1.0
			p.direction = Vector2.UP
			p.spread = 80.0
			p.gravity = Vector2(0, 40)
			p.initial_velocity_min = cs * 0.8
			p.initial_velocity_max = cs * 1.6
			p.damping_min = cs * 3.0
			p.damping_max = cs * 4.0
			p.angular_velocity_min = 0.0
			p.angular_velocity_max = 0.0
			p.scale_amount_min = cs / 120.0
			p.scale_amount_max = cs / 70.0
			var g := Gradient.new()
			g.offsets = PackedFloat32Array([0.0, 1.0])
			g.colors = PackedColorArray([Color(1, 0.97, 0.9, 0.85), Color(1, 0.97, 0.9, 0.0)])
			p.color_ramp = g
	p.restart()
	p.emitting = true


# ------------------------------------------------------------------ generated textures

static var _tex_cache := {}


static func _make_tex(key: String, size_px: int, alpha_fn: Callable) -> Texture2D:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var img := Image.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	for y in size_px:
		for x in size_px:
			var a: float = alpha_fn.call((x + 0.5) / size_px, (y + 0.5) / size_px)
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


static func _aa(d: float, w: float) -> float:
	# 1 inside distance w, smooth 1.5px-ish falloff (texture is 96 px per cell)
	return clampf((w - d) * 60.0 + 0.5, 0.0, 1.0)


## One cell's worth of pattern (seamless across cells), white with alpha.
static func pattern_texture(kind: String) -> Texture2D:
	return _make_tex("pat_" + kind, 96, func(u: float, v: float) -> float:
		match kind:
			"dots":
				return maxf(_aa(Vector2(u, v).distance_to(Vector2(0.25, 0.25)), 0.09), _aa(Vector2(u, v).distance_to(Vector2(0.75, 0.75)), 0.09))
			"diag":
				return _aa(absf(fposmod(u + v, 0.5) - 0.25), 0.07)
			"waves":
				return _aa(absf(fposmod(v + 0.06 * sin(u * TAU), 0.5) - 0.25), 0.045)
			"checks":
				return 0.55 if (int(u * 2.0) + int(v * 2.0)) % 2 == 0 else 0.0
			"rings":
				return _aa(absf(Vector2(u, v).distance_to(Vector2(0.5, 0.5)) - 0.27), 0.045)
			"hstripes":
				return _aa(absf(fposmod(v, 1.0 / 3.0) - 1.0 / 6.0), 0.05)
			"triangles":
				var q := Vector2(u - 0.5, v - 0.56)
				return _aa(maxf(-q.y - 0.16, maxf(q.y * 0.5 + absf(q.x) * 0.87 - 0.08, 0.0)) * 3.0, 0.02)
			"crosses":
				var px := absf(u - 0.5)
				var py := absf(v - 0.5)
				return maxf(_aa(maxf(px, py * 0.28), 0.06), _aa(maxf(py, px * 0.28), 0.06)) * (1.0 if px < 0.22 and py < 0.22 else 0.0)
			"hearts":
				var x := (u - 0.5) * 3.2
				var y := (0.48 - v) * 3.2
				var f := pow(x * x + y * y - 1.0, 3.0) - x * x * y * y * y
				return clampf(-f * 30.0, 0.0, 1.0)
			"diamonds":
				return _aa(absf(u - 0.5) + absf(v - 0.5), 0.2)
		return 0.0)


static func sparkle_texture() -> Texture2D:
	return _make_tex("sparkle", 48, func(u: float, v: float) -> float:
		var x := absf(u - 0.5) * 2.0
		var y := absf(v - 0.5) * 2.0
		return clampf(1.0 - (sqrt(x) + sqrt(y)) * 0.9, 0.0, 1.0) * 1.6)


static func soft_dot_texture() -> Texture2D:
	return _make_tex("dot", 32, func(u: float, v: float) -> float:
		return clampf(1.0 - Vector2(u, v).distance_to(Vector2(0.5, 0.5)) * 2.0, 0.0, 1.0))


# ------------------------------------------------------------------ animation

func _busy(seconds: float) -> void:
	_busy_until = maxf(_busy_until, _clock + seconds)
	set_process(true)


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()
	if _clock > _busy_until and _hint_idx < 0:
		set_process(false)


static func _ease_out_elastic(t: float) -> float:
	if t <= 0.0:
		return 0.0
	if t >= 1.0:
		return 1.0
	return pow(2.0, -10.0 * t) * sin((t * 10.0 - 0.75) * TAU / 3.0) + 1.0


static func _bump(t: float) -> float:
	return sin(clampf(t, 0.0, 1.0) * PI)


# ------------------------------------------------------------------ drawing

func _same(i: int, dr: int, dc: int) -> bool:
	var r := i / n + dr
	var c := i % n + dc
	return r >= 0 and r < n and c >= 0 and c < n and regions[r * n + c] == regions[i]


func _draw() -> void:
	if state.is_empty():
		return
	draw_set_transform(_offset(), 0.0, Vector2(_zoom, _zoom))
	var cs := _cell_size()
	var o := _origin()
	var total := cs * n
	var gap := maxf(3.0, round(cs * 0.08))
	var rad := maxi(4, int(cs * 0.14))
	var ink := Pal.c("ink")

	# single unified board backing card
	var back := StyleBoxFlat.new()
	back.bg_color = Pal.c("board")
	back.set_corner_radius_all(int(cs * 0.28))
	back.corner_detail = 10
	Tokens.shadow(back, 2, Pal.dark())
	draw_style_box(back, Rect2(o - Vector2(gap * 1.6, gap * 1.6), Vector2(total, total) + Vector2(gap * 3.2, gap * 3.2)))

	# unified grid: every cell uses the exact same tile inset and corner radius so all
	# colours sit together on one seamless grid (never split into separate region islands).
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(rad)
	sb.corner_detail = 6
	sb.anti_aliasing_size = 1.0
	for i in n * n:
		var cell := _cell_rect(i)
		var r := Rect2(cell.position + Vector2(gap * 0.5, gap * 0.5), cell.size - Vector2(gap, gap))
		var reg: int = regions[i]
		var col := region_color(reg)
		if found_regions.has(reg):
			col = col.lerp(Color.WHITE, 0.16)
		var press := 0.0
		if _press.has(i):
			var pt := _clock - float(_press[i])
			press = 0.06 * exp(-pt * 12.0) * cos(pt * 24.0)
			if pt > 0.5:
				_press.erase(i)
		if _pop.has(i):
			press = maxf(press, 0.5 * _bump((_clock - float(_pop[i])) / 0.22))
		var shake := 0.0
		if _shake.has(i):
			var st := _clock - float(_shake[i])
			shake = 0.0 if Tokens.reduced_motion else sin(st * 58.0) * cs * 0.07 * exp(-st * 9.0)
			col = col.lerp(Color("#FF8A80"), 0.38 * exp(-st * 4.0))
		var face := Rect2(r.position + Vector2(shake, press * cs * 0.04), r.size)
		sb.bg_color = col
		draw_style_box(sb, face)
		if Tokens.colorblind:
			var tex := region_pattern(reg)
			var inset := Rect2(face.position + Vector2(rad * 0.28, rad * 0.28), face.size - Vector2(rad * 0.56, rad * 0.56))
			draw_texture_rect(tex, inset, false, Color(1, 1, 1, 0.48))
		if _shimmer.has(i):
			var a := _bump((_clock - float(_shimmer[i])) / 0.32)
			if a > 0.0:
				sb.bg_color = Color(1, 1, 0.92, 0.5 * a)
				draw_style_box(sb, face)
			elif _clock - float(_shimmer[i]) > 0.4:
				_shimmer.erase(i)

	# hint ring
	if _hint_idx >= 0 and not _hint_group.is_empty():
		var glow := 0.5 + 0.5 * sin((_clock - _hint_t) * 4.0)
		var hsb := StyleBoxFlat.new()
		hsb.bg_color = Color(1.0, 0.97, 0.85, 0.22 + 0.1 * glow)
		hsb.border_color = Color(Pal.c("gold"), 0.75 + 0.25 * glow)
		hsb.set_border_width_all(maxi(3, int(cs * 0.06)))
		hsb.set_corner_radius_all(int(cs * 0.18))
		for gi in _hint_group:
			if gi != _hint_idx:
				draw_style_box(hsb, _cell_rect(gi).grow(-cs * 0.06))
	if _hint_idx >= 0:
		var hr := _cell_rect(_hint_idx)
		var k := 0.5 + 0.5 * sin((_clock - _hint_t) * 7.0)
		draw_arc(hr.get_center(), cs * (0.44 + 0.04 * k), 0, TAU, 40, Color(Pal.c("gold"), 0.6 + 0.4 * k), maxf(4.0, cs * 0.08), true)

	# shockwave rings
	for e in _shock.duplicate():
		var t := (_clock - float(e[1])) / 0.5
		if t >= 1.0:
			_shock.erase(e)
			continue
		var c := _cell_rect(e[0]).get_center()
		draw_arc(c, cs * (0.3 + 0.9 * t), 0, TAU, 48, Color(1, 1, 1, 0.75 * (1.0 - t)), maxf(2.0, cs * 0.09 * (1.0 - t)), true)

	# cell contents
	for i in n * n:
		var r := _cell_rect(i)
		var center := r.get_center()
		match int(state[i]):
			MARK:
				var t := _clock - float(_xdraw.get(i, -10.0))
				if t < 0.0:
					continue                         # ripple hasn't reached this cell yet
				var p1 := clampf(t / 0.07, 0.0, 1.0)
				var p2 := clampf((t - 0.06) / 0.07, 0.0, 1.0)
				var d := cs * 0.17
				var w := maxf(3.0, cs * 0.1)
				var shadow := Vector2(0, maxf(1.5, cs * 0.025))
				var a1 := center + Vector2(-d, -d)
				var b1 := a1.lerp(center + Vector2(d, d), p1)
				var a2 := center + Vector2(d, -d)
				var b2 := a2.lerp(center + Vector2(-d, d), p2)
				draw_line(a1 + shadow, b1 + shadow, Color(ink, 0.14), w, true)
				draw_line(a1, b1, Color(1, 1, 1, 0.96), w, true)
				if p2 > 0.0:
					draw_line(a2 + shadow, b2 + shadow, Color(ink, 0.14), w, true)
					draw_line(a2, b2, Color(1, 1, 1, 0.96), w, true)
			CAT:
				var s := 0.92
				var lift := 0.0
				if _pop.has(i):
					var pt := (_clock - float(_pop[i])) / 0.6
					s *= _ease_out_elastic(pt)
					lift = _bump(pt / 0.6) * cs * 0.22
					if pt > 1.0:
						_pop.erase(i)
				if _hop.has(i):
					var ht := (_clock - float(_hop[i])) / 0.34
					if ht >= 0.0 and ht <= 1.0:
						lift = maxf(lift, _bump(ht) * cs * 0.12)
					elif ht > 1.0:
						_hop.erase(i)
				# soft contact shadow under the friend, smaller while it is in the air
				var sh := 1.0 - clampf(lift / (cs * 0.3), 0.0, 0.5)
				draw_set_transform(_offset() + (center + Vector2(0, cs * 0.3)) * _zoom, 0.0, Vector2(_zoom, _zoom * 0.32))
				draw_circle(Vector2.ZERO, cs * 0.3 * sh * s, Color(0.3, 0.17, 0.08, 0.22 * sh))
				draw_set_transform(_offset(), 0.0, Vector2(_zoom, _zoom))
				var sz := Vector2(cs, cs) * s
				draw_texture_rect(cat_tex, Rect2(center - sz / 2.0 - Vector2(0, lift), sz), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
