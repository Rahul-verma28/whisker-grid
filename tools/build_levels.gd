extends SceneTree
## Pre-builds the 100 campaign levels into res://assets/levels.json.
##   Godot --headless --path . --script res://tools/build_levels.gd
## For every level it generates candidates with exactly one solution, solves each with human
## logic (PuzzleRater), throws away any that would need guessing, and keeps the one closest
## to that level's place on the saw-tooth difficulty curve (PuzzleGenerator.target_rating).
## To rebuild only some levels and keep the rest, list them after "--":
##   Godot --headless --path . --script res://tools/build_levels.gd -- 21 39 79

const OUT := "res://assets/levels.json"


func _initialize() -> void:
	var gen := PuzzleGenerator.new()
	var levels: Array = []
	var seen := {}
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.is_valid_int():
			only.append(int(a))
	var old: Array = []
	if not only.is_empty():
		old = JSON.parse_string(FileAccess.get_file_as_string(OUT))
		for i in old.size():
			if not only.has(i + 1):
				seen[str(old[i]["regions"])] = true
	var t0 := Time.get_ticks_msec()
	for level in range(1, PuzzleGenerator.LEVEL_COUNT + 1):
		if not only.is_empty() and not only.has(level):
			var keep: Dictionary = old[level - 1]
			keep["spike"] = PuzzleGenerator.is_spike(level)
			levels.append(keep)
			continue
		var size := PuzzleGenerator.size_for_level(level)
		var target := PuzzleGenerator.target_rating(level)
		var best: Dictionary = {}
		var best_d := INF
		var tried := 0
		for k in 40:
			var p := gen.generate(size, level * 7919 + 17 + k * 104729)
			if p.is_empty() or seen.has(str(p["regions"])):
				continue
			gen.n = size
			if gen.solve(p["regions"], 2).size() != 1:
				continue
			tried += 1
			var r := PuzzleRater.rate(size, p["regions"])
			if not r["solved"]:
				continue
			var v := PuzzleGenerator.rating(r, size)
			var d := absf(v - target)
			if d < best_d:
				best_d = d
				best = {"size": size, "regions": p["regions"], "solution": p["solution"],
					"rating": snappedf(v, 0.01), "tier": r["tier"], "label": PuzzleGenerator.label_for(v),
					"spike": PuzzleGenerator.is_spike(level)}
			if d < 0.12:
				break
		seen[str(best["regions"])] = true
		levels.append(best)
		print("level %3d  %2dx%-2d  target %.2f  got %.2f  %-6s %s  (%d tried, %.0fs)" % [level, size, size, target,
			best["rating"], best["label"], "SPIKE" if best["spike"] else "", tried, (Time.get_ticks_msec() - t0) / 1000.0])
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(levels))
	f.close()
	print("saved ", OUT)
	quit()
