class_name SoftProgress
extends Control
## Rounded progress bar with a glossy fill that eases to new values (never linear).
##   var p := SoftProgress.new(Pal.c("pink"))
##   p.set_ratio(0.62)

var ratio := 0.0
var color := Color("#EF8FB0")
var track := Color(0, 0, 0, 0.08)
var _shown := 0.0


func _init(c := Color("#EF8FB0"), height := 18.0) -> void:
	color = c
	custom_minimum_size = Vector2(0, height)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_ratio(r: float, animate := true) -> void:
	ratio = clampf(r, 0.0, 1.0)
	if not animate or not is_inside_tree():
		_shown = ratio
		queue_redraw()
		return
	Tokens.settle(create_tween()).tween_method(_set_shown, _shown, ratio, Tokens.D_SLOW * 1.5)


func _set_shown(v: float) -> void:
	_shown = v
	queue_redraw()


func _draw() -> void:
	var h := size.y
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(int(h / 2.0))
	sb.anti_aliasing_size = 1.2
	sb.bg_color = track
	draw_style_box(sb, Rect2(Vector2.ZERO, size))
	if _shown <= 0.001:
		return
	var w := maxf(h, size.x * _shown)
	sb.bg_color = color
	draw_style_box(sb, Rect2(Vector2.ZERO, Vector2(w, h)))
	sb.bg_color = Color(1, 1, 1, 0.28)
	draw_style_box(sb, Rect2(Vector2(h * 0.3, h * 0.16), Vector2(maxf(0.0, w - h * 0.6), h * 0.3)))
