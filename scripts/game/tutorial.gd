class_name Tutorial
extends Control
## First-launch interactive tutorial on a hand-made 4×4 puzzle. Mochi teaches one rule at a
## time; a spotlight cuts a hole in a dim overlay around the one cell to touch, a ripple shows
## the gesture, and the step only advances when the player actually does it.
##
##   var t := Tutorial.new(main)      # main must have: board, _begin(), _say()
##   add_child(t); t.start()
##   t.finished.connect(...)          # (skipped: bool)

signal finished(skipped: bool)

## Rows top to bottom. Region 0 is a single cell, so the first friend is forced.
const PUZZLE := {
	"size": 4,
	"regions": [3, 3, 3, 2,
				3, 3, 2, 2,
				0, 3, 2, 2,
				1, 1, 1, 2],
	"solution": [1, 3, 0, 2],
	"difficulty": 0,
}
const COLOR_SEED := 5

var main: Node
var board: Board
var steps: Array = []
var step := -1
var hole := Rect2():
	set(v):
		hole = v
		if _dim:
			(_dim.material as ShaderMaterial).set_shader_parameter("hole", Vector4(v.position.x, v.position.y, v.size.x, v.size.y))
var dim_alpha := 0.0:
	set(v):
		dim_alpha = v
		if _dim:
			(_dim.material as ShaderMaterial).set_shader_parameter("alpha", v)

var _dim: ColorRect
var _card: PanelContainer
var _text: Label
var _count: Label
var _next: Button
var _skip: Button
var _t := 0.0
var _nudge_id := 0
var _ended := false

const SHADER := """
shader_type canvas_item;
uniform vec4 hole = vec4(0.0);
uniform float radius = 26.0;
uniform float alpha = 0.6;
uniform vec2 rect_size = vec2(720.0, 1280.0);
void fragment() {
	vec2 p = UV * rect_size;
	vec2 c = hole.xy + hole.zw * 0.5;
	vec2 q = abs(p - c) - hole.zw * 0.5 + radius;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	float a = (hole.z > 0.0) ? smoothstep(-2.0, 2.0, d) : 1.0;
	COLOR = vec4(0.13, 0.08, 0.06, a * alpha);
}
"""


func _init(app: Node) -> void:
	main = app
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 30
	_dim = ColorRect.new()
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = SHADER
	mat.shader = sh
	_dim.material = mat
	add_child(_dim)
	_build_card()
	resized.connect(func(): mat.set_shader_parameter("rect_size", size))


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", Tokens.box(Pal.c("card"), Tokens.R_XL, 3, Tokens.S5))
	# the card sits over the (dimmed) HUD so it never covers the board
	_card.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_card.offset_left = 24
	_card.offset_right = -24
	_card.offset_top = 44
	add_child(_card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", Tokens.S4)
	var icon := TextureRect.new()
	icon.texture = Characters.icon("cat")
	icon.custom_minimum_size = Vector2(110, 110)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(icon)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", Tokens.S2)
	_count = Label.new()
	_count.add_theme_font_override("font", Tokens.font("display", 700))
	_count.add_theme_font_size_override("font_size", 20)
	_count.add_theme_color_override("font_color", Pal.c("accent"))
	v.add_child(_count)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size.x = 380
	_text.add_theme_font_override("font", Tokens.font("ui", 700))
	_text.add_theme_font_size_override("font_size", 27)
	_text.add_theme_color_override("font_color", Pal.c("ink"))
	v.add_child(_text)
	_next = CandyButton.new("Let's go!", Pal.c("accent"), 84)
	_next.add_theme_font_size_override("font_size", 30)
	_next.pressed.connect(_on_next)
	v.add_child(_next)
	h.add_child(v)
	_card.add_child(h)
	_skip = Button.new()
	_skip.text = "Skip"
	_skip.flat = true
	_skip.add_theme_font_override("font", Tokens.font("display", 640))
	_skip.add_theme_font_size_override("font_size", 26)
	_skip.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	_skip.text = "Skip tutorial"
	_skip.flat = false
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.12, 0.08, 0.06, 0.55 if st != "pressed" else 0.75)
		sb.set_corner_radius_all(40)
		_skip.add_theme_stylebox_override(st, sb)
	_skip.add_theme_color_override("font_hover_color", Color.WHITE)
	_skip.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_skip.offset_left = -130
	_skip.offset_right = 130
	_skip.offset_top = -110
	_skip.offset_bottom = -40
	_skip.pressed.connect(func(): _end(true))
	add_child(_skip)


func start() -> void:
	main._begin(PUZZLE, COLOR_SEED)
	board = main.board
	board.auto_mark = false
	board.drag_enabled = false
	board.cat_placed.connect(_on_placed)
	board.changed.connect(_on_board_changed)
	var name_of := func(region: int) -> String: return HintCoach.color_name(board.region_color(region))
	steps = [
		{"kind": "button", "text": "Hi, I'm Mochi! My friends are hiding on this board. Let's find them together!", "button": "Let's go!"},
		{"kind": "mark", "idx": 0, "text": "Tap a cell once to mark it with ×. Marks are your notes for cells where nobody hides."},
		{"kind": "place", "idx": 8, "text": "This %s area is a single cell, so a friend must be here. Double-tap it!" % name_of.call(0)},
		{"kind": "button", "text": "Nice! Every row, column and colour hides one friend, and friends never touch—not even diagonally. Tap cells to cross them out yourself!", "button": "Got it!"},
		{"kind": "place", "idx": 14, "text": "Now the %s area has only one free cell. Double-tap it!" % name_of.call(1)},
		{"kind": "place", "idx": 7, "text": "Row 2 needs a friend too, and this is its only free cell. Double-tap!"},
		{"kind": "free", "text": "Last one! Find the final friend all by yourself."},
	]
	_goto(0)


func _goto(i: int) -> void:
	step = i
	if step >= steps.size():
		return
	var s: Dictionary = steps[step]
	_count.text = "STEP %d OF %d" % [step + 1, steps.size()]
	_text.text = s["text"]
	_next.visible = s["kind"] == "button"
	if s.has("button"):
		_next.text = s["button"]
	_card.mouse_filter = Control.MOUSE_FILTER_STOP if s["kind"] == "button" else Control.MOUSE_FILTER_IGNORE
	_card.pivot_offset = _card.size / 2.0
	_card.scale = Vector2(0.94, 0.94)
	Tokens.pop(create_tween().tween_property(_card, "scale", Vector2.ONE, Tokens.D_SLOW))
	var tw := create_tween().set_parallel()
	match s["kind"]:
		"mark", "place":
			var r := _cell_rect(s["idx"]).grow(10.0)
			if hole.size == Vector2.ZERO:
				hole = Rect2(r.get_center(), Vector2.ZERO).grow(300.0)
			Tokens.move(tw.tween_property(self, "hole", r, 0.45))
			tw.tween_property(self, "dim_alpha", 0.62, 0.3)
			main._look_companion_at(s["idx"])
		"button":
			tw.tween_property(self, "dim_alpha", 0.5, 0.3)
			hole = Rect2()
		"free":
			tw.tween_property(self, "dim_alpha", 0.0, 0.4)
			hole = Rect2()
	Sfx.play("pop", 1.1, -6.0)


func _cell_rect(idx: int) -> Rect2:
	var cs := board._cell_size() * board._zoom * board.get_global_transform().get_scale().x
	var c := get_global_transform().affine_inverse() * board.cell_center_global(idx)
	return Rect2(c - Vector2(cs, cs) / 2.0, Vector2(cs, cs))


func _on_next() -> void:
	if step >= 0 and steps[step]["kind"] == "button":
		_goto(step + 1)


func _on_board_changed() -> void:
	if step < 0 or step >= steps.size() or _ended:
		return
	var s: Dictionary = steps[step]
	if s["kind"] == "mark" and board.state[s["idx"]] == Board.MARK:
		_goto(step + 1)
	elif s["kind"] == "place" and board.state[s["idx"]] == Board.MARK:
		# probably the first tap of a double-tap; if no second tap follows, nudge
		_nudge_id += 1
		var my := _nudge_id
		await get_tree().create_timer(0.45).timeout
		if my == _nudge_id and step < steps.size() and steps[step] == s and board.state[s["idx"]] == Board.MARK:
			board.state[s["idx"]] = Board.EMPTY
			board.queue_redraw()
			_text.text = "Tap twice, quickly! " + str(s["text"])


func _on_placed(idx: int, correct: bool, _rule: String) -> void:
	if step < 0 or step >= steps.size():
		return
	var s: Dictionary = steps[step]
	if s["kind"] == "place" and idx == s["idx"] and correct:
		_nudge_id += 1
		_goto_after(step + 1, 1.0)
	elif s["kind"] == "free" and correct:
		_end(false)


func _goto_after(i: int, seconds: float) -> void:
	var tw := create_tween()
	tw.tween_property(self, "dim_alpha", 0.0, 0.2)
	await get_tree().create_timer(seconds).timeout
	_goto(i)


func _end(skipped: bool) -> void:
	if _ended:
		return
	_ended = true
	board.drag_enabled = true
	if board.cat_placed.is_connected(_on_placed):
		board.cat_placed.disconnect(_on_placed)
	if board.changed.is_connected(_on_board_changed):
		board.changed.disconnect(_on_board_changed)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.3)
	tw.tween_callback(queue_free)
	finished.emit(skipped)


## Input passes through the spotlight hole (to the board) and is blocked everywhere else.
func _has_point(point: Vector2) -> bool:
	if _ended or step < 0 or step >= steps.size():
		return false
	match steps[step]["kind"]:
		"free":
			return false
		"mark", "place":
			return not hole.has_point(point)
	return true


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


## A tap ripple (or a double ripple) on the target cell shows the gesture.
func _draw() -> void:
	if step < 0 or step >= steps.size() or _ended:
		return
	var s: Dictionary = steps[step]
	if not s["kind"] in ["mark", "place"] or hole.size.x < 10.0:
		return
	var c := hole.get_center()
	var period := 1.4
	var taps := 1 if s["kind"] == "mark" else 2
	for k in taps:
		var t := fposmod(_t - k * 0.22, period) / 0.7
		if t <= 1.0:
			draw_arc(c, 18.0 + t * hole.size.x * 0.42, 0.0, TAU, 40, Color(1, 1, 1, 0.9 * (1.0 - t)), 5.0, true)
	# a finger dot that presses in time with the ripple
	var press := 1.0 - 0.2 * absf(sin(_t * TAU / period * taps))
	draw_circle(c + Vector2(hole.size.x * 0.22, hole.size.y * 0.3), 20.0 * press, Color(1, 1, 1, 0.9))
	draw_circle(c + Vector2(hole.size.x * 0.22, hole.size.y * 0.3), 20.0 * press, Color(Pal.c("accent"), 0.9), false, 4.0, true)


## Test helper: performs the current step's action.
func _debug_do_step() -> void:
	if step < 0 or step >= steps.size():
		return
	var s: Dictionary = steps[step]
	match s["kind"]:
		"button":
			_on_next()
		"mark":
			board._set_cell(s["idx"], Board.MARK)
			board._commit()
		"place":
			board.try_cat(s["idx"])
		"free":
			for r in board.n:
				var i: int = r * board.n + int(board.solution[r])
				if board.state[i] != Board.CAT:
					board.try_cat(i)
					break
