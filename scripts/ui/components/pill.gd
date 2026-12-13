class_name Pill
extends PanelContainer
## Counter pill: icon + number in tabular figures. Changes count up smoothly and the
## pill bumps (spring) so players notice rewards landing.
##   var p := Pill.new(painter)    # painter: func(c: Control) drawing the icon
##   p.set_value(120)              # animates from the old value

var value := 0
var _label: Label
var _shown := 0.0
var _spring := Spring.new(520.0, 18.0, 1.0)


func _init(icon_painter: Callable, start := 0) -> void:
	value = start
	_shown = start
	var sb := Tokens.box(Pal.c("card"), Tokens.R_PILL, 1, 0)
	sb.content_margin_left = Tokens.S3
	sb.content_margin_right = Tokens.S5
	sb.content_margin_top = Tokens.S1 + 2
	sb.content_margin_bottom = Tokens.S1 + 2
	add_theme_stylebox_override("panel", sb)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", Tokens.S2)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(40, 44)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.draw.connect(icon_painter.bind(icon))
	h.add_child(icon)
	_label = Label.new()
	_label.text = str(start)
	_label.add_theme_font_override("font", Tokens.font("num", 800))
	_label.add_theme_font_size_override("font_size", Tokens.T_LABEL - 2)
	_label.add_theme_color_override("font_color", Pal.c("ink"))
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(_label)
	add_child(h)
	resized.connect(func(): pivot_offset = size / 2.0)
	set_process(false)


func set_value(v: int, animate := true) -> void:
	if v == value:
		return
	var from := _shown
	value = v
	if not animate or not is_inside_tree():
		_shown = v
		_label.text = str(v)
		return
	Tokens.settle(create_tween()).tween_method(_show_number, from, float(v), 0.6)
	bump()


func _show_number(x: float) -> void:
	_shown = x
	_label.text = str(int(round(x)))


func bump() -> void:
	_spring.value = 1.18
	_spring.target = 1.0
	set_process(true)


func _process(delta: float) -> void:
	var s := _spring.step(delta)
	scale = Vector2(s, s)
	if _spring.at_rest():
		scale = Vector2.ONE
		set_process(false)
