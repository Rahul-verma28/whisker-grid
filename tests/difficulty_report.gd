extends SceneTree
## Prints each campaign level's size, rating, label and whether it is a spike:
##   Godot --headless --path . --script res://tests/difficulty_report.gd


func _initialize() -> void:
	for lvl in range(1, PuzzleGenerator.LEVEL_COUNT + 1):
		var p := PuzzleGenerator.campaign_level(lvl)
		var r := PuzzleRater.rate(p["size"], p["regions"])
		print("level %3d  %dx%d  rating %.2f  %-6s %s  %s" % [lvl, p["size"], p["size"],
			PuzzleGenerator.rating(r, p["size"]), p.get("label", ""), "SPIKE" if p.get("spike", false) else "", r["uses"]])
	quit()
