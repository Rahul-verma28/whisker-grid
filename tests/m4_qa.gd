extends Node
## Visual QA for M4 screens at phone resolution -> build/preview/m4_*.png
##   Godot --path . --resolution 1080x1920 res://tests/m4_qa.tscn -- <what> [night]

var main: Control


func _ready() -> void:
	get_window().size = Vector2i(1080, 1920)
	# watchdog: a script error aborts _run, so never leave a game running in the background
	get_tree().create_timer(120.0, true, false, true).timeout.connect(func():
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))
		get_tree().quit(1))
	_run.call_deferred()


func _shot(name: String, wait: float) -> void:
	await get_tree().create_timer(wait, true, false, true).timeout
	print("shot %s t=%.2f fps=%d booted=%s splash=%s" % [name, Time.get_ticks_msec() / 1000.0, Engine.get_frames_per_second(),
		main.is_booted if main else false, str(main.get_children().filter(func(n): return n is Splash).size()) if main else "-"])
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://build/preview/m4_%s.png" % name))


func _save(lv: int, extra := {}) -> void:
	var d := Time.get_date_dict_from_system()
	var cfg := ConfigFile.new()
	var st := {}
	for i in range(1, lv):
		st[str(i)] = 1 + (i * 7) % 3
	cfg.set_value("progress", "level", lv)
	cfg.set_value("progress", "score", extra.get("coins", 1240))
	cfg.set_value("progress", "stars", st)
	cfg.set_value("progress", "owned", extra.get("owned", ["cat"]))
	cfg.set_value("progress", "selected", extra.get("selected", "cat"))
	cfg.set_value("progress", "gift_date", "%04d-%02d-%02d" % [d.year, d.month, d.day])
	for k in extra.get("progress", {}):
		cfg.set_value("progress", k, extra["progress"][k])
	cfg.set_value("settings", "theme", extra.get("theme", "cream"))
	cfg.set_value("settings", "music", false)
	cfg.set_value("settings", "rules_seen", true)
	cfg.set_value("settings", "tutorial_done", true)
	for k in extra.get("settings", {}):
		cfg.set_value("settings", k, extra["settings"][k])
	cfg.save("user://save.cfg")


func _boot() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	if not main.is_booted:
		await main.booted


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var what: String = args[0] if args.size() > 0 else "friends"
	var theme := "night" if args.has("night") else "cream"
	match what:
		"friends":
			for id in ["dog", "bunny", "mouse"]:
				_save(23, {"owned": ["cat", id], "selected": id, "theme": theme})
				await _boot()
				await _shot("stage_%s_idle" % id, 1.2)
				main.stage_view.set_mood("happy")
				await _shot("stage_%s_happy" % id, 0.4)
				main.stage_view.set_mood("idle")
				main.stage_view.play("wave")
				await _shot("stage_%s_wave" % id, 0.55)
				main.queue_free()
				await get_tree().process_frame
		_:
			if has_method("_mode_" + what):
				await call("_mode_" + what, theme)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))
	get_tree().quit()


func _mode_shop(theme: String) -> void:
	_save(23, {"owned": ["cat", "dog"], "selected": "dog", "coins": 1400, "theme": theme})
	await _boot()
	main._open_shop()
	await _shot("shop_owned" + ("_night" if theme == "night" else ""), 1.4)
	main.shop._focus("bunny", true)
	await _shot("shop_locked_afford", 1.0)
	main.shop._focus("mouse", true)
	await _shot("shop_locked", 1.0)


func _mode_reveal(_theme: String) -> void:
	_save(23, {"owned": ["cat"], "coins": 1400})
	await _boot()
	main._open_shop("bunny")
	await get_tree().create_timer(0.8).timeout
	main.shop._on_action()
	var r: UnlockReveal = main.get_children().filter(func(n): return n is UnlockReveal)[0]
	for step in [["reveal_1_drop", 0.3], ["reveal_2_shake", 1.0], ["reveal_3_burst", 1.75], ["reveal_4_rise", 2.1], ["reveal_5_card", 3.2]]:
		while r._t < step[1]:
			await get_tree().process_frame
		await _shot(step[0], 0.0)
	r.close()
	await get_tree().create_timer(0.6).timeout
	await _shot("reveal_6_after", 0.6)


func _mode_daily(theme: String) -> void:
	var hist := []
	for k in [1, 2, 3, 4, 5, 6, 9, 10, 14, 15, 16]:
		hist.append(DailyScreen.shift(DailyScreen.today(), -k))
	_save(23, {"theme": theme, "progress": {"daily_history": hist, "best_streak": 6}})
	await _boot()
	main._open_daily()
	await _shot("daily" + ("_night" if theme == "night" else ""), 1.0)
	if theme == "night":
		return
	main._start_daily()
	await get_tree().create_timer(0.6).timeout
	while not main.board.locked:
		main.board.hint()
	while not main.win.visible:
		await get_tree().process_frame
	await _shot("daily_results", 3.0)
	main.win_next.call()
	await _shot("daily_stamp", 0.45)
	await _shot("daily_after", 1.2)


func _mode_settings(theme: String) -> void:
	_save(12, {"theme": theme})
	await _boot()
	main._go(main.settings)
	await _shot("settings", 1.0)


func _mode_colorblind(theme: String) -> void:
	_save(30, {"theme": theme, "settings": {"colorblind": true}})
	await _boot()
	main._play_level(30)
	await get_tree().create_timer(0.8).timeout
	for k in 3:
		main.board.hint()
	await _shot("colorblind", 1.2)
	Tokens.colorblind = false
	main.board.queue_redraw()
	await _shot("colorblind_off", 0.3)


func _mode_bigtext(theme: String) -> void:
	_save(31, {"theme": theme, "settings": {"large_text": true}})
	await _boot()
	await _shot("m5_bigtext_home", 1.2)
	main._go(main.settings)
	await _shot("m5_bigtext_settings", 0.8)
	main._play_level(30)
	await _shot("m5_bigtext_game", 1.4)


func _mode_teach(theme: String) -> void:
	_save(70, {"theme": theme})
	await _boot()
	for lv in [54, 69, 72, 88, 18, 34]:
		main._play_level(lv)
		await get_tree().create_timer(0.8).timeout
		for k in main.board.n:
			var h := HintCoach.find(main.board)
			print("HINT L%d #%d: %s" % [lv, k, h["text"]])
			if str(h["text"]).contains("only fit") or str(h["text"]).contains("would block") or str(h["text"]).contains("only fits inside") or str(h["text"]).contains("only have room"):
				main.hints = 9
				main._on_hint()
				await _shot("m5_teach_%d" % lv, 1.6)
				break
			main.board.hint()
			await get_tree().create_timer(0.15).timeout


func _mode_par(theme: String) -> void:
	_save(31, {"theme": theme})
	await _boot()
	main._play_level(30)
	await get_tree().create_timer(0.6).timeout
	main.elapsed = 9999.0
	while not main.board.locked:
		main.board.hint()
	main.hints_used = 0
	while not main.win.visible:
		await get_tree().process_frame
	await _shot("m5_par_results", 2.6)


func _mode_themes(_theme: String) -> void:
	for th in ["night", "mint", "sakura"]:
		_save(31, {"theme": th})
		await _boot()
		await _shot("m5_theme_%s_home" % th, 1.2)
		main._open_daily()
		await _shot("m5_theme_%s_daily" % th, 0.8)
		main.queue_free()
		await get_tree().process_frame


func _mode_map(theme: String) -> void:
	_save(31, {"theme": theme})
	await _boot()
	await _shot("m5_home", 1.2)
	main._open_levels()
	await _shot("m5_map", 1.4)
