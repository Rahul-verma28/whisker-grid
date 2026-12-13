extends Node
## Headless smoke test (run as a scene so autoloads like Sfx exist):
##   Godot --headless --path . res://tests/smoke_test.tscn

var failures := 0


func check(cond: bool, msg: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + msg)
	if not cond:
		failures += 1


func _ready() -> void:
	_run.call_deferred()


func tap(board: Board, idx: int) -> void:
	var cs := board._cell_size()
	var pos := board._origin() + (Vector2(idx % board.n, idx / board.n) + Vector2(0.5, 0.5)) * cs
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	board._gui_input(down)
	var up := down.duplicate()
	up.pressed = false
	board._gui_input(up)


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))

	# --- 100 pre-built levels
	var gen := PuzzleGenerator.new()
	var ok := true
	var sizes_ok := true
	var last_size := 0
	for lv in range(1, 101):
		var p := PuzzleGenerator.campaign_level(lv)
		gen.n = p["size"]
		if gen.solve(p["regions"], 2) != [p["solution"]]:
			ok = false
		if p["size"] < last_size:
			sizes_ok = false
		last_size = p["size"]
	check(ok, "all 100 levels have exactly one solution")
	check(sizes_ok and PuzzleGenerator.campaign_level(1)["size"] == 4 and last_size == 10, "grid grows 4x4 -> 10x10 and never shrinks")
	for lv in [1, 3, 5]:
		check(PuzzleRater.rate(4, PuzzleGenerator.campaign_level(lv)["regions"])["tier"] == PuzzleRater.SINGLE, "level %d needs only singles" % lv)
	var logic_ok := true
	var spikes_ok := true
	for lv in range(1, PuzzleGenerator.LEVEL_COUNT + 1):
		var p := PuzzleGenerator.campaign_level(lv)
		if not PuzzleRater.rate(p["size"], p["regions"])["solved"]:
			logic_ok = false
		if lv > 6 and p.get("spike", false) and float(p["rating"]) <= float(PuzzleGenerator.campaign_level(lv - 1)["rating"]):
			spikes_ok = false
	check(logic_ok, "every level can be solved by logic alone (no guessing)")
	check(spikes_ok, "spike levels are harder than the breather before them")

	# --- app flow
	var main: Control = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	if not main.is_booted:
		await main.booted
	await get_tree().process_frame
	check(main.home.visible and not main.game.visible and main.tutorial == null, "first launch opens on the home page")
	main._start_tutorial()
	await get_tree().process_frame
	check(main.tutorial != null and main.game.visible and main.board.n == 4, "interactive tutorial opens on demand")
	var tut = main.tutorial
	check(not tut._has_point(Vector2(5, 5)) == false and tut.step == 0, "tutorial starts on the welcome step and blocks the board")
	tut._debug_do_step()
	await get_tree().create_timer(0.5).timeout
	var hole_c: Vector2 = tut.hole.get_center()
	check(tut.steps[tut.step]["kind"] == "mark" and not tut._has_point(hole_c) and tut._has_point(Vector2(5, 900)), "spotlight lets taps through only on the target cell")
	for i in 10:
		if main.tutorial_done:
			break
		tut._debug_do_step()
		await get_tree().create_timer(1.2).timeout
	await get_tree().create_timer(2.6).timeout
	check(main.tutorial_done and main.win.visible and main.win_primary.text == "Play level 1", "tutorial ends with a welcome and leads to level 1")
	main._go_home()
	await get_tree().create_timer(0.3).timeout
	check(main.home.visible and not main.game.visible and not is_instance_valid(main.tutorial), "home shows after the tutorial")
	check(main.play_sub.text.begins_with("Level 1"), "play button offers level 1")
	main.points = 0
	main._on_play()
	await get_tree().process_frame
	var board: Board = main.board
	check(main.game.visible and board.n == 4 and main.playing == 1, "level 1 opens as 4x4")

	var n := board.n
	var good := int(board.solution[0])
	var wrong := 0 if good != 0 else 2
	tap(board, wrong)
	check(board.state[wrong] == Board.MARK, "single tap marks X")
	await get_tree().create_timer(0.5).timeout
	tap(board, wrong)
	check(board.state[wrong] == Board.EMPTY, "second slow tap removes X")
	await get_tree().create_timer(0.5).timeout
	tap(board, wrong)
	tap(board, wrong)
	check(board.state[wrong] == Board.MARK and main.lives == 2 and main.mistakes == 1, "wrong double-tap costs a heart")
	tap(board, good)
	tap(board, good)
	check(board.state[good] == Board.CAT, "right double-tap places the friend")
	check(not board.auto_mark and board.state.count(Board.MARK) == 1, "manual crossing by default (no auto-X around placed friend)")

	# finish: 1 mistake -> 2 stars, level 2 unlocked, celebration shows
	while not board.locked:
		board.try_cat((func():
			for r in board.n:
				var i: int = r * board.n + int(board.solution[r])
				if board.state[i] != Board.CAT:
					return i
			return -1).call())
	await get_tree().create_timer(2.4).timeout
	check(main.win.visible and main.win_title.text == "Purr-fect!", "celebration screen appears")
	check(main.win_star_count == 2 and int(main.stars["1"]) == 2, "1 mistake earns 2 stars")
	check(main.level == 2, "level 2 unlocked")
	check(main.points == 40, "2 stars on first clear pays 20 + 2x10 = 40 coins")
	check(main.win_double != null and not main.win_double.disabled, "double-coins video offered")
	main.win_next.call()
	await get_tree().process_frame
	await get_tree().process_frame
	check(main.playing == 2 and not main.win.visible, "next level starts")

	# out of hearts
	var bad: Array = []
	for i in board.n * board.n:
		if int(board.solution[i / board.n]) != i % board.n:
			bad.append(i)
	for k in 3:
		board.try_cat(bad[k * 5])
	await get_tree().create_timer(1.0).timeout
	check(main.lives == 0 and main.popup.visible and main.popup_primary.text.contains("+1 heart"), "out of hearts offers a revive video")
	main.popup_actions[1].call()
	await get_tree().process_frame
	check(main.lives == 3 and not board.locked and board.cat_count() == 0, "start over resets")

	# hints come from a stock (3 + daily gift); empty stock -> video / coins popup
	var stock: int = main.hints
	main._on_hint()
	check(main.hints == stock - 1, "hint uses the stock")
	main.hints = 0
	main._on_hint()
	check(main.popup.visible and main.popup_title.text == "Need a hint?", "empty stock offers video or coins")
	main.popup.visible = false
	while not board.locked:
		board.hint()
	await get_tree().create_timer(2.4).timeout
	check(main.win_star_count == 2 and main.level == 3, "1 hint -> 2 stars, level 3 unlocked")

	# levels map
	main._open_levels()
	await get_tree().create_timer(0.2).timeout
	check(main.levels_screen.visible and LevelMap.LEVELS == 100 and main.level_map.node_pos(100).y < main.level_map.node_pos(1).y, "levels map shows 100 levels, bottom to top")
	main._on_level_tile(50)
	check(main.levels_screen.visible, "locked level can't be opened")
	main._on_level_tile(1)
	await get_tree().process_frame
	check(main.game.visible and main.playing == 1, "replay an unlocked level")

	# daily
	main._go_home()
	main._open_daily()
	await get_tree().process_frame
	check(main.daily_screen.visible and main.daily_screen.play_btn.text == "Play today's puzzle", "daily calendar opens")
	await main._start_daily()
	check(main.daily and main.board.n == int(DailyScreen.today_info()["size"]), "daily puzzle size follows the weekday")
	check(PuzzleRater.rate(main.board.n, main.board.regions)["solved"], "the daily puzzle can be solved by logic alone")
	var daily_regions: Array = main.board.regions.duplicate()
	main.daily_cache.clear()
	await main._on_daily()
	check(main.board.regions == daily_regions, "the daily puzzle is the same every time (seeded by the date)")
	var y1 := DailyScreen.shift(DailyScreen.today(), -1)
	var y2 := DailyScreen.shift(DailyScreen.today(), -2)
	check(DailyScreen.streak([y2, y1]) == 2 and DailyScreen.streak([y2]) == 0 and DailyScreen.streak([y1, DailyScreen.today()]) == 2, "streak counts days in a row")
	check(DailyScreen.shift("2026-03-01", -1) == "2026-02-28" and DailyScreen.shift("2024-12-31", 1) == "2025-01-01", "date maths across months and years")

	# M4: settings persist (volumes, colour-blind, reduced motion) and reduced motion skips slides
	Sfx.set_music_volume(0.4)
	Sfx.sfx_vol = 0.6
	Tokens.colorblind = true
	Tokens.reduced_motion = true
	main._save()
	Sfx.music_vol = 1.0
	Sfx.sfx_vol = 1.0
	Tokens.colorblind = false
	Tokens.reduced_motion = false
	main._load()
	check(is_equal_approx(Sfx.music_vol, 0.4) and is_equal_approx(Sfx.sfx_vol, 0.6) and Tokens.colorblind and Tokens.reduced_motion, "settings save volumes, colour-blind and reduced motion")
	main._go(main.settings)
	check(main.settings.offset_top == 0.0 and main.settings.modulate.a == 1.0, "reduced motion: screens switch without sliding")
	check(main.settings.find_children("*", "HSlider", true, false).size() == 2, "settings has music and effects volume sliders")
	Tokens.colorblind = false
	Tokens.reduced_motion = false
	Sfx.set_music_volume(1.0)
	Sfx.sfx_vol = 1.0
	main._save()

	# M5: stale hints, teaching hints are always right, par-time stars, quality tiers, larger text
	var level_before: int = main.level
	var stars_before: Dictionary = main.stars.duplicate()
	main.level = maxi(main.level, 12)
	main._play_level(10)
	await get_tree().create_timer(0.5).timeout
	main.hints = 5
	main._on_hint()
	main._play_level(11)
	await get_tree().create_timer(3.2).timeout
	check(main.mistakes == 0 and main.lives == main.MAX_LIVES and main.board.state.count(Board.CAT) == 0,
		"a hint from a level you left never fires on the next one")
	var hard_levels: Array = []
	for lv in range(1, PuzzleGenerator.LEVEL_COUNT + 1):
		if int(PuzzleGenerator.campaign_level(lv).get("tier", 0)) >= PuzzleRater.PAIR:
			hard_levels.append(lv)
	var taught := 0
	var wrong_hints := 0
	for lv in hard_levels.slice(0, 3) + [PuzzleGenerator.LEVEL_COUNT]:
		main.level = maxi(main.level, lv)
		main._play_level(lv)
		await get_tree().create_timer(0.3).timeout
		var bn: int = main.board.n
		for k in bn:
			if main.board.locked:
				break
			var h := HintCoach.find(main.board)
			var hi: int = h["idx"]
			if int(main.board.solution[hi / bn]) != hi % bn:
				wrong_hints += 1
				break
			if str(h["text"]).contains("only fit") or str(h["text"]).contains("would block") or str(h["text"]).contains("only have room"):
				taught += 1
			main.hinting = true
			main.board.try_cat(hi)
			main.hinting = false
		await get_tree().process_frame
	check(hard_levels.size() >= 3, "the campaign has levels that need pairs or triples")
	check(wrong_hints == 0, "every hint (including the teaching ones) points at a correct cell")
	check(taught > 0, "hints explain harder tricks (touch, pair, triple) on hard levels")
	main._play_level(12)
	await get_tree().create_timer(0.4).timeout
	main.elapsed = 99999.0
	while not main.board.locked:
		main.board.hint()
	while not main.win.visible:
		await get_tree().process_frame
	check(main.win_star_count == 2 and main.over_par and (main.win_chip_time.get_meta("caption") as Label).text.contains("par"),
		"a perfect solve over par earns 2 stars and the results show the par time")
	main.win.visible = false
	Tokens.quality = 2
	Tokens.battery_saver = false
	Engine.time_scale = 1.0
	main._perf_t = 0.0
	main._perf_frames = 0
	main._perf_slow = 0
	for k in 130:     # 6.5 s at 20 fps: two slow 3 s windows
		main._watch_frame_rate(0.05)
	check(Tokens.quality == 1, "sustained low frame rate lowers the quality tier")
	Tokens.quality = 2
	main._reset_frame_watch(4.0)
	for k in 79:      # a slow start-up or screen change inside the grace period
		main._watch_frame_rate(0.05)
	check(Tokens.quality == 2 and main._perf_frames == 0, "slow frames while loading never lower the quality")
	Tokens.quality = 2
	main._apply_quality()
	Tokens.text_scale = 1.15
	var big := Label.new()
	big.add_theme_font_size_override("font_size", 20)
	main.add_child(big)
	await get_tree().process_frame
	await get_tree().process_frame
	check(big.get_theme_font_size("font_size") == 23, "larger text scales new labels")
	big.queue_free()
	Tokens.text_scale = 1.0
	main.level = level_before
	main.stars = stars_before
	main._save()

	# shop + character switching
	main._go_home()
	main.points = 1200
	main._open_shop("dog")
	check(main.shop.status_l.text.contains("World 1") and main.shop.action_btn.text.contains("600"), "locked friend shows how to get them")
	main.shop._on_action()
	await get_tree().create_timer(0.6).timeout
	var reveal = main.get_children().filter(func(n): return n is UnlockReveal)
	check(reveal.size() == 1 and main.points == 600, "unlocking spends coins and plays the gift-box reveal")
	await get_tree().create_timer(2.4).timeout
	reveal[0].close()
	await get_tree().create_timer(0.5).timeout
	check(main.owned.has("dog") and main.selected == "dog" and main.shop.action_btn.text == "With you", "buy dog for 600 coins")
	check(main.board.cat_tex == Characters.icon("dog") and main.stage_view.character_id == "dog", "dog shows on board and home stage")
	check(main.rule_labels["color"].text == "1 dog per colour", "rule text follows the friend")

	# settings
	main._go(main.settings)
	check(main.settings.visible, "settings screen opens")
	var sfx: Node = get_tree().root.get_node("Sfx")
	check(sfx.music_on and sfx.sfx_on, "music and sound on by default")

	# ad rules: no forced ads early, max one per 3 levels, gaps respected
	var ads: Node = get_tree().root.get_node("Ads")
	ads._levels_since = 5
	ads._last_interstitial = -1e9
	ads._last_rewarded = -1e9
	check(not ads.should_interstitial(8), "no break ads up to level 8")
	check(ads.should_interstitial(9), "break ad allowed after level 8 when rules pass")
	ads._levels_since = 2
	check(not ads.should_interstitial(20), "at most one break ad every 3 levels")
	ads._levels_since = 3
	ads._last_rewarded = ads._now()
	check(not ads.should_interstitial(20), "no break ad right after a rewarded video")
	ads._last_rewarded = -1e9
	ads._last_interstitial = ads._now()
	check(not ads.should_interstitial(20), "no two break ads within 4 minutes")

	# every friend animates: rigged vinyl models via CharacterRig, older ones via baked clips
	for id in ["cat", "dog", "bunny", "mouse"]:
		var model := Characters.model(id).instantiate()
		var sk := model.find_child("Skeleton3D", true, false) as Skeleton3D
		var ap := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var can := CharacterRig.is_compatible(sk) or (ap != null and ap.has_animation("idle") and ap.has_animation("happy"))
		check(can, "%s can animate (%s)" % [id, "rig" if CharacterRig.is_compatible(sk) else "clips"])
		model.free()

	# M1: Mochi's procedural rig
	var view := CharacterView.new("cat")
	view.size = Vector2(400, 400)
	get_tree().root.add_child(view)
	await get_tree().process_frame
	check(view.rig != null, "Mochi uses the procedural rig")
	var rig: CharacterRig = view.rig
	var lid_i: int = rig.skel.find_bone("lid_up_L")
	rig._idle_in = 999.0          # no random yawns/twitches during the checks
	rig._blink_in = 999.0
	rig.stop_action()
	await get_tree().create_timer(0.5).timeout
	var open_q: Quaternion = rig.skel.get_bone_pose_rotation(lid_i)
	rig._blink_in = 0.0
	await get_tree().create_timer(0.05).timeout
	var blink_q: Quaternion = rig.skel.get_bone_pose_rotation(lid_i)
	check(open_q.angle_to(blink_q) > 0.4, "eyelids close for a blink")
	view.set_mood("happy")
	await get_tree().create_timer(0.25).timeout
	var smile_ok: bool = (rig._mouths.has("Mouth_smile") and rig._mouths["Mouth_smile"].visible and not rig._mouths["Mouth_cat"].visible) or rig.blend_value("Smile") > 0.5
	check(smile_ok, "happy mood swaps to the smile mouth")
	view.set_mood("idle")
	var kinds := {}
	for i in 6:
		kinds[view.react()] = true
	check(kinds.size() >= 3, "tap reactions vary (%d kinds)" % kinds.size())
	view.play("hop")
	await get_tree().create_timer(0.35).timeout
	check(rig.body_root.position.y > 0.05, "hop leaves the ground")
	await get_tree().create_timer(0.7).timeout
	check(rig.body_root.position.y < 0.02 and rig._action == "", "hop lands and settles")
	view.look_at_screen(Vector2(1, 0))
	await get_tree().create_timer(0.6).timeout
	check(rig._look.x > 0.5, "eyes and head follow the finger")
	view.queue_free()

	# M1: design tokens + components
	var sp := Spring.new(400.0, 20.0, 0.0)
	sp.target = 1.0
	var peak := 0.0
	for i in 120:
		peak = maxf(peak, sp.step(1.0 / 60.0))
	check(peak > 1.0 and absf(sp.value - 1.0) < 0.01, "spring overshoots then settles")
	var cb := CandyButton.new("Test", Color("#F2882C"))
	check(cb.custom_minimum_size.y >= Tokens.TOUCH_MIN * 0.75, "candy buttons meet the touch-target minimum")
	cb.free()
	check(Tokens.font("num", 800) != null and Tokens.font("display") != null, "token fonts load (display + tabular numbers)")

	# M2: gameplay screen
	if is_instance_valid(main):
		main._play_level(28)
		await get_tree().create_timer(0.6).timeout
		var vp: Vector2 = main.get_viewport_rect().size
		check(main.hint_button.get_global_rect().end.y <= vp.y + 0.5 and main.undo_btn.get_global_rect().end.y <= vp.y + 0.5,
			"game screen fits: bottom bar is on screen")
		check(main.redo_btn.disabled and main.undo_btn.disabled, "undo / redo start disabled")
	var bd := Board.new()
	bd.size = Vector2(630, 630)
	add_child(bd)
	bd.setup(PuzzleGenerator.campaign_level(28), 7)
	bd.auto_mark = false
	var free_cells := []
	for i in bd.n * bd.n:
		if int(bd.solution[i / bd.n]) != i % bd.n:
			free_cells.append(i)
	tap(bd, free_cells[0])
	check(bd.state[free_cells[0]] == Board.MARK, "tap marks a cell")
	bd.undo()
	check(bd.state[free_cells[0]] == Board.EMPTY and bd.can_redo(), "undo clears it and enables redo")
	bd.redo()
	check(bd.state[free_cells[0]] == Board.MARK and not bd.can_redo(), "redo puts it back")
	bd.auto_mark = true
	var first: int = int(bd.solution[0])
	bd.try_cat(first)
	var auto_ok := true
	for c in bd.n:
		if c != first and bd.state[c] != Board.MARK:
			auto_ok = false
	if bd.state[bd.n + first] != Board.MARK:
		auto_ok = false
	check(auto_ok, "auto-✕ marks the friend's row and neighbours")
	# teaching hints always point at a correct cell and finish the puzzle
	var bd2 := Board.new()
	bd2.size = Vector2(630, 630)
	add_child(bd2)
	var hints_ok := true
	var texts := {}
	for lv in [6, 28, 60, 95]:
		bd2.setup(PuzzleGenerator.campaign_level(lv), lv)
		bd2.auto_mark = false
		var guard := 0
		while not bd2.locked and guard < 20:
			var h := HintCoach.find(bd2)
			texts[str(h["text"]).substr(0, 12)] = true
			if int(bd2.solution[int(h["idx"]) / bd2.n]) != int(h["idx"]) % bd2.n or str(h["text"]) == "":
				hints_ok = false
				break
			bd2.try_cat(h["idx"])
			guard += 1
		if not bd2.locked:
			hints_ok = false
	check(hints_ok, "teaching hints always point at a correct cell")
	check(texts.size() >= 2, "hints explain different deductions (%d kinds)" % texts.size())
	check(HintCoach.color_name(Color("#6CCBCB")) == "teal" and HintCoach.color_name(Color("#F09AC0")) == "pink", "region colours have friendly names")
	# zoom: only on big boards, and the cell under the pinch stays put
	bd2.setup(PuzzleGenerator.campaign_level(60), 3)
	var mid := Vector2(400, 260)
	var before := bd2._cell_at(mid)
	bd2._zoom_at(mid, 2.0)
	check(bd2.n >= 9 and is_equal_approx(bd2._zoom, 2.0) and bd2._cell_at(mid) == before, "pinch zoom keeps the cell under the fingers")
	bd2.setup(PuzzleGenerator.campaign_level(6), 3)
	check(not bd2._can_zoom(), "small boards don't zoom")
	var pats_ok := true
	for kind in Tokens.REGION_PATTERNS:
		var img := Board.pattern_texture(kind).get_image()
		var on := 0
		for y in range(0, 96, 4):
			for x in range(0, 96, 4):
				if img.get_pixel(x, y).a > 0.3:
					on += 1
		if on < 8 or on > 560:
			pats_ok = false
	check(pats_ok, "all 10 region patterns render")
	check(is_equal_approx(Sfx.semitones(12), 2.0) and Sfx.semitones(1) > 1.05, "combo pitch rises a semitone per friend")
	check(Sfx._layer.stream != null, "adaptive drum layer loads")
	bd.queue_free()
	bd2.queue_free()

	# M3: home live states, results records, world rewards, level map
	if is_instance_valid(main):
		main.owned = ["cat"]
		main.points = 700
		main._go_home()
		await get_tree().create_timer(0.2).timeout
		check(main.friends_badge.visible and main.play_sub.text.contains(Worlds.info(main.level)["name"]), "home shows NEW friend badge and the world name")
		main.best_times["5"] = 999.0
		main.level = maxi(main.level, 5)
		main._play_level(5)
		await get_tree().create_timer(0.5).timeout
		while not main.board.locked:
			main.board.hint()
		await get_tree().create_timer(2.4).timeout
		check(main.win_is_record and float(main.best_times["5"]) < 999.0 and main.win_record.visible, "beating a best time shows the record ribbon")
		main.level = 20
		main._play_level(20)
		await get_tree().create_timer(0.5).timeout
		while not main.board.locked:
			main.board.hint()
		await get_tree().create_timer(2.0).timeout
		var reveals := main.get_children().filter(func(n): return n is UnlockReveal)
		check(reveals.size() == 1 and main.owned.has("dog"), "clearing world 1 plays the gift-box reveal for the dog")
		check(not main.win.visible, "results wait until the reveal is closed")
		if reveals.size() == 1:
			reveals[0].close()
		await get_tree().create_timer(1.6).timeout
		check(main.win_reward == "friend:dog" and main.win_unlock.text.contains("joined"), "clearing world 1 brings Biscuit the dog")
		check(main.win_sub.text == "Level 20 complete", "world-end results say the level, not 'all 100 levels'")
		main._open_levels()
		await get_tree().create_timer(0.8).timeout
		var lm: LevelMap = main.level_map
		var got := []
		lm.level_pressed.connect(func(lv): got.append(lv))
		lm._tap(lm.node_pos(25) - Vector2(0, lm.scroll))
		lm._tap(lm.node_pos(19) - Vector2(0, lm.scroll))
		check(got == [19], "map: unlocked nodes open, locked ones don't")
		check(Worlds.index_for(20) == 0 and Worlds.index_for(21) == 1 and Worlds.is_world_end(40), "worlds are 20 levels each")

	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))
	print("\n%s (%d failures)" % ["ALL PASSED" if failures == 0 else "FAILED", failures])
	get_tree().quit(failures)
