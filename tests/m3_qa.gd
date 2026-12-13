extends Node
## Visual QA for M3 screens at phone resolution -> build/preview/m3_*.png
##   Godot --path . --resolution 1080x1920 res://tests/m3_qa.tscn -- <what> [night]

var main: Control


func _ready() -> void:
	get_window().size = Vector2i(1080, 1920)
	_run.call_deferred()


func _shot(name: String, wait: float) -> void:
	await get_tree().create_timer(wait, true, false, true).timeout
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://build/preview/m3_%s.png" % name))


func _save(lv: int, extra := {}) -> void:
	var d := Time.get_date_dict_from_system()
	var cfg := ConfigFile.new()
	var st := {}
	for i in range(1, lv):
		st[str(i)] = 1 + (i * 7) % 3
	cfg.set_value("progress", "level", lv)
	cfg.set_value("progress", "score", 1240)
	cfg.set_value("progress", "stars", st)
	cfg.set_value("progress", "owned", extra.get("owned", ["cat"]))
	cfg.set_value("progress", "gift_date", "%04d-%02d-%02d" % [d.year, d.month, d.day])
	cfg.set_value("settings", "theme", extra.get("theme", "cream"))
	cfg.set_value("settings", "music", false)
	cfg.set_value("settings", "rules_seen", true)
	cfg.set_value("settings", "tutorial_done", extra.get("tutorial_done", true))
	cfg.save("user://save.cfg")


func _boot() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var what: String = args[0] if args.size() > 0 else "map"
	var theme := "night" if args.has("night") else "cream"
	match what:
		"map":
			_save(12, {"theme": theme})
			_boot()
			await get_tree().create_timer(2.5).timeout
			main._open_levels()
			await _shot("map_w1", 1.2)
			main.level_map.center_on(27, false)
			await _shot("map_w2", 0.3)
			main.level_map.center_on(41, false)
			await _shot("map_w3", 0.3)
			main.level_map.center_on(62, false)
			await _shot("map_w4", 0.3)
			main.level_map.center_on(97, false)
			await _shot("map_w5", 0.3)
		"home":
			_save(23, {"theme": theme, "owned": ["cat", "dog"]})
			_boot()
			await _shot("home" + ("_night" if theme == "night" else ""), 3.0)
		"splash":
			_save(5)
			_boot()
			await _shot("splash_a", 0.35)
			await _shot("splash_b", 0.6)
		"tutorial":
			_save(1, {"tutorial_done": false})
			_boot()
			await _shot("tut_1", 3.2)
			var tut = main.tutorial
			tut._debug_do_step()
			await _shot("tut_2", 1.2)
			tut._debug_do_step()
			await _shot("tut_3", 1.6)
			tut._debug_do_step()
			await _shot("tut_4", 1.6)
			tut._debug_do_step()
			await _shot("tut_5", 1.6)
			tut._debug_do_step()
			await _shot("tut_done", 2.0)
		"results":
			_save(9)
			_boot()
			await get_tree().create_timer(2.5).timeout
			main._play_level(9)
			await get_tree().create_timer(0.8).timeout
			main.mistakes = 1
			var b: Board = main.board
			while not b.locked:
				b.hint()
			await _shot("results", 3.6)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))
	get_tree().quit()
