class_name FriendsScreen
extends Control
## The Friends collection, built like a toy shelf you're proud of:
##   - the focused friend as a 3D figurine on a pedestal (drag to spin, tap to play with it)
##   - a name card: name, personality, favourite thing, how to get them
##   - a wooden shelf with every friend; locked ones are dark silhouettes with a "?"
##   - one clear action in the thumb zone (Play with / Unlock / coins needed)
## Unlocking plays UnlockReveal (box shake -> lid pops -> friend jumps out -> name card).

var main: Node
var focus_id := "cat"

var hero_box: Control
var hero: CharacterView
var hero_over: Control
var name_l: Label
var animal_l: Label
var line_l: Label
var fav_l: Label
var status_l: Label
var action_btn: CandyButton
var ad_btn: Button
var shelf: Control
var slots := {}              # id -> Button

var _down := false
var _dragged := false
var _from := Vector2.ZERO
var _t := 0.0
var _locked_shake := 0.0


func _init(app: Node) -> void:
	main = app
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false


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
	v.add_theme_constant_override("separation", Tokens.S3)
	margin.add_child(v)
	v.add_child(main._top_bar("Friends", main._go_home, main._pill("coin", str(main.points), main.point_labels)))

	# ---- hero figurine
	hero_box = Control.new()
	hero_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_box.custom_minimum_size = Vector2(0, 340)
	hero_box.resized.connect(func(): hero_box.queue_redraw.call_deferred())
	hero_box.draw.connect(_draw_pedestal)
	hero_box.gui_input.connect(_on_hero_input)
	v.add_child(hero_box)
	hero = CharacterView.new(main.selected, false, 1.0)
	hero.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hero.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_box.add_child(hero)
	hero_over = Control.new()
	hero_over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hero_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_over.draw.connect(_draw_hero_overlay)
	hero_box.add_child(hero_over)
	for dir in [-1, 1]:
		var arrow := CandyButton.new("", Pal.c("card"), 76)
		arrow.custom_minimum_size = Vector2(76, 76)
		arrow.radius = 38
		arrow.accessibility_name = "Previous friend" if dir < 0 else "Next friend"
		arrow.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		arrow.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT if dir < 0 else Control.PRESET_CENTER_RIGHT)
		arrow.offset_top = -38
		arrow.offset_bottom = 38
		if dir < 0:
			arrow.offset_left = 0
			arrow.offset_right = 76
		else:
			arrow.offset_left = -76
			arrow.offset_right = 0
		arrow.draw.connect(_draw_arrow.bind(arrow, dir))
		arrow.pressed.connect(_step.bind(dir))
		arrow.tooltip_text = "Previous friend" if dir < 0 else "Next friend"
		hero_box.add_child(arrow)

	# ---- name card
	var card: Array = main._card(Tokens.S1)
	var name_row := HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	name_row.add_theme_constant_override("separation", Tokens.S3)
	name_l = _lbl("", Tokens.T_HEADLINE, Pal.c("ink"), "display", 700)
	name_l.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_row.add_child(name_l)
	animal_l = _lbl("", Tokens.T_CAPTION, Color.WHITE, "display", 700)
	animal_l.autowrap_mode = TextServer.AUTOWRAP_OFF
	var chip := PanelContainer.new()
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.set_meta("chip", true)
	chip.add_child(animal_l)
	name_row.add_child(chip)
	card[1].add_child(name_row)
	line_l = _lbl("", Tokens.T_BODY, Pal.c("soft"), "ui", 600)
	card[1].add_child(line_l)
	fav_l = _lbl("", Tokens.T_CAPTION + 2, Pal.c("ink"), "ui", 700)
	card[1].add_child(fav_l)
	status_l = _lbl("", Tokens.T_CAPTION + 2, Pal.c("accent"), "display", 640)
	card[1].add_child(status_l)
	v.add_child(card[0])

	# ---- shelf
	shelf = Control.new()
	shelf.custom_minimum_size = Vector2(0, 176)
	shelf.draw.connect(_draw_shelf)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = Tokens.S3
	row.offset_right = -Tokens.S3
	row.add_theme_constant_override("separation", Tokens.S2)
	shelf.add_child(row)
	for info in Characters.LIST:
		var id: String = info["id"]
		var b := Button.new()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = info["name"]
		b.accessibility_name = "%s the %s" % [info["name"], info["animal"]]
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		b.set_meta("k", 0.0)
		b.draw.connect(_draw_slot.bind(b, id))
		b.pressed.connect(_focus.bind(id, true))
		row.add_child(b)
		slots[id] = b
	v.add_child(shelf)

	# ---- actions (thumb zone)
	action_btn = CandyButton.new("", Pal.c("accent"), 100)
	action_btn.add_theme_font_size_override("font_size", Tokens.T_LABEL + 2)
	action_btn.pressed.connect(_on_action)
	v.add_child(action_btn)
	ad_btn = main._glyph_button("video", _on_coin_ad, Pal.c("gold").darkened(0.08), 80, "")
	v.add_child(ad_btn)


func _lbl(text: String, font_size: int, color: Color, kind: String, weight: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", Tokens.font(kind, weight))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


# ================================================================ state

func open(id := "") -> void:
	_focus(id if id != "" else str(main.selected), false)


func refresh() -> void:
	var info := Characters.get_info(focus_id)
	var owned: bool = main.owned.has(focus_id)
	var sel: bool = main.selected == focus_id
	var price := int(info["price"])
	name_l.text = info["name"] if owned else "???"
	animal_l.text = ("the " + str(info["animal"])).to_upper()
	var chip := animal_l.get_parent() as PanelContainer
	var csb := StyleBoxFlat.new()
	csb.bg_color = (info["color"] as Color).darkened(0.12)
	csb.set_corner_radius_all(30)
	csb.content_margin_left = 16
	csb.content_margin_right = 16
	csb.content_margin_top = 4
	csb.content_margin_bottom = 4
	chip.add_theme_stylebox_override("panel", csb)
	line_l.text = info["line"] if owned else "Who could this be? Their name is a secret until they join you."
	fav_l.text = ("Favourite thing:  " + str(info["fav"])) if owned else ("Hint: their favourite thing is " + str(info["fav"]).split(".")[0].to_lower())
	if sel:
		status_l.text = "Your puzzle buddy right now"
		status_l.add_theme_color_override("font_color", Pal.c("green").darkened(0.15))
	elif owned:
		status_l.text = "In your collection"
		status_l.add_theme_color_override("font_color", Pal.c("green").darkened(0.15))
	else:
		status_l.text = Characters.unlock_text(focus_id)
		status_l.add_theme_color_override("font_color", Pal.c("accent").darkened(0.1))
	# one clear action
	if sel:
		action_btn.text = "With you"
		action_btn.disabled = true
		action_btn.color = Pal.c("green")
	elif owned:
		action_btn.text = "Play with %s" % info["name"]
		action_btn.disabled = false
		action_btn.color = Pal.c("green")
	elif main.points >= price:
		action_btn.text = "Unlock  ·  %d coins" % price
		action_btn.disabled = false
		action_btn.color = Pal.c("accent")
	else:
		action_btn.text = "%d more coins needed" % (price - int(main.points))
		action_btn.disabled = true
		action_btn.color = Pal.c("neutral")
	var left: int = Ads.coin_ads_left()
	ad_btn.set_meta("label", ("Free %d coins  (%d left today)" % [Ads.COINS_PER_AD, left]) if left > 0 else "More free coins tomorrow")
	ad_btn.disabled = left <= 0
	ad_btn.queue_redraw()
	hero.modulate = Color.WHITE if owned else Color(0.17, 0.13, 0.2)
	main._update_points_labels()
	for id in slots:
		slots[id].queue_redraw()
	hero_box.queue_redraw()
	hero_over.queue_redraw()


func _focus(id: String, animate := true) -> void:
	var changed := id != focus_id or hero.character_id != id
	focus_id = id
	for k in slots:
		var target := 1.0 if k == id else 0.0
		var b: Button = slots[k]
		if animate:
			Tokens.pop(create_tween().tween_method(func(x: float): b.set_meta("k", x); b.queue_redraw(),
				float(b.get_meta("k")), target, Tokens.D_SLOW))
		else:
			b.set_meta("k", target)
	if changed:
		hero.show_character(id)
		if animate:
			hero.pivot_offset = hero.size / 2.0
			hero.scale = Vector2(0.85, 0.85)
			Tokens.pop(create_tween().tween_property(hero, "scale", Vector2.ONE, Tokens.D_SLOW))
			if main.owned.has(id):
				hero.play("hop")
	if animate:
		Sfx.play("pop", 1.0 + 0.08 * Characters.LIST.map(func(c): return c["id"]).find(id), -6.0)
	refresh()


func _step(dir: int) -> void:
	var ids: Array = Characters.LIST.map(func(c): return c["id"])
	var i := (ids.find(focus_id) + dir + ids.size()) % ids.size()
	_focus(ids[i], true)


func _on_action() -> void:
	var info := Characters.get_info(focus_id)
	if main.owned.has(focus_id):
		main.selected = focus_id
		main._save()
		main._apply_character()
		hero.play("celebrate")
		main._voice(focus_id)
		Sfx.vibrate(30)
		refresh()
		return
	var price := int(info["price"])
	if main.points < price:
		return
	main.points -= price
	main.shown_points = main.points
	main._update_points_labels()
	await reveal(focus_id)
	main.owned.append(focus_id)
	main.selected = focus_id
	main._save()
	main._apply_character()
	hero.show_character(focus_id)
	hero.play("celebrate")
	refresh()


## Plays the unlock reveal on top of everything and waits until the player closes it.
func reveal(id: String) -> void:
	var r := UnlockReveal.new(id, main)
	main.add_child(r)
	hero.visible = false          # no spoiler silhouette behind the gift box
	await r.finished
	hero.visible = true


func _on_coin_ad() -> void:
	if Ads.coin_ads_left() <= 0:
		return
	if await Ads.rewarded("coins"):
		Ads.note_coin_ad()
		main._add_points(Ads.COINS_PER_AD, false)
		Sfx.play("coin")
		main._float_text("+%d coins" % Ads.COINS_PER_AD, ad_btn.get_global_rect().get_center() - Vector2(0, 50), Pal.c("gold").darkened(0.2), 46)
		refresh()


# ================================================================ hero input

func _on_hero_input(e: InputEvent) -> void:
	var mb := e as InputEventMouseButton
	var mm := e as InputEventMouseMotion
	if mb and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_down = true
			_dragged = false
			_from = mb.position
		else:
			_down = false
			hero.release()
			if not _dragged:
				_tap_hero(mb.position)
	elif mm and _down and (_dragged or mm.position.distance_to(_from) > 14.0):
		_dragged = true
		hero.drag(mm.relative.x)


func _tap_hero(pos: Vector2) -> void:
	if not main.owned.has(focus_id):
		_locked_shake = 1.0
		Sfx.play("pop", 0.7, -4.0)
		return
	var kind := hero.react()
	main._voice(focus_id)
	Sfx.vibrate(18)
	if kind == "hearts":
		main._hearts(hero_box.get_global_transform() * pos)


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	_locked_shake = maxf(0.0, _locked_shake - delta * 2.2)
	if not main.owned.has(focus_id):
		hero_over.queue_redraw()


# ================================================================ drawing

func _draw_pedestal() -> void:
	var sz := hero_box.size
	var col: Color = Characters.get_info(focus_id)["color"]
	var c := Vector2(sz.x / 2.0, sz.y * 0.47)
	for k in 7:
		hero_box.draw_circle(c, sz.y * 0.5 - k * sz.y * 0.05, Color(col, 0.05 + 0.012 * k))
	# a round vinyl-toy pedestal under the feet
	var top := hero.position + hero.feet_position() + Vector2(0, 6)
	var rx := minf(sz.x * 0.3, 210.0)
	var ry := rx * 0.24
	hero_box.draw_set_transform(top + Vector2(0, 26), 0.0, Vector2(1.0, ry / rx))
	hero_box.draw_circle(Vector2.ZERO, rx, Tokens.lip(Pal.c("card")).darkened(0.08))
	hero_box.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	hero_box.draw_rect(Rect2(top - Vector2(rx, 0), Vector2(rx * 2.0, 26)), Tokens.lip(Pal.c("card")).darkened(0.08))
	hero_box.draw_set_transform(top, 0.0, Vector2(1.0, ry / rx))
	hero_box.draw_circle(Vector2.ZERO, rx, Pal.c("card"))
	hero_box.draw_circle(Vector2.ZERO, rx * 0.78, Color(col, 0.22))
	hero_box.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_hero_overlay() -> void:
	if main.owned.has(focus_id):
		return
	var sz := hero_over.size
	var c := Vector2(sz.x / 2.0 + sin(_t * 40.0) * 14.0 * _locked_shake, sz.y * 0.42 + sin(_t * 2.2) * 6.0)
	var f: Font = Tokens.font("display", 700)
	hero_over.draw_circle(c, 62.0, Color(1, 1, 1, 0.16))
	var w := f.get_string_size("?", HORIZONTAL_ALIGNMENT_LEFT, -1, 110).x
	hero_over.draw_string(f, c + Vector2(-w / 2.0, 38), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 110, Color(1, 1, 1, 0.92))


func _draw_arrow(b: Button, dir: int) -> void:
	var c := b.size / 2.0 - Vector2(0, 3)
	var ink := Pal.c("soft")
	b.draw_polyline(PackedVector2Array([c + Vector2(-7 * dir, -14), c + Vector2(7 * dir, 0), c + Vector2(-7 * dir, 14)]), ink, 7.0, true)


func _draw_shelf() -> void:
	var sz := shelf.size
	var wood := Color("#E4B98A") if Pal.c("bg").get_luminance() > 0.5 else Color("#6E5A7E")
	var plank := Rect2(Vector2(0, sz.y - 40), Vector2(sz.x, 26))
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(13)
	sb.bg_color = Tokens.lip(wood)
	shelf.draw_style_box(sb, Rect2(plank.position + Vector2(0, 9), plank.size))
	sb.bg_color = wood
	shelf.draw_style_box(sb, plank)
	shelf.draw_rect(Rect2(plank.position + Vector2(16, 6), Vector2(plank.size.x - 32, 4)), Color(1, 1, 1, 0.25))
	# soft shadow on the wall above the plank
	for k in 4:
		shelf.draw_rect(Rect2(Vector2(10, sz.y - 44 - k * 3), Vector2(sz.x - 20, 3)), Color(0, 0, 0, 0.025 * (4 - k)))


func _draw_slot(b: Button, id: String) -> void:
	var k: float = b.get_meta("k")
	var owned: bool = main.owned.has(id)
	var sz := b.size
	var base := Vector2(sz.x / 2.0, sz.y - 40)
	var lift := 16.0 * k
	var s := 104.0 + 18.0 * k
	# little round base each figurine stands on
	b.draw_set_transform(base, 0.0, Vector2(1.0, 0.3))
	b.draw_circle(Vector2.ZERO, s * 0.42, Color(0, 0, 0, 0.12))
	if k > 0.01:
		b.draw_arc(Vector2.ZERO, s * 0.5, 0.0, TAU, 40, Color(Pal.c("accent"), k), 7.0, true)
	b.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var tex := Characters.icon(id)
	var r := Rect2(base - Vector2(s / 2.0, s + lift - 8.0), Vector2(s, s))
	b.draw_texture_rect(tex, r, false, Color.WHITE if owned else Color(0.2, 0.16, 0.24))
	if not owned:
		var f: Font = Tokens.font("display", 700)
		var w := f.get_string_size("?", HORIZONTAL_ALIGNMENT_LEFT, -1, 52).x
		b.draw_string(f, r.get_center() + Vector2(-w / 2.0, 22), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 52, Color(1, 1, 1, 0.9))
		if main.points >= int(Characters.get_info(id)["price"]):
			# can afford: a gold coin dot invites a tap
			var dot := r.position + Vector2(s - 14, 14)
			b.draw_circle(dot, 15.0, Pal.c("gold"))
			b.draw_circle(dot, 9.0, Pal.c("gold").lightened(0.35))
	elif main.selected == id:
		var dot := r.position + Vector2(s - 12, 12)
		b.draw_circle(dot, 17.0, Pal.c("green"))
		b.draw_polyline(PackedVector2Array([dot + Vector2(-8, 0), dot + Vector2(-2, 6), dot + Vector2(8, -6)]), Color.WHITE, 4.5, true)
