extends Node
## Visual QA for the gameplay screen at phone resolution. Saves to build/preview/game_*.png
##   Godot --path . --resolution 1080x1920 res://tests/game_qa.tscn [-- night]

var main: Control


func _ready() -> void:
	get_window().size = Vector2i(1080, 1920)
	_run.call_deferred()


func _shot(name: String, wait: float) -> void:
	await get_tree().create_timer(wait, true, false, true).timeout
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://build/preview/game_%s.png" % name))


func _run() -> void:
	var night := OS.get_cmdline_user_args().has("night")
	var d := Time.get_date_dict_from_system()
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "level", 30)
	cfg.set_value("progress", "score", 1240)
	cfg.set_value("progress", "gift_date", "%04d-%02d-%02d" % [d.year, d.month, d.day])
	cfg.set_value("settings", "theme", "night" if night else "cream")
	cfg.set_value("settings", "music", false)
	cfg.set_value("settings", "rules_seen", true)
	cfg.save("user://save.cfg")
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	await main.booted
	await get_tree().create_timer(0.8).timeout
	main._play_level(28)
	var b: Board = main.board
	await get_tree().create_timer(0.8).timeout
	for r in 2:
		b.try_cat(r * b.n + int(b.solution[r]))
	await get_tree().create_timer(1.4).timeout
	await _shot("idle", 0.1)
	b.try_cat(2 * b.n + int(b.solution[2]))
	await _shot("place", 0.16)
	await get_tree().create_timer(1.2).timeout
	var wrong := -1
	for i in b.n * b.n:
		if b.state[i] == Board.EMPTY:
			wrong = i
			break
	if wrong >= 0:
		b.try_cat(wrong)
		await _shot("mistake", 0.12)
	await get_tree().create_timer(1.2).timeout
	main._on_hint()
	await _shot("hint", 0.6)
	await get_tree().create_timer(1.5).timeout
	if not night:
		main._show_rules()
		await _shot("rules", 0.7)
		main.rules_sheet.close()
		await get_tree().create_timer(0.5).timeout
		while not b.locked:
			b.hint()
		await _shot("solve_slowmo", 0.2)
		await _shot("win_stars", 2.3)
		await _shot("win_coins", 0.9)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))
	get_tree().quit()
