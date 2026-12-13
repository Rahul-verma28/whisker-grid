class_name CandyButton
extends Button
## Tactile "candy" button: a face sitting on a darker lip, a soft glossy highlight along
## the top, and a press state that sinks into the lip. Press/release run on a spring
## (no linear tweens), with a click sound and a light haptic tick.
##   var b := CandyButton.new("Play", Pal.c("accent"))

var color := Color("#F2882C"):
	set(v):
		color = v
		_restyle()
var radius := Tokens.R_LG:
	set(v):
		radius = v
		_restyle()
var sound := true
var gloss := true

const LIP := 8
const SINK := 6

var _spring := Spring.new(Tokens.SPRING_K, Tokens.SPRING_D, 1.0)


func _init(label := "", c := Color("#F2882C"), height := Tokens.TOUCH_MIN) -> void:
	text = label
	custom_minimum_size = Vector2(Tokens.TOUCH_MIN, maxf(height, Tokens.TOUCH_MIN * 0.75))
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	focus_mode = Control.FOCUS_NONE
	add_theme_font_override("font", Tokens.font("display", 640))
	add_theme_font_size_override("font_size", Tokens.T_LABEL)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		add_theme_color_override(k, Color.WHITE)
	add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.8))
	add_theme_constant_override("outline_size", 0)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button_down.connect(_on_down)
	button_up.connect(_on_up)
	resized.connect(func(): pivot_offset = size / 2.0)
	set_process(false)
	color = c


func _face(c: Color, lip_px: int, sink: int, elevation: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 10
	sb.anti_aliasing_size = 1.2
	sb.border_width_bottom = lip_px
	sb.border_color = Tokens.lip(c)
	sb.content_margin_left = Tokens.S5
	sb.content_margin_right = Tokens.S5
	sb.content_margin_top = Tokens.S3 + sink
	sb.content_margin_bottom = Tokens.S3
	return Tokens.shadow(sb, elevation, Pal.dark())


func _restyle() -> void:
	add_theme_stylebox_override("normal", _face(color, LIP, 0, 1))
	add_theme_stylebox_override("hover", _face(color.lightened(0.05), LIP, 0, 1))
	add_theme_stylebox_override("pressed", _face(color.darkened(0.05), 2, SINK, 0))
	add_theme_stylebox_override("hover_pressed", _face(color.darkened(0.05), 2, SINK, 0))
	add_theme_stylebox_override("disabled", _face(Pal.c("neutral").lerp(Pal.c("bg"), 0.3), 6, 0, 0))
	# a thin outline a lot darker than the face keeps white text readable on every candy colour
	add_theme_color_override("font_outline_color", color.darkened(0.55))
	add_theme_constant_override("outline_size", 7)
	queue_redraw()


## Glossy highlight on the top of the face (like light catching a toy's plastic).
func _draw() -> void:
	if not gloss or disabled or button_pressed or size.y < 40:
		return
	var inset := maxf(radius * 0.45, 10.0)
	var h := clampf(size.y * 0.1, 6.0, 12.0)
	var r := Rect2(Vector2(inset, 7), Vector2(size.x - inset * 2.0, h))
	if r.size.x <= 0:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.16)
	sb.set_corner_radius_all(int(h / 2.0))
	sb.anti_aliasing_size = 1.5
	draw_style_box(sb, r)


func _on_down() -> void:
	if sound:
		Sfx.play("click", randf_range(0.95, 1.06), -3.0)
	Sfx.vibrate(8)
	_spring.target = Tokens.PRESS_SCALE
	set_process(true)
	queue_redraw()


func _on_up() -> void:
	_spring.target = 1.0
	_spring.kick(2.2)          # a little overshoot on release feels springy
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	var s := _spring.step(delta)
	scale = Vector2(s, s)
	if _spring.at_rest():
		scale = Vector2.ONE * _spring.target
		set_process(false)
