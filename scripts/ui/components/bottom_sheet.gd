class_name BottomSheet
extends Control
## Modal bottom sheet: dims the screen, slides a rounded card up from the bottom (thumb
## zone), closes on backdrop tap or the Android back button. Put content in `body`.
##   var s := BottomSheet.new("Rules")
##   s.body.add_child(...)
##   s.open(host)

signal closed

var body: VBoxContainer
var keep := false          # true: hide on close so the same sheet can be reopened
var _panel: PanelContainer
var _dim: ColorRect


func _init(title := "") -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 40
	_dim = ColorRect.new()
	_dim.color = Color(0.12, 0.08, 0.06, 0.5)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.gui_input.connect(_on_dim_input)
	add_child(_dim)
	_panel = PanelContainer.new()
	var sb := Tokens.box(Pal.c("bg"), Tokens.R_XL, 3, Tokens.S6)
	sb.corner_radius_bottom_left = 0
	sb.corner_radius_bottom_right = 0
	sb.content_margin_bottom = Tokens.S7
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	add_child(_panel)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", Tokens.S4)
	_panel.add_child(body)
	var handle := Control.new()
	handle.custom_minimum_size = Vector2(0, 14)
	handle.draw.connect(func():
		var w := 72.0
		var sb2 := StyleBoxFlat.new()
		sb2.bg_color = Pal.c("neutral")
		sb2.set_corner_radius_all(4)
		handle.draw_style_box(sb2, Rect2(Vector2((handle.size.x - w) / 2.0, 0), Vector2(w, 8))))
	body.add_child(handle)
	if title != "":
		var l := Label.new()
		l.text = title
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", Tokens.font("display", 640))
		l.add_theme_font_size_override("font_size", Tokens.T_TITLE)
		l.add_theme_color_override("font_color", Pal.c("accent"))
		body.add_child(l)


func open(host: Control) -> void:
	if get_parent() == null:
		host.add_child(self)
	visible = true
	await get_tree().process_frame
	var h := _panel.get_combined_minimum_size().y
	_panel.offset_top = -h
	_panel.position.y = size.y
	_dim.modulate.a = 0.0
	create_tween().tween_property(_dim, "modulate:a", 1.0, Tokens.D_BASE)
	Tokens.pop(create_tween().tween_property(_panel, "position:y", size.y - h, Tokens.D_SLOW))


func close() -> void:
	var tw := create_tween().set_parallel()
	tw.tween_property(_dim, "modulate:a", 0.0, Tokens.D_FAST)
	Tokens.move(tw.tween_property(_panel, "position:y", size.y, Tokens.D_BASE))
	tw.chain().tween_callback(_after_close)


func _after_close() -> void:
	closed.emit()
	if keep:
		get_parent().remove_child(self)
	else:
		queue_free()


func _on_dim_input(e: InputEvent) -> void:
	var mb := e as InputEventMouseButton
	if mb and mb.pressed:
		close()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and is_inside_tree() and visible:
		close()


func is_open() -> bool:
	return is_inside_tree() and visible
