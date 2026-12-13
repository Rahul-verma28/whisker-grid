class_name Badge
extends Control
## Small corner badge: a count ("3"), a word ("NEW") or a plain notification dot ("").
## Pulses gently while `pulse` is on so it draws the eye without nagging.
##   var b := Badge.new("NEW")
##   button.add_child(b); b.place_top_right()

var text := "":
	set(v):
		text = v
		_fit()
var color := Color("#E5484D")
var pulse := true
var _t := 0.0


func _init(label := "", c := Color("#E5484D")) -> void:
	text = label
	color = c
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 2


func _fit() -> void:
	var w := 26.0
	if text != "":
		w = maxf(40.0, Tokens.font("display", 700).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 22.0)
	size = Vector2(w, 26.0 if text == "" else 40.0)
	pivot_offset = size / 2.0
	queue_redraw()


## Sit over the top-right corner of the parent control.
func place_top_right(inset := 6.0) -> void:
	_fit()
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	position = Vector2(get_parent().size.x - size.x + inset, -inset * 1.6) if get_parent() is Control else position


func _process(delta: float) -> void:
	if not pulse or not visible:
		return
	_t += delta
	var s := 1.0 + 0.07 * maxf(0.0, sin(_t * 4.2)) * (1.0 if fmod(_t, 3.0) < 1.5 else 0.0)
	scale = Vector2(s, s)


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(int(size.y / 2.0))
	sb.set_border_width_all(3)
	sb.border_color = Color.WHITE
	sb.anti_aliasing_size = 1.2
	draw_style_box(sb, r)
	if text != "":
		var f := Tokens.font("display", 700)
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		draw_string_outline(f, Vector2((size.x - w) / 2.0, size.y / 2.0 + 8.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 6, color.darkened(0.55))
		draw_string(f, Vector2((size.x - w) / 2.0, size.y / 2.0 + 8.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
