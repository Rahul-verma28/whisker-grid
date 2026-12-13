extends Node
## QA: renders Mochi on the home stage at full phone resolution, idle + mid-reactions.
func _ready() -> void:
	get_window().size = Vector2i(1080, 1920)
	_run.call_deferred()

func _shot(name: String, wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://build/preview/%s.png" % name))

func _run() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "gift_date", "%04d-%02d-%02d" % [Time.get_date_dict_from_system().year, Time.get_date_dict_from_system().month, Time.get_date_dict_from_system().day])
	cfg.set_value("settings", "music", false)
	cfg.save("user://save.cfg")
	var main: Control = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child(main)
	await _shot("stage_idle", 1.6)
	main.stage_view.look_at_screen(Vector2(0.9, 0.3))
	await _shot("stage_look", 0.8)
	main.stage_view.stop_looking()
	main.stage_view.set_mood("happy")
	await _shot("stage_happy", 0.5)
	main.stage_view.set_mood("idle")
	main.stage_view.play("surprised")
	await _shot("stage_surprised", 0.35)
	await get_tree().create_timer(0.8).timeout
	main.stage_view.play("wave")
	await _shot("stage_wave", 0.55)
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://save.cfg"))
	get_tree().quit()
