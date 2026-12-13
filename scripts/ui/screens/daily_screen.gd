class_name DailyScreen
extends Control
## Daily challenge: one themed puzzle a day (the same for everyone), a streak of flames,
## a month calendar of solved days, and a treasure chest every 7 days in a row.
## The puzzle grows through the week: gentle 6×6 on Monday, a hard 8×8 at the weekend.

const CHEST_EVERY := 7
const CHEST_COINS := 150

## Indexed by Time weekday (0 = Sunday).
const DAYS := [
	{"day": "Sunday", "theme": "Stargazing", "size": 8, "mood": "Hard", "target": 3.2},
	{"day": "Monday", "theme": "Morning Tea", "size": 6, "mood": "Gentle", "target": 1.3},
	{"day": "Tuesday", "theme": "Garden Walk", "size": 6, "mood": "Gentle", "target": 1.3},
	{"day": "Wednesday", "theme": "Rainy Window", "size": 7, "mood": "Medium", "target": 2.2},
	{"day": "Thursday", "theme": "Cookie Jar", "size": 7, "mood": "Medium", "target": 2.2},
	{"day": "Friday", "theme": "Rooftop Sunset", "size": 7, "mood": "Tricky", "target": 2.7},
	{"day": "Saturday", "theme": "Snow Day", "size": 8, "mood": "Hard", "target": 3.2},
]
const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August",
	"September", "October", "November", "December"]

var main: Node
var streak_card: Control
var streak_l: Label
var best_l: Label
var chest_l: Label
var cal: Control
var month_l: Label
var today_title: Label
var today_sub: Label
var play_btn: CandyButton
var view_year := 0
var view_month := 0          # 1..12
var _t := 0.0
var _stamp_t := -1.0         # >= 0 while today's stamp animates in
var _anim: Array = []        # controls redrawn every frame (flames)


func _init(app: Node) -> void:
	main = app
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


# ================================================================ static helpers (also used by main)

static func today_info() -> Dictionary:
	return DAYS[int(Time.get_date_dict_from_system().weekday)]


static func today() -> String:
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]


static func shift(date: String, days: int) -> String:
	var u := Time.get_unix_time_from_datetime_string(date + "T12:00:00")
	return Time.get_date_string_from_unix_time(u + days * 86400)


## Days in a row, counting back from today (if solved) or yesterday (still alive today).
static func streak(history: Array) -> int:
	var d := today()
	if not history.has(d):
		d = shift(d, -1)
	var n := 0
	while history.has(d):
		n += 1
		d = shift(d, -1)
	return n


static func seed_for(date: String) -> int:
	return int(date.replace("-", ""))


# ================================================================ build

func build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var inset: Vector2 = main._safe_insets()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, Tokens.SCREEN_MARGIN)
	margin.add_theme_constant_override("margin_top", int(maxf(52.0, inset.x + 20.0)))
	margin.add_theme_constant_override("margin_bottom", int(maxf(30.0, inset.y + 14.0)))
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", Tokens.S4)
	margin.add_child(v)
	v.add_child(main._top_bar("Daily", main._go_home, main._pill("coin", str(main.points), main.point_labels)))

	# ---- streak + chest
	var sc: Array = main._card(Tokens.S2)
	streak_card = sc[0]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Tokens.S4)
	var flame := Control.new()
	flame.custom_minimum_size = Vector2(110, 120)
	flame.draw.connect(func(): DailyScreen.draw_flame(flame, Vector2(55, 66), 54.0, _t, main.daily_history.size() > 0 and _streak() > 0, _streak()))
	row.add_child(flame)
	_anim.append(flame)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	streak_l = _lbl("", Tokens.T_TITLE + 4, Pal.c("ink"), "display", 700, HORIZONTAL_ALIGNMENT_LEFT)
	col.add_child(streak_l)
	best_l = _lbl("", Tokens.T_CAPTION + 2, Pal.c("soft"), "ui", 700, HORIZONTAL_ALIGNMENT_LEFT)
	col.add_child(best_l)
	row.add_child(col)
	sc[1].add_child(row)
	var dots := Control.new()
	dots.custom_minimum_size = Vector2(0, 64)
	dots.draw.connect(_draw_chest_track.bind(dots))
	_anim.append(dots)
	sc[1].add_child(dots)
	chest_l = _lbl("", Tokens.T_CAPTION + 1, Pal.c("soft"), "ui", 700)
	sc[1].add_child(chest_l)
	v.add_child(sc[0])

	# ---- calendar
	var cc: Array = main._card(Tokens.S2)
	cc[0].size_flags_vertical = Control.SIZE_EXPAND_FILL
	var head := HBoxContainer.new()
	head.add_child(_month_arrow(-1))
	month_l = _lbl("", Tokens.T_LABEL, Pal.c("ink"), "display", 700)
	month_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(month_l)
	head.add_child(_month_arrow(1))
	cc[1].add_child(head)
	cal = Control.new()
	cal.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cal.custom_minimum_size = Vector2(0, 330)
	cal.draw.connect(_draw_calendar)
	cc[1].add_child(cal)
	v.add_child(cc[0])

	# ---- today's puzzle
	var tc: Array = main._card(Tokens.S2)
	today_title = _lbl("", Tokens.T_LABEL, Pal.c("ink"), "display", 700)
	tc[1].add_child(today_title)
	today_sub = _lbl("", Tokens.T_CAPTION + 2, Pal.c("soft"), "ui", 700)
	tc[1].add_child(today_sub)
	play_btn = CandyButton.new("Play", Pal.c("blue"), 100)
	play_btn.add_theme_font_size_override("font_size", Tokens.T_TITLE)
	play_btn.pressed.connect(func(): main._start_daily())
	tc[1].add_child(play_btn)
	v.add_child(tc[0])


func _lbl(text: String, font_size: int, color: Color, kind: String, weight: int, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", Tokens.font(kind, weight))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


func _month_arrow(dir: int) -> Button:
	var b := CandyButton.new("", Pal.c("neutral").lerp(Pal.c("card"), 0.4), 64)
	b.custom_minimum_size = Vector2(64, 64)
	b.radius = 32
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.tooltip_text = "Previous month" if dir < 0 else "Next month"
	b.accessibility_name = b.tooltip_text
	b.draw.connect(func():
		var c := b.size / 2.0 - Vector2(0, 3)
		b.draw_polyline(PackedVector2Array([c + Vector2(-6 * dir, -11), c + Vector2(6 * dir, 0), c + Vector2(-6 * dir, 11)]), Color.WHITE, 6.0, true))
	b.pressed.connect(_change_month.bind(dir))
	b.set_meta("dir", dir)
	return b


# ================================================================ state

func open() -> void:
	var d := Time.get_date_dict_from_system()
	view_year = int(d.year)
	view_month = int(d.month)
	refresh()


## Call after today's daily is solved: the calendar stamps today's cell.
func stamp_today() -> void:
	_stamp_t = 0.0


func _streak() -> int:
	return DailyScreen.streak(main.daily_history)


func refresh() -> void:
	var st := _streak()
	streak_l.text = ("%d-day streak" % st) if st != 1 else "1-day streak"
	if st == 0:
		streak_l.text = "Start a streak!"
	best_l.text = "Best streak: %d %s" % [main.best_streak, "day" if main.best_streak == 1 else "days"] if main.best_streak > 0 \
		else "Solve today's puzzle to light the first flame"
	var to_chest := CHEST_EVERY - (st % CHEST_EVERY)
	if st > 0 and st % CHEST_EVERY == 0 and main.daily_history.has(DailyScreen.today()):
		chest_l.text = "Treasure chest opened today!  +%d coins, +1 hint" % CHEST_COINS
	else:
		chest_l.text = "%d more %s to the treasure chest  ·  +%d coins, +1 hint" % [to_chest, "day" if to_chest == 1 else "days", CHEST_COINS]
	var info := DailyScreen.today_info()
	today_title.text = "%s's puzzle  ·  %s" % [info["day"], info["theme"]]
	var done: bool = main.daily_history.has(DailyScreen.today())
	if done:
		var secs: float = float(main.daily_times.get(DailyScreen.today(), 0.0))
		today_sub.text = ("Solved in %s  ·  " % main._fmt_time(secs) if secs > 0.0 else "Solved  ·  ") + "next puzzle in " + _clock()
		play_btn.text = "See you tomorrow!"
		play_btn.disabled = true
	else:
		today_sub.text = "%d×%d  ·  %s  ·  the same puzzle for everyone  ·  %s left" % [info["size"], info["size"], info["mood"], _clock()]
		play_btn.text = "Play today's puzzle"
		play_btn.disabled = false
	month_l.text = "%s %d" % [MONTHS[view_month - 1], view_year]
	cal.queue_redraw()
	streak_card.queue_redraw()


func _clock() -> String:
	var t := Time.get_time_dict_from_system()
	var left: int = 86400 - (int(t.hour) * 3600 + int(t.minute) * 60 + int(t.second))
	return "%02d:%02d:%02d" % [left / 3600, (left / 60) % 60, left % 60]


func _change_month(dir: int) -> void:
	var d := Time.get_date_dict_from_system()
	var m := view_year * 12 + (view_month - 1) + dir
	var now := int(d.year) * 12 + int(d.month) - 1
	if m > now or m < now - 24:
		Sfx.play("pop", 0.7, -6.0)
		return
	view_year = m / 12
	view_month = m % 12 + 1
	refresh()


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	if _stamp_t >= 0.0:
		var before := _stamp_t
		_stamp_t += delta
		if before < 0.35 and _stamp_t >= 0.35:
			Sfx.play("star_land", 1.0, -2.0)
			Sfx.vibrate(25)
		if _stamp_t > 1.5:
			_stamp_t = -1.0
	cal.queue_redraw()
	for c in _anim:
		c.queue_redraw()
	if int(_t * 2.0) != int((_t - delta) * 2.0):
		refresh()       # live countdown


# ================================================================ drawing

func _draw_calendar() -> void:
	var sz := cal.size
	var f: Font = Tokens.font("display", 700)
	var fn: Font = Tokens.font("num", 800)
	var cols := 7
	var cw := sz.x / cols
	var head_h := 34.0
	for k in 7:
		var letter: String = ["M", "T", "W", "T", "F", "S", "S"][k]
		var w := f.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		cal.draw_string(f, Vector2(cw * (k + 0.5) - w / 2.0, 22), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Pal.c("soft"))
	var first := "%04d-%02d-01" % [view_year, view_month]
	var first_u := Time.get_unix_time_from_datetime_string(first + "T12:00:00")
	var wd := int(Time.get_datetime_dict_from_unix_time(first_u).weekday)     # 0 = Sunday
	var offset := (wd + 6) % 7                                                 # Monday first
	var days_in := 28
	for dd in [31, 30, 29, 28]:
		var test := "%04d-%02d-%02d" % [view_year, view_month, dd]
		var u := Time.get_unix_time_from_datetime_string(test + "T12:00:00")
		if Time.get_date_string_from_unix_time(u) == test:
			days_in = dd
			break
	var rows := ceili((offset + days_in) / 7.0)
	var rh := minf((sz.y - head_h) / rows, cw)
	var today_s := DailyScreen.today()
	for day in range(1, days_in + 1):
		var i := offset + day - 1
		var c := Vector2(cw * (i % 7 + 0.5), head_h + rh * (i / 7 + 0.5))
		var date := "%04d-%02d-%02d" % [view_year, view_month, day]
		var done: bool = main.daily_history.has(date)
		var is_today := date == today_s
		var future := date > today_s
		var r := minf(cw, rh) * 0.42
		var label := str(day)
		var ink := Pal.c("ink")
		if done:
			var k := 1.0
			if is_today and _stamp_t >= 0.0:
				k = Tokens.ease_out_back(clampf(_stamp_t / 0.4, 0.0, 1.0))
				var ring := clampf((_stamp_t - 0.3) / 0.5, 0.0, 1.0)
				if ring > 0.0 and ring < 1.0:
					cal.draw_arc(c, r * (1.0 + ring * 0.9), 0, TAU, 40, Color(Pal.c("gold"), 1.0 - ring), 5.0, true)
			cal.draw_circle(c + Vector2(0, 4), r * k, Tokens.lip(Pal.c("accent")))
			cal.draw_circle(c, r * k, Pal.c("accent"))
			DailyScreen.draw_flame(cal, c + Vector2(0, r * 0.12), r * 0.6 * k, _t + day, true, 0, true)
			continue
		if is_today:
			var pulse := 0.5 + 0.5 * sin(_t * 4.0)
			cal.draw_circle(c, r, Color(Pal.c("blue"), 0.14))
			cal.draw_arc(c, r + 2.0 * pulse, 0, TAU, 40, Pal.c("blue"), 4.0, true)
			ink = Pal.c("blue").darkened(0.2)
		elif future:
			ink = Color(Pal.c("soft"), 0.45)
		else:
			ink = Pal.c("soft")
		var w := fn.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		cal.draw_string(fn, c + Vector2(-w / 2.0, 9), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, ink)


func _draw_chest_track(c: Control) -> void:
	var st := _streak()
	var lit := st % CHEST_EVERY
	if st > 0 and lit == 0:
		lit = CHEST_EVERY
	var n := CHEST_EVERY
	var chest_w := 84.0
	var gap := (c.size.x - chest_w - 10.0) / n
	var y := c.size.y / 2.0
	for k in n:
		var p := Vector2(gap * (k + 0.5), y)
		if k > 0:
			c.draw_line(Vector2(gap * (k - 0.5) + 16, y), p - Vector2(16, 0), Color(Pal.c("soft"), 0.25), 4.0, true)
		if k < lit:
			DailyScreen.draw_flame(c, p + Vector2(0, 4), 22.0, _t + k * 0.7, true, 0)
		else:
			c.draw_circle(p, 13.0, Color(Pal.c("soft"), 0.18))
	DailyScreen.draw_chest(c, Vector2(c.size.x - chest_w / 2.0, y + 4), 34.0, lit >= n, _t)


## A little animated flame. `stamp` draws it white (on top of a filled calendar circle).
static func draw_flame(ci: CanvasItem, c: Vector2, s: float, t: float, lit: bool, number := 0, stamp := false) -> void:
	var flick := 1.0 + 0.05 * sin(t * 9.0) + 0.03 * sin(t * 13.7)
	var sway := 0.06 * sin(t * 5.3)
	var outer := Color("#FF8A3D") if lit else Color(0.6, 0.55, 0.5, 0.35)
	var mid := Color("#FFC24D") if lit else Color(0.7, 0.65, 0.6, 0.35)
	var inner := Color("#FFF1C4") if lit else Color(0.85, 0.8, 0.75, 0.35)
	if stamp:
		outer = Color(1, 1, 1, 0.95)
		mid = Color(1, 0.93, 0.8, 1.0)
		inner = Color(1, 1, 1, 0.0)
	for layer in [[1.0, outer], [0.68, mid], [0.38, inner]]:
		var k: float = layer[0]
		if (layer[1] as Color).a <= 0.0:
			continue
		var pts := PackedVector2Array()
		for i in 24:
			var a := TAU * i / 24.0
			# teardrop: round bottom, pointed flickering top
			var x := sin(a)
			var y := -cos(a)
			var top := maxf(0.0, -y)
			var px := x * s * 0.62 * k * (1.0 - 0.55 * top * top)
			var py := y * s * 0.6 * k - top * top * s * 0.75 * k * flick
			px += sway * s * top * top
			pts.append(c + Vector2(px, py + s * 0.3))
		ci.draw_colored_polygon(pts, layer[1])
	if number > 0:
		var f: Font = Tokens.font("num", 800)
		var txt := str(number)
		var fs := int(s * 0.62)
		var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		ci.draw_string_outline(f, c + Vector2(-w / 2.0, s * 0.42), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color("#E2602A"))
		ci.draw_string(f, c + Vector2(-w / 2.0, s * 0.42), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


## Treasure chest icon; opens (lid up, glow) when `open`.
static func draw_chest(ci: CanvasItem, c: Vector2, s: float, open: bool, t: float) -> void:
	var wood := Color("#C9874A")
	var band := Color("#FFC24D")
	if open:
		for k in 4:
			ci.draw_circle(c - Vector2(0, s * 0.2), s * (1.3 - k * 0.22), Color(1, 0.85, 0.4, 0.12))
	var body := Rect2(c + Vector2(-s, -s * 0.35), Vector2(s * 2.0, s * 1.05))
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(int(s * 0.22))
	sb.bg_color = wood.darkened(0.2)
	ci.draw_style_box(sb, Rect2(body.position + Vector2(0, 4), body.size))
	sb.bg_color = wood
	ci.draw_style_box(sb, body)
	ci.draw_rect(Rect2(c + Vector2(-s, -s * 0.05), Vector2(s * 2.0, s * 0.16)), band)
	var lid_y := -s * 0.35 - (s * 0.55 if open else 0.0)
	var lid := Rect2(c + Vector2(-s * 1.05, lid_y - s * 0.5), Vector2(s * 2.1, s * 0.55))
	var lsb := StyleBoxFlat.new()
	lsb.corner_radius_top_left = int(s * 0.5)
	lsb.corner_radius_top_right = int(s * 0.5)
	lsb.corner_radius_bottom_left = int(s * 0.12)
	lsb.corner_radius_bottom_right = int(s * 0.12)
	lsb.bg_color = wood.lightened(0.08)
	ci.draw_style_box(lsb, lid)
	ci.draw_rect(Rect2(Vector2(c.x - s * 0.14, lid.position.y), Vector2(s * 0.28, lid.size.y)), band)
	ci.draw_circle(c + Vector2(0, s * 0.03), s * 0.17, band.darkened(0.15))
	if open:
		for k in 3:
			var a := t * 2.0 + k * 2.1
			ci.draw_circle(c + Vector2(cos(a) * s * 0.6, -s * 0.7 + sin(a * 1.3) * s * 0.2), s * 0.09, Color(1, 0.95, 0.7, 0.9))
