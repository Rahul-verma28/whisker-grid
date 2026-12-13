class_name UnlockReveal
extends Control
## Full-screen "new friend" moment:
##   gift box drops in -> shakes harder and harder -> lid pops off with a light burst ->
##   the friend jumps out (3D, celebrating) -> a name card slides up.
## Used by the Friends shop and when a world is finished.
##   var r := UnlockReveal.new("dog", main); main.add_child(r); await r.finished

signal finished

const T_DROP := 0.4
const T_BURST := 1.55
const T_CARD := 2.35
const CARD_H := 330.0

var id: String
var main: Node
var view: CharacterView
var front: Control
var card: PanelContainer
var _t := 0.0
var _burst_done := false
var _card_done := false
var _ticks := [0.62, 0.92, 1.16, 1.36]
var _tick_i := 0
var _closing := false
var _color: Color
var _t_burst := T_BURST
var _t_card := T_CARD


func _init(friend_id: String, app: Node) -> void:
	id = friend_id
	main = app
	_color = Characters.get_info(id)["color"]
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 40
	if Tokens.reduced_motion:
		_ticks = [0.55]
		_t_burst = 0.75
		_t_card = 1.4


func _ready() -> void:
	view = CharacterView.new(id, true, 1.05)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.visible = false
	add_child(view)
	front = Control.new()
	front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	front.draw.connect(_draw_front)
	add_child(front)
	_build_card()
	Sfx.play("pop", 0.8, -4.0)


func _build_card() -> void:
	var info := Characters.get_info(id)
	card = PanelContainer.new()
	card.add_theme_stylebox_override("panel", Tokens.box(Pal.c("card"), Tokens.R_XL, 3, Tokens.S6))
	card.anchor_left = 0.0
	card.anchor_right = 1.0
	card.anchor_top = 1.0
	card.anchor_bottom = 1.0
	card.offset_left = 28
	card.offset_right = -28
	card.offset_top = -40.0 - CARD_H
	card.offset_bottom = -40
	card.visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", Tokens.S2)
	var tag := Label.new()
	tag.text = "NEW FRIEND!"
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_font_override("font", Tokens.font("display", 700))
	tag.add_theme_font_size_override("font_size", Tokens.T_CAPTION)
	tag.add_theme_color_override("font_color", _color.darkened(0.25))
	v.add_child(tag)
	var name := Label.new()
	name.text = "%s the %s" % [info["name"], info["animal"]]
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.add_theme_font_override("font", Tokens.font("display", 700))
	name.add_theme_font_size_override("font_size", Tokens.T_HEADLINE)
	name.add_theme_color_override("font_color", Pal.c("ink"))
	v.add_child(name)
	var line := Label.new()
	line.text = info["line"]
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_font_override("font", Tokens.font("ui", 600))
	line.add_theme_font_size_override("font_size", Tokens.T_BODY)
	line.add_theme_color_override("font_color", Pal.c("soft"))
	v.add_child(line)
	var gap := Control.new()
	gap.custom_minimum_size.y = Tokens.S2
	v.add_child(gap)
	var ok := CandyButton.new("Say hi to %s!" % info["name"], Pal.c("accent"), 96)
	ok.pressed.connect(close)
	v.add_child(ok)
	card.add_child(v)
	add_child(card)


func _process(delta: float) -> void:
	_t += delta
	if _tick_i < _ticks.size() and _t >= _ticks[_tick_i]:
		Sfx.play("pop", 1.0 + 0.12 * _tick_i, -3.0)
		Sfx.vibrate(12 + 6 * _tick_i)
		_tick_i += 1
	if not _burst_done and _t >= _t_burst:
		_burst()
	if not _card_done and _t >= _t_card:
		_show_card()
	queue_redraw()
	front.queue_redraw()


func _box_center() -> Vector2:
	return Vector2(size.x * 0.5, size.y * 0.56)


func _burst() -> void:
	_burst_done = true
	Sfx.play("unlock")
	Sfx.play("shimmer", 1.0, -4.0)
	Sfx.vibrate(60)
	if main and main.has_method("_confetti"):
		main._confetti(get_global_transform() * (_box_center() - Vector2(0, 60)))
	# the friend jumps out of the box: anticipation-free pop with an elastic overshoot
	# it rises out of the open box (the box front is drawn over it) and lands on the rim
	var w := minf(size.x * 0.82, 560.0)
	var h := w * 1.1
	var c := _box_center()
	var end_y := c.y - 115.0 + h * 0.1 - h
	view.size = Vector2(w, h)
	view.position = Vector2(c.x - w / 2.0, end_y + 260.0)
	view.pivot_offset = Vector2(w / 2.0, h * 0.9)
	view.scale = Vector2(0.45, 0.45)
	view.visible = true
	var tw := create_tween().set_parallel()
	Tokens.pop(tw.tween_property(view, "position:y", end_y, 0.5))
	tw.tween_property(view, "scale", Vector2.ONE, 0.75).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	view.play("celebrate")
	get_tree().create_timer(0.15).timeout.connect(func():
		var info := Characters.get_info(id)
		Sfx.play("voice_" + str(info["voice"]), float(info.get("pitch", 1.0)), -2.0))


func _show_card() -> void:
	_card_done = true
	card.visible = true
	card.modulate.a = 0.0
	var h := CARD_H
	card.offset_top = -40 - h + 120
	card.offset_bottom = -40 + 120
	var tw := create_tween().set_parallel()
	tw.tween_property(card, "modulate:a", 1.0, 0.2)
	Tokens.pop(tw.tween_property(card, "offset_top", -40.0 - h, Tokens.D_SLOW))
	Tokens.pop(tw.tween_property(card, "offset_bottom", -40.0, Tokens.D_SLOW))
	Sfx.play("star_land", 1.1, -4.0)
	view.play("wave")


func close() -> void:
	if _closing:
		return
	_closing = true
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func():
		finished.emit()
		queue_free())


func _gui_input(e: InputEvent) -> void:
	# tap anywhere to skip ahead once the friend is out
	if e is InputEventMouseButton and e.pressed and _burst_done and not _card_done:
		_t = _t_card


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var c := _box_center()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.14, 0.09, 0.07, 0.88))
	# soft glow behind the box, then rotating rays after the burst
	var glow := clampf(_t / T_DROP, 0.0, 1.0)
	for k in 6:
		draw_circle(c - Vector2(0, 40), 380.0 - k * 55.0, Color(_color, 0.05 * glow))
	if _burst_done:
		var bt := _t - _t_burst
		var grow := Tokens.ease_out_back(clampf(bt / 0.5, 0.0, 1.0))
		var rays := 14
		for k in rays:
			var a := TAU * k / rays + bt * 0.35
			var a2 := a + TAU / rays * 0.45
			var r := 900.0 * grow
			var pts := PackedVector2Array([c - Vector2(0, 120), c - Vector2(0, 120) + Vector2(cos(a), sin(a)) * r,
				c - Vector2(0, 120) + Vector2(cos(a2), sin(a2)) * r])
			draw_colored_polygon(pts, Color(Pal.c("gold"), 0.16))
		draw_circle(c - Vector2(0, 120), 230.0 * grow, Color(1, 0.96, 0.82, 0.18))


func _draw_front() -> void:
	var c := _box_center()
	# drop in with a bounce, then shake harder and harder before it bursts
	var drop := Tokens.ease_out_bounce(clampf(_t / T_DROP, 0.0, 1.0))
	var y_off := (1.0 - drop) * -700.0
	var shake := 0.0
	var squash := 1.0
	if not _burst_done and _t > T_DROP and not Tokens.reduced_motion:
		var k := clampf((_t - T_DROP) / (_t_burst - T_DROP), 0.0, 1.0)
		shake = sin(_t * (26.0 + 30.0 * k)) * (0.02 + 0.11 * k * k)
		squash = 1.0 - 0.05 * k * absf(sin(_t * 18.0))
	var bw := 300.0
	var bh := 230.0
	var base := c + Vector2(0, y_off + bh * 0.5)
	front.draw_set_transform(base, shake, Vector2(1.0 / squash, squash))
	# contact shadow
	front.draw_set_transform(base + Vector2(0, 6), 0.0, Vector2(1.0, 0.22))
	front.draw_circle(Vector2.ZERO, bw * 0.62, Color(0, 0, 0, 0.25 * drop))
	front.draw_set_transform(base, shake, Vector2(1.0 / squash, squash))
	var body := Rect2(Vector2(-bw / 2.0, -bh), Vector2(bw, bh))
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(26)
	sb.corner_detail = 8
	sb.bg_color = Tokens.lip(_color)
	front.draw_style_box(sb, Rect2(body.position + Vector2(0, 10), body.size))
	sb.bg_color = _color
	front.draw_style_box(sb, body)
	var ribbon := Color("#FFF4DE")
	front.draw_rect(Rect2(Vector2(-24, -bh), Vector2(48, bh)), ribbon)
	front.draw_rect(Rect2(Vector2(-bw / 2.0 + 18, -bh + 14), Vector2(bw - 36, 10)), Color(1, 1, 1, 0.22))
	# lid: on the box until the burst, then it flies off spinning
	var lid_pos := Vector2(0, -bh - 4)
	var lid_rot := 0.0
	var lid_a := 1.0
	if _burst_done:
		var lt := _t - _t_burst
		lid_pos += Vector2(260.0 * lt, -1500.0 * lt + 1700.0 * lt * lt)
		lid_rot = 3.2 * lt
		lid_a = clampf(1.0 - (lt - 0.5) / 0.3, 0.0, 1.0)
	if lid_a > 0.0:
		var xf := Transform2D(shake, Vector2(1.0 / squash, squash), 0.0, base) * Transform2D(lid_rot, lid_pos)
		front.draw_set_transform_matrix(xf)
		var lw := bw + 36.0
		var lh := 74.0
		var lsb := StyleBoxFlat.new()
		lsb.set_corner_radius_all(22)
		lsb.corner_detail = 8
		lsb.bg_color = Color(Tokens.lip(_color), lid_a)
		front.draw_style_box(lsb, Rect2(Vector2(-lw / 2.0, -lh + 8), Vector2(lw, lh)))
		lsb.bg_color = Color(_color.lightened(0.08), lid_a)
		front.draw_style_box(lsb, Rect2(Vector2(-lw / 2.0, -lh), Vector2(lw, lh)))
		front.draw_rect(Rect2(Vector2(-24, -lh), Vector2(48, lh)), Color(ribbon, lid_a))
		# bow
		for s in [-1.0, 1.0]:
			front.draw_set_transform_matrix(xf * Transform2D(0.45 * s, Vector2(1.0, 0.6), 0.0, Vector2(46.0 * s, -lh - 26.0)))
			front.draw_circle(Vector2.ZERO, 48.0, Color(ribbon.darkened(0.06), lid_a))
			front.draw_circle(Vector2(-10.0 * s, 0), 24.0, Color(Tokens.lip(ribbon), lid_a * 0.6))
		front.draw_set_transform_matrix(xf)
		front.draw_circle(Vector2(0, -lh - 22), 24.0, Color(ribbon, lid_a))
	front.draw_set_transform_matrix(Transform2D.IDENTITY)
	# white flash at the burst
	if _burst_done and not Tokens.reduced_motion:
		var f := 1.0 - clampf((_t - _t_burst) / 0.35, 0.0, 1.0)
		if f > 0.0:
			front.draw_rect(Rect2(Vector2.ZERO, size), Color(1, 0.98, 0.9, 0.75 * f * f))
