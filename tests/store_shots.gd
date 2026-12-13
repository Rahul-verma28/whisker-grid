extends Node
## Captures the raw screens for the Play Store listing into res://store/raw_shots/ :
##   Godot --path . --resolution 1080x1920 res://tests/store_shots.tscn
## then frame them with captions:  python tools/make_store_art.py shots
## Uses its own save file and deletes it afterwards.

var main: Control


func _ready() -> void:
	get_window().unresizable = false
	get_window().size = Vector2i(1080, 1920)
	get_window().position = Vector2i(0, 0)
	# a script error would abort _run, so never leave a game window behind
	get_tree().create_timer(150.0, true, false, true).timeout.connect(func():
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))
		get_tree().quit(1))
	_run.call_deferred()


func _shot(name: String, wait := 0.6) -> void:
	await get_tree().create_timer(wait, true, false, true).timeout
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://store/raw_shots"))
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("res://store/raw_shots/%s.png" % name))
	print("saved ", name, " ", img.get_size())


func _seed(level: int, extra := {}) -> void:
	var d := Time.get_date_dict_from_system()
	var stars := {}
	for i in range(1, level):
		stars[str(i)] = 3 if i % 4 != 2 else 2
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "level", level)
	cfg.set_value("progress", "score", extra.get("coins", 1480))
	cfg.set_value("progress", "stars", stars)
	cfg.set_value("progress", "owned", extra.get("owned", ["cat", "dog"]))
	cfg.set_value("progress", "selected", extra.get("selected", "cat"))
	cfg.set_value("progress", "gift_date", "%04d-%02d-%02d" % [d.year, d.month, d.day])   # no gift toast
	for k in extra.get("progress", {}):
		cfg.set_value("progress", k, extra["progress"][k])
	cfg.set_value("settings", "theme", extra.get("theme", "cream"))
	cfg.set_value("settings", "music", false)
	cfg.set_value("settings", "rules_seen", true)
	cfg.set_value("settings", "tutorial_done", true)
	cfg.save("user://save.cfg")


func _boot() -> void:
	if is_instance_valid(main):
		main.queue_free()
		await get_tree().process_frame
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	if not main.is_booted:
		await main.booted
	await get_tree().create_timer(0.6).timeout


## Marks some empty cells with X and places the first `cats` friends, like a game in progress.
func _half_solve(b: Board, cats: int) -> void:
	for r in b.n:
		for c in b.n:
			var i := r * b.n + c
			if c != int(b.solution[r]) and (r + c) % 3 == 0:
				b._set_cell(i, Board.MARK)
	b._commit()
	for r in cats:
		b.try_cat(r * b.n + int(b.solution[r]))


func _run() -> void:
	# 1. the board, mid-game
	_seed(46, {"selected": "cat"})
	await _boot()
	main._play_level(45)
	await get_tree().create_timer(0.8).timeout
	_half_solve(main.board, 4)
	await get_tree().create_timer(1.8).timeout
	main.board.try_cat(4 * main.board.n + int(main.board.solution[4]))
	main.elapsed = 72.0
	await _shot("1_board", 0.5)

	# 2. a hint that teaches a trick (level 69: two colours share two rows)
	_seed(70, {"selected": "cat"})
	await _boot()
	main._play_level(69)
	await get_tree().create_timer(0.8).timeout
	for k in main.board.n:
		var h := HintCoach.find(main.board)
		var t := str(h["text"])
		if t.contains("only have room") or t.contains("only fit in the same") or t.contains("would block"):
			main.hints = 5
			main._on_hint()
			await _shot("2_hint", 1.4)
			break
		main.board.hint()
		await get_tree().create_timer(0.3).timeout
	main.elapsed = 131.0

	# 3. the level map
	_seed(31)
	await _boot()
	main._open_levels()
	await _shot("3_levels", 1.4)

	# 4. a 3-star win
	main._play_level(14)
	await get_tree().create_timer(0.6).timeout
	main.elapsed = 48.0
	while not main.board.locked:
		main.board.hint()
	main.hints_used = 0
	while not main.win.visible:
		await get_tree().process_frame
	await _shot("4_win", 3.2)

	# 5. a new friend joins
	_seed(23, {"owned": ["cat", "dog"], "coins": 1400})
	await _boot()
	main._open_shop("bunny")
	await get_tree().create_timer(0.8).timeout
	main.shop._on_action()
	var reveal: UnlockReveal = main.get_children().filter(func(n): return n is UnlockReveal)[0]
	while reveal._t < 3.4:
		await get_tree().process_frame
	await _shot("5_friends", 0.0)
	reveal.close()

	# 6. the daily puzzle calendar with a streak
	var hist := []
	for k in [1, 2, 3, 4, 5, 8, 9, 12, 13, 14, 15]:
		hist.append(DailyScreen.shift(DailyScreen.today(), -k))
	_seed(31, {"progress": {"daily_history": hist, "best_streak": 5}})
	await _boot()
	main._open_daily()
	await _shot("6_daily", 1.2)

	# 7. Starry Night theme with Biscuit the dog
	_seed(53, {"theme": "night", "selected": "dog"})
	await _boot()
	main._play_level(52)
	await get_tree().create_timer(0.8).timeout
	_half_solve(main.board, 3)
	main.elapsed = 95.0
	await _shot("7_night", 1.6)

	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))
	get_tree().quit()
