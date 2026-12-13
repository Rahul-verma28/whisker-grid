class_name LevelMap
extends Control
## The level map: a winding path through five themed worlds (bottom to top), with momentum
## scrolling, rubber-band edges and auto-centring on the current level.
##
##   var map := LevelMap.new()
##   map.refresh(level, stars, owned, selected)
##   map.center_on(level)
##   map.level_pressed.connect(...)        # unlocked level tapped
##
## Everything is drawn procedurally and only the visible slice is drawn each frame.

signal level_pressed(lv: int)
signal locked_pressed(lv: int)

const LEVELS := 100
const STEP := 136.0
const GAP_WORLD := 300.0
const BOTTOM_PAD := 250.0
const TOP_PAD := 520.0
const NODE_R := 42.0
const AMP := 0.26          # path swing, as a fraction of the width

var level := 1
var stars := {}
var owned: Array = ["cat"]
var selected := "cat"
var top_inset := 150.0     # space taken by the floating top bar

var scroll := 0.0
var _vel := 0.0
var _down := false
var _dragging := false
var _down_pos := Vector2.ZERO
var _last_t := 0.0
var _clock := 0.0
var _tween: Tween
var _shake := {}           # lv -> start time
var _press_lv := -1
var _font: Font
var _num_font: Font
var _height := 0.0


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = Tokens.font("display", 700)
	_num_font = Tokens.font("num", 800)


func _ready() -> void:
	resized.connect(_on_resized)
	_on_resized()


func _on_resized() -> void:
	_height = BOTTOM_PAD + Worlds.LIST.size() * (Worlds.SIZE - 1) * STEP + (Worlds.LIST.size() - 1) * GAP_WORLD + TOP_PAD
	scroll = clampf(scroll, _min_scroll(), _max_scroll())
	queue_redraw()


func refresh(lv: int, st: Dictionary, own: Array, sel: String) -> void:
	level = lv
	stars = st
	owned = own
	selected = sel
	queue_redraw()


# ------------------------------------------------------------------ layout

func _min_scroll() -> float:
	return -top_inset * 0.3


func _max_scroll() -> float:
	return maxf(0.0, _height - size.y)


func node_pos(lv: int) -> Vector2:
	var w := (lv - 1) / Worlds.SIZE
	var k := (lv - 1) % Worlds.SIZE
	var from_bottom := BOTTOM_PAD + w * ((Worlds.SIZE - 1) * STEP + GAP_WORLD) + k * STEP
	return Vector2(_path_x(_phase_at(lv - 1.0)), _height - from_bottom)


func _phase_at(f: float) -> float:
	return f * 0.62 + 0.5


func _path_x(phase: float) -> float:
	return size.x / 2.0 + size.x * AMP * sin(phase)


func _banner_y(world: int) -> float:
	return node_pos(Worlds.first_level(world)).y + (130.0 if world == 0 else GAP_WORLD / 2.0)


func _band(world: int) -> Vector2:   # (top, bottom) in content space
	var bottom := _height if world == 0 else _banner_y(world)
	var top := 0.0 if world == Worlds.LIST.size() - 1 else _banner_y(world + 1)
	return Vector2(top, bottom)


func center_on(lv: int, animate := true) -> void:
	var target := clampf(node_pos(clampi(lv, 1, LEVELS)).y - size.y * 0.58, _min_scroll(), _max_scroll())
	_vel = 0.0
	if _tween:
		_tween.kill()
	if not animate or not is_inside_tree():
		scroll = target
		queue_redraw()
		return
	_tween = create_tween()
	Tokens.move(_tween.tween_property(self, "scroll", target, 0.6))


# ------------------------------------------------------------------ input

func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb:
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and mb.pressed:
			_vel += (-1400.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1400.0)
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_down = true
			_dragging = false
			_down_pos = mb.position
			_last_t = _now()
			_vel = 0.0
			if _tween:
				_tween.kill()
			_press_lv = _hit(mb.position)
		else:
			_down = false
			if not _dragging:
				_tap(mb.position)
			_press_lv = -1
		accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm and _down:
		if not _dragging and mm.position.distance_to(_down_pos) > 12.0:
			_dragging = true
			_press_lv = -1
		if _dragging:
			var dy := mm.relative.y
			if scroll < _min_scroll() or scroll > _max_scroll():
				dy *= 0.4                                   # rubber band resistance
			scroll -= dy
			var t := _now()
			var dt := maxf(t - _last_t, 0.001)
			_vel = lerpf(_vel, -mm.relative.y / dt, 0.35)
			_last_t = t
			queue_redraw()
		accept_event()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _tap(p: Vector2) -> void:
	if _jump_visible() and p.distance_to(_jump_center()) < 50.0:
		Sfx.play("click")
		center_on(level)
		return
	var lv := _hit(p)
	if lv < 0:
		return
	if lv <= level:
		Sfx.vibrate(10)
		level_pressed.emit(lv)
	else:
		_shake[lv] = _clock
		Sfx.play("wrong", 1.3, -6.0)
		locked_pressed.emit(lv)


func _hit(p: Vector2) -> int:
	var c := p + Vector2(0, scroll)
	var first := maxi(1, _level_near(c.y) - 3)
	for lv in range(first, mini(LEVELS, first + 7) + 1):
		var r := NODE_R * (1.35 if Worlds.is_world_end(lv) else 1.15)
		if node_pos(lv).distance_to(c) < r + 10.0:
			return lv
	return -1


func _level_near(content_y: float) -> int:
	var best := 1
	var best_d := INF
	for w in Worlds.LIST.size():
		for lv in [Worlds.first_level(w), Worlds.last_level(w)]:
			var d := absf(node_pos(lv).y - content_y)
			if d < best_d:
				best_d = d
				best = lv
	# refine inside the world
	var w0 := (best - 1) / Worlds.SIZE
	for lv in range(Worlds.first_level(w0), Worlds.last_level(w0) + 1):
		var d := absf(node_pos(lv).y - content_y)
		if d < best_d:
			best_d = d
			best = lv
	return best


# ------------------------------------------------------------------ animation

func _process(delta: float) -> void:
	_clock += delta
	if not _down:
		if absf(_vel) > 1.0:
			scroll += _vel * delta
			_vel *= exp(-delta * 3.2)
		else:
			_vel = 0.0
		# rubber band back inside the edges
		if scroll < _min_scroll():
			scroll = lerpf(scroll, _min_scroll(), 1.0 - exp(-delta * 12.0))
			_vel *= 0.5
		elif scroll > _max_scroll():
			scroll = lerpf(scroll, _max_scroll(), 1.0 - exp(-delta * 12.0))
			_vel *= 0.5
	if is_visible_in_tree():
		queue_redraw()


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if size.x <= 0.0:
		return
	var top := scroll - 120.0
	var bottom := scroll + size.y + 120.0
	draw_set_transform(Vector2(0, -scroll))
	for w in Worlds.LIST.size():
		var band := _band(w)
		if band.y < top or band.x > bottom:
			continue
		_draw_world_back(w, band, top, bottom)
	_draw_path(top, bottom)
	for w in Worlds.LIST.size():
		var by := _banner_y(w)
		if by > top - 100 and by < bottom + 100:
			_draw_banner(w, by)
	var sky_end := node_pos(LEVELS).y - 200.0
	if sky_end > top:
		_draw_coming_soon(sky_end)
	var low := maxi(1, _level_near(bottom) - 2)
	var high := mini(LEVELS, _level_near(top) + 2)
	for lv in range(low, high + 1):
		_draw_node(lv)
	var cur := clampi(level, 1, LEVELS)
	if cur >= low and cur <= high:
		var r := NODE_R * (1.25 if Worlds.is_world_end(cur) else 1.0) * 1.12
		_draw_companion(node_pos(cur) + Vector2(0, -r * 0.55))
	draw_set_transform(Vector2.ZERO)
	_draw_top_fade()
	if _jump_visible():
		_draw_jump()


func _draw_world_back(w: int, band: Vector2, top: float, bottom: float) -> void:
	var sky := Worlds.color(w, "sky")
	var ground := Worlds.color(w, "ground")
	if Pal.dark() and w < 4:
		sky = sky.darkened(0.55)
		ground = ground.darkened(0.55)
	var y0 := maxf(band.x, top)
	var y1 := minf(band.y, bottom)
	# vertical gradient: ground at the bottom of the band, sky at the top
	_vgrad(y0, y1, sky.lerp(ground, inverse_lerp(band.x, band.y, y0)), sky.lerp(ground, inverse_lerp(band.x, band.y, y1)))
	# soft blend into the world below
	if w > 0:
		var below := Worlds.color(w - 1, "sky")
		if Pal.dark() and w - 1 < 4:
			below = below.darkened(0.55)
		_vgrad(band.y - 140.0, band.y + 140.0, Color(ground, 0.0), Color(below, 0.0), Color(ground.lerp(below, 0.5), 1.0))
	# motifs, placed away from the path with a stable random layout
	var rng := RandomNumberGenerator.new()
	var motif: String = Worlds.LIST[w]["motif"]
	var count := int((band.y - band.x) / 150.0)
	for j in count:
		rng.seed = w * 7919 + j * 104729
		var y := band.x + (j + 0.5) * (band.y - band.x) / count + rng.randf_range(-30.0, 30.0)
		if y < top - 80.0 or y > bottom + 80.0:
			continue
		var px := _path_x(_phase_for_y(y))
		var left := px > size.x / 2.0
		var x := rng.randf_range(46.0, maxf(60.0, px - 120.0)) if left else rng.randf_range(minf(size.x - 60.0, px + 120.0), size.x - 46.0)
		_draw_motif(motif, Vector2(x, y), rng.randf_range(0.8, 1.25), rng, w)


## Smooth vertical gradient (per-vertex colours, no banding). With `mid`, a 3-stop blend.
func _vgrad(y0: float, y1: float, c0: Color, c1: Color, mid := Color(0, 0, 0, -1)) -> void:
	if mid.a < 0.0:
		draw_polygon(PackedVector2Array([Vector2(0, y0), Vector2(size.x, y0), Vector2(size.x, y1), Vector2(0, y1)]),
			PackedColorArray([c0, c0, c1, c1]))
		return
	var ym := (y0 + y1) / 2.0
	var a := Color(mid, 0.0)
	draw_polygon(PackedVector2Array([Vector2(0, y0), Vector2(size.x, y0), Vector2(size.x, ym), Vector2(0, ym)]),
		PackedColorArray([a, a, mid, mid]))
	draw_polygon(PackedVector2Array([Vector2(0, ym), Vector2(size.x, ym), Vector2(size.x, y1), Vector2(0, y1)]),
		PackedColorArray([mid, mid, a, a]))


func _phase_for_y(content_y: float) -> float:
	# inverse of node_pos along y, including the world gaps
	var from_bottom := _height - content_y - BOTTOM_PAD
	var world_span := (Worlds.SIZE - 1) * STEP + GAP_WORLD
	var w := clampi(int(floor(from_bottom / world_span)), 0, Worlds.LIST.size() - 1)
	var inside := from_bottom - w * world_span
	var f: float
	if inside <= (Worlds.SIZE - 1) * STEP:
		f = w * Worlds.SIZE + inside / STEP
	else:     # in the gap between worlds: blend from the last node to the next world's first
		f = w * Worlds.SIZE + (Worlds.SIZE - 1) + (inside - (Worlds.SIZE - 1) * STEP) / GAP_WORLD
	return _phase_at(f)


func _draw_path(top: float, bottom: float) -> void:
	var y0 := maxf(top, node_pos(LEVELS).y)
	var y1 := minf(bottom, node_pos(1).y)
	if y1 <= y0:
		return
	var done := PackedVector2Array()
	var todo := PackedVector2Array()
	var cur_y := node_pos(clampi(level, 1, LEVELS)).y
	var y := y1
	while y >= y0 - 1.0:
		var p := Vector2(_path_x(_phase_for_y(y)), y)
		if y >= cur_y:
			done.append(p)
		else:
			if todo.is_empty() and not done.is_empty():
				todo.append(done[done.size() - 1])
			todo.append(p)
		y -= 14.0
	var w := Worlds.index_for(level)
	var path_col := Worlds.color(w, "path")
	if done.size() > 1:
		draw_polyline(done, Color(0, 0, 0, 0.12), 40.0, true)
		draw_polyline(done, path_col, 30.0, true)
		draw_polyline(done, Color(Worlds.color(w, "accent"), 0.25), 8.0, true)
	if todo.size() > 1:
		draw_polyline(todo, Color(0, 0, 0, 0.06), 34.0, true)
		# dotted stepping stones for the road ahead
		for i in range(0, todo.size(), 2):
			draw_circle(todo[i], 9.0, Color(1, 1, 1, 0.55))


func _draw_node(lv: int) -> void:
	var p := node_pos(lv)
	var w := (lv - 1) / Worlds.SIZE
	var accent := Worlds.color(w, "accent")
	var done := lv < level
	var cur := lv == level
	var locked := lv > level
	var r := NODE_R
	var end := Worlds.is_world_end(lv)
	if end:
		r *= 1.25
	var k := 1.0
	if cur:
		k = 1.12 + 0.05 * sin(_clock * 4.0)
		# halo
		var h := fposmod(_clock * 0.8, 1.0)
		draw_circle(p, r * (1.2 + h * 0.6), Color(accent, 0.35 * (1.0 - h)))
	if lv == _press_lv:
		k *= 0.92
	if _shake.has(lv):
		var t := _clock - float(_shake[lv])
		p.x += sin(t * 50.0) * 7.0 * exp(-t * 8.0)
		if t > 0.5:
			_shake.erase(lv)
	var rr := r * k
	var face := accent if (done or cur) else Color("#D8CFC6")
	if locked and Pal.dark():
		face = Color("#55597E")
	var sb := StyleBoxFlat.new()
	sb.anti_aliasing_size = 1.2
	sb.corner_detail = 12
	sb.set_corner_radius_all(int(rr * (0.42 if end else 1.0)))
	sb.bg_color = Tokens.lip(face)
	draw_style_box(sb, Rect2(p - Vector2(rr, rr) + Vector2(0, 7), Vector2(rr, rr) * 2.0))
	sb.bg_color = face
	draw_style_box(sb, Rect2(p - Vector2(rr, rr), Vector2(rr, rr) * 2.0))
	draw_circle(p + Vector2(-rr * 0.32, -rr * 0.42), rr * 0.24, Color(1, 1, 1, 0.28))
	if end:
		_draw_gift(lv, p, rr, locked)
	else:
		var txt := str(lv)
		var fs := 34 if lv < 100 else 28
		var tw := _num_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var col := Color.WHITE if not locked else Color(0.35, 0.3, 0.28, 0.55)
		if locked and Pal.dark():
			col = Color(1, 1, 1, 0.45)
		if not locked:
			draw_string_outline(_num_font, p + Vector2(-tw / 2.0, fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 7, sb.bg_color.darkened(0.55))
		draw_string(_num_font, p + Vector2(-tw / 2.0, fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	# stars earned, in a little arc under the node
	var got := int(stars.get(str(lv), 0))
	if done or got > 0:
		for s in 3:
			var a := deg_to_rad(90.0 + (1 - s) * 28.0)
			var sp := p + Vector2(cos(a), sin(a)) * (rr + 16.0)
			_star(sp, 14.0 if s == 1 else 12.0, Color("#F5B82E") if s < got else Color(1, 1, 1, 0.8))


func _draw_gift(lv: int, p: Vector2, r: float, locked: bool) -> void:
	var w := (lv - 1) / Worlds.SIZE
	var friend: String = Worlds.LIST[w]["friend"]
	if friend != "" and (not owned.has(friend) or lv < level):
		# the world's friend waits here as a silhouette; in colour once it has joined you
		var have := owned.has(friend)
		var tex := Characters.icon(friend)
		var s := Vector2(r, r) * 1.7
		var tint := Color.WHITE if have else Color(0.2, 0.15, 0.25, 0.75)
		draw_texture_rect(tex, Rect2(p - s / 2.0, s), false, tint)
		if not have:
			var qw := _font.get_string_size("?", HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
			draw_string(_font, p + Vector2(-qw / 2.0, 14), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 40, Color(1, 1, 1, 0.9))
		return
	# coin chest
	var box := Rect2(p + Vector2(-r * 0.55, -r * 0.2), Vector2(r * 1.1, r * 0.75))
	var lid := Rect2(p + Vector2(-r * 0.62, -r * 0.5), Vector2(r * 1.24, r * 0.36))
	var wood := Color("#C98A4B") if not locked else Color("#A79C92")
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(8)
	sb.bg_color = wood
	draw_style_box(sb, box)
	sb.bg_color = wood.lightened(0.15)
	sb.set_corner_radius_all(12)
	draw_style_box(sb, lid)
	draw_rect(Rect2(p + Vector2(-r * 0.1, -r * 0.5), Vector2(r * 0.2, r * 1.05)), Color("#F5B82E") if not locked else Color("#CFC6BD"))
	draw_circle(p + Vector2(0, -r * 0.1), r * 0.12, Color("#FFE08A") if not locked else Color("#E6DED6"))


func _draw_companion(foot: Vector2) -> void:
	var tex := Characters.icon(selected)
	var hop := absf(sin(_clock * 3.2)) * 14.0
	var squash := 1.0 + 0.08 * maxf(0.0, 1.0 - hop / 4.0)      # lands with a little squash
	var s := Vector2(118 * squash, 118 / squash)
	draw_set_transform(Vector2(foot.x, foot.y - scroll), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, 34.0 - hop * 0.6, Color(0, 0, 0, 0.18))
	draw_set_transform(Vector2(0, -scroll))
	draw_texture_rect(tex, Rect2(foot - Vector2(s.x / 2.0, s.y - 6.0 + hop), s), false)


func _draw_banner(w: int, y: float) -> void:
	var info: Dictionary = Worlds.LIST[w]
	var accent := Color(info["accent"])
	var unlocked := level >= Worlds.first_level(w)
	var title := "World %d" % (w + 1)
	var name_txt: String = info["name"]
	var sub := name_txt if unlocked else "Reach level %d" % Worlds.first_level(w)
	var fs := 38
	var tw := maxf(_font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, 160.0)
	var rect := Rect2(Vector2(size.x / 2.0 - tw / 2.0 - 44.0, y - 52.0), Vector2(tw + 88.0, 104.0))
	var col := accent if unlocked else Color("#B9ADA3")
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(30)
	sb.anti_aliasing_size = 1.2
	sb.bg_color = Tokens.lip(col)
	draw_style_box(sb, Rect2(rect.position + Vector2(0, 8), rect.size))
	sb.bg_color = col
	draw_style_box(sb, rect)
	# ribbon tails
	for side in [-1, 1]:
		var cx: float = size.x / 2.0 + side * (rect.size.x / 2.0 + 4.0)
		var pts := PackedVector2Array([Vector2(cx, y - 26), Vector2(cx + side * 46, y - 20), Vector2(cx + side * 30, y + 6), Vector2(cx + side * 46, y + 30), Vector2(cx, y + 26)])
		draw_colored_polygon(pts, Tokens.lip(col))
	var t1 := _font.get_string_size(title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var ink := col.darkened(0.55)
	draw_string_outline(_font, Vector2(size.x / 2.0 - t1 / 2.0, y - 14), title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 6, ink)
	draw_string(_font, Vector2(size.x / 2.0 - t1 / 2.0, y - 14), title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
	var t2 := _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(_font, Vector2(size.x / 2.0 - t2 / 2.0, y + 30), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, ink)
	draw_string(_font, Vector2(size.x / 2.0 - t2 / 2.0, y + 30), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _draw_coming_soon(y: float) -> void:
	var txt := "More worlds coming soon!"
	var fs := 30
	var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	for i in 5:
		draw_circle(Vector2(size.x / 2.0 + (i - 2) * 70.0, y - 120.0 + absf(i - 2) * 10.0), 56.0 - absf(i - 2) * 6.0, Color(1, 1, 1, 0.16))
	draw_string(_font, Vector2(size.x / 2.0 - tw / 2.0, y - 110.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.85))


func _draw_top_fade() -> void:
	var c := Pal.c("bg")
	_vgrad(0.0, top_inset * 0.75, Color(c, 0.97), Color(c, 0.7))
	_vgrad(top_inset * 0.75, top_inset * 1.25, Color(c, 0.7), Color(c, 0.0))


func _jump_visible() -> bool:
	var y := node_pos(clampi(level, 1, LEVELS)).y - scroll
	return y < top_inset - 20.0 or y > size.y + 20.0


func _jump_center() -> Vector2:
	return Vector2(size.x - 70.0, size.y - 90.0)


func _draw_jump() -> void:
	var c := _jump_center()
	var accent := Worlds.color(Worlds.index_for(level), "accent")
	draw_circle(c + Vector2(0, 6), 46.0, Tokens.lip(accent))
	draw_circle(c, 46.0, accent)
	var tex := Characters.icon(selected)
	draw_texture_rect(tex, Rect2(c - Vector2(34, 36), Vector2(68, 68)), false)
	var up := node_pos(clampi(level, 1, LEVELS)).y - scroll < top_inset
	var tip := c + Vector2(0, -62 if up else 62)
	var d := Vector2(0, -1 if up else 1)
	draw_colored_polygon(PackedVector2Array([tip, tip - d * 16 + Vector2(-14, 0), tip - d * 16 + Vector2(14, 0)]), accent)


func _star(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + i * PI / 5.0
		pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.48))
	draw_colored_polygon(pts, Color(0, 0, 0, 0.12) if col.a < 0.9 else col.darkened(0.12))
	var inner := PackedVector2Array()
	for p in pts:
		inner.append(c + (p - c) * 0.86 + Vector2(0, -1))
	draw_colored_polygon(inner, col)


# ------------------------------------------------------------------ world motifs

func _draw_motif(kind: String, p: Vector2, s: float, rng: RandomNumberGenerator, w: int) -> void:
	var a := 0.55 if not Pal.dark() or w == 4 else 0.35
	match kind:
		"kitchen":
			match rng.randi() % 3:
				0:   # teacup with steam
					var cup := Color("#FFFFFF", a + 0.2)
					draw_rect(Rect2(p + Vector2(-26, -14) * s, Vector2(52, 34) * s), cup)
					draw_circle(p + Vector2(0, 20) * s, 26.0 * s, cup)
					draw_arc(p + Vector2(30, 4) * s, 12.0 * s, -PI / 2, PI / 2, 12, cup, 6.0 * s, true)
					draw_rect(Rect2(p + Vector2(-26, -2) * s, Vector2(52, 8) * s), Color("#F29B70", a))
					for k in 2:
						var x := (k * 16 - 8) * s
						draw_polyline(PackedVector2Array([p + Vector2(x, -22 * s), p + Vector2(x + 6 * s, -34 * s), p + Vector2(x, -46 * s)]), Color(1, 1, 1, a), 4.0 * s, true)
				1:   # cookie
					draw_circle(p, 28.0 * s, Color("#E4A866", a + 0.15))
					for k in 5:
						draw_circle(p + Vector2(cos(k * 1.9), sin(k * 1.9)) * 14.0 * s, 4.5 * s, Color("#7A4A2A", a))
				_:   # checked napkin
					for yy in 3:
						for xx in 3:
							if (xx + yy) % 2 == 0:
								draw_rect(Rect2(p + Vector2(xx * 18 - 27, yy * 18 - 27) * s, Vector2(18, 18) * s), Color("#F07F7F", a * 0.8))
		"garden":
			if rng.randi() % 2 == 0:   # flower
				var petal := Color.from_hsv(rng.randf_range(0.0, 1.0), 0.35, 1.0, a + 0.2)
				draw_line(p, p + Vector2(0, 46) * s, Color("#6FAE5A", a + 0.1), 5.0 * s)
				for k in 5:
					draw_circle(p + Vector2(cos(k * TAU / 5), sin(k * TAU / 5)) * 15.0 * s, 11.0 * s, petal)
				draw_circle(p, 9.0 * s, Color("#FFD45C", a + 0.3))
			else:                       # bush
				for k in 3:
					draw_circle(p + Vector2((k - 1) * 24, -absf(k - 1) * -6) * s, (26.0 - absf(k - 1) * 4.0) * s, Color("#8CC56E", a))
		"rooftops":
			var hw := rng.randf_range(60.0, 90.0) * s
			var hh := rng.randf_range(60.0, 100.0) * s
			var wall := Color("#C78BA2", a + 0.1)
			draw_rect(Rect2(p + Vector2(-hw / 2, -hh / 2), Vector2(hw, hh)), wall)
			draw_colored_polygon(PackedVector2Array([p + Vector2(-hw / 2 - 8, -hh / 2), p + Vector2(hw / 2 + 8, -hh / 2), p + Vector2(0, -hh / 2 - hw * 0.5)]), Color("#A86A86", a + 0.1))
			draw_rect(Rect2(p + Vector2(hw * 0.18, -hh / 2 - hw * 0.42), Vector2(12, 26) * s), Color("#A86A86", a + 0.1))
			for k in 2:
				draw_rect(Rect2(p + Vector2(-hw / 2 + 12 * s + k * (hw - 40 * s), -hh / 4), Vector2(16, 18) * s), Color("#FFE08A", 0.85))
		"snow":
			if rng.randi() % 2 == 0:    # pine tree with snow
				for k in 3:
					var ww := (52.0 - k * 12.0) * s
					var yy := p.y - k * 24.0 * s
					draw_colored_polygon(PackedVector2Array([Vector2(p.x - ww, yy + 10 * s), Vector2(p.x + ww, yy + 10 * s), Vector2(p.x, yy - 34 * s)]), Color("#7FA8C9", a + 0.15))
					draw_colored_polygon(PackedVector2Array([Vector2(p.x - ww * 0.35, yy - 18 * s), Vector2(p.x + ww * 0.35, yy - 18 * s), Vector2(p.x, yy - 34 * s)]), Color(1, 1, 1, 0.9))
			else:                       # snowflake
				for k in 3:
					var d := Vector2(cos(k * PI / 3), sin(k * PI / 3)) * 18.0 * s
					draw_line(p - d, p + d, Color(1, 1, 1, a + 0.3), 4.0 * s, true)
			for k in 4:
				draw_circle(p + Vector2(rng.randf_range(-70, 70), rng.randf_range(-60, 60)), rng.randf_range(2.5, 5.0), Color(1, 1, 1, 0.8))
		"stars":
			var tw := 0.5 + 0.5 * sin(_clock * 2.0 + p.x)
			if rng.randi() % 4 == 0:     # crescent moon
				draw_circle(p, 30.0 * s, Color("#FFE9A8", 0.9))
				draw_circle(p + Vector2(12, -8) * s, 27.0 * s, Color(Worlds.color(4, "sky")))
			else:
				var r := rng.randf_range(8.0, 16.0) * s
				var col := Color(1, 0.95, 0.7, 0.4 + 0.5 * tw)
				draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r * 0.25, -r * 0.25), p + Vector2(r, 0), p + Vector2(r * 0.25, r * 0.25),
					p + Vector2(0, r), p + Vector2(-r * 0.25, r * 0.25), p + Vector2(-r, 0), p + Vector2(-r * 0.25, -r * 0.25)]), col)
			for k in 5:
				draw_circle(p + Vector2(rng.randf_range(-80, 80), rng.randf_range(-70, 70)), 2.0, Color(1, 1, 1, 0.5 + 0.4 * tw))
