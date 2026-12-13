class_name Toast
extends PanelContainer
## Short message that drops in from the top, waits, and floats away.
##   Toast.show_on(root_control, "Daily gift: +1 hint", Pal.c("green"))

static func show_on(host: Control, message: String, accent := Color(), seconds := 2.2) -> Toast:
	var t := Toast.new()
	t._build(message, accent)
	host.add_child(t)
	t._play(host, seconds)
	return t


func _build(message: String, accent: Color) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 50
	var sb := Tokens.box(Pal.c("card"), Tokens.R_PILL, 3, Tokens.S4)
	sb.content_margin_left = Tokens.S6
	sb.content_margin_right = Tokens.S6
	if accent != Color():
		sb.border_width_left = 10
		sb.border_color = accent
	add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = message
	l.add_theme_font_override("font", Tokens.font("display", 600))
	l.add_theme_font_size_override("font_size", Tokens.T_LABEL - 4)
	l.add_theme_color_override("font_color", Pal.c("ink"))
	add_child(l)


func _play(host: Control, seconds: float) -> void:
	reset_size()
	var x := (host.size.x - size.x) / 2.0
	position = Vector2(x, -size.y - 20.0)
	pivot_offset = size / 2.0
	var top := 70.0
	var tw := create_tween()
	Tokens.pop(tw.tween_property(self, "position:y", top, Tokens.D_SLOW))
	tw.tween_interval(seconds)
	var out := tw.chain().set_parallel()
	Tokens.move(out.tween_property(self, "position:y", top - 40.0, Tokens.D_BASE))
	out.tween_property(self, "modulate:a", 0.0, Tokens.D_BASE)
	tw.chain().tween_callback(queue_free)
