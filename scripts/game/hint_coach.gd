class_name HintCoach
extends RefCounted
## Picks a hint the player can learn from, and explains the deduction in plain words.
## It reasons only from friends already placed (the player's own ✕ marks might be wrong).
##
##   var h := HintCoach.find(board)   # {"idx": cell, "text": "Only one spot left in this column!", "group": [...]}


static func find(board: Board) -> Dictionary:
	var n := board.n
	var live := []
	live.resize(n * n)
	for i in n * n:
		live[i] = board.state[i] != Board.CAT and not _blocked(board, i)
	var groups := _groups(board)
	# 1. a row / column / colour with exactly one possible cell left
	var best := {}
	for g in groups:
		if _has_friend(board, g["cells"]):
			continue
		var spots: Array = g["cells"].filter(func(i): return live[i])
		if spots.size() == 1:
			var idx: int = spots[0]
			var text := "Only one spot left in this %s!" % g["name"]
			if g["kind"] == "color":
				text = "The %s area has only one spot left. That's where the friend hides!" % g["name"]
			return {"idx": idx, "text": text, "group": g["cells"]}
		if best.is_empty() or spots.size() < best["count"]:
			best = {"group": g, "count": spots.size()}
	# 2. a colour squeezed into one row or column: everything else on that line is ruled out
	for g in groups:
		if g["kind"] != "color" or _has_friend(board, g["cells"]):
			continue
		var spots: Array = g["cells"].filter(func(i): return live[i])
		var rows := {}
		var cols := {}
		for i in spots:
			rows[i / n] = true
			cols[i % n] = true
		if spots.size() > 1 and (rows.size() == 1 or cols.size() == 1):
			var idx := _solution_in(board, g["cells"])
			var line := ("row %d" % (rows.keys()[0] + 1)) if rows.size() == 1 else ("column %d" % (cols.keys()[0] + 1))
			return {"idx": idx, "group": g["cells"],
				"text": "The %s area only fits in %s, so no other colour can use that line. This is its spot!" % [g["name"], line]}
	# 3. a harder trick: let the human-logic solver find the next friend and explain the trick it needed
	var taught := _teach(board)
	if not taught.is_empty():
		return taught
	# 4. fall back to the tightest group and explain why this spot is the one that works
	var g2: Dictionary = best.get("group", groups[0])
	var idx2 := _solution_in(board, g2["cells"])
	return {"idx": idx2, "group": g2["cells"],
		"text": "This %s has just %d spots left. Only this one keeps every other colour possible." % [g2["name"], best.get("count", 2)]}


static func _teach(board: Board) -> Dictionary:
	var n := board.n
	var r := PuzzleRater.new(n, board.regions)
	var placed: Array = []
	for i in n * n:
		if board.state[i] == Board.CAT:
			placed.append(i)
	r.preset(placed)
	var hardest := -1
	var trick := {}
	for _s in 80:
		var t := r.step()
		if t < 0 or t == PuzzleRater.STUCK:
			return {}
		if t != PuzzleRater.SINGLE:
			if t > hardest:
				hardest = t
				trick = r.last_step.duplicate(true)
			continue
		var idx: int = r.last_step["cells"][0]
		if hardest < 0 or board.state[idx] == Board.CAT:
			continue
		var cells: Array = []
		for g in trick.get("groups", []):
			cells.append_array(_cells_of(board, g[0], g[1]))
		return {"idx": idx, "group": cells, "text": _explain(board, hardest, trick)}
	return {}


static func _cells_of(board: Board, kind: String, k: int) -> Array:
	var n := board.n
	if kind == "row":
		return range(k * n, k * n + n)
	if kind == "col":
		return range(k, n * n, n)
	var out: Array = []
	for i in n * n:
		if board.regions[i] == k:
			out.append(i)
	return out


static func _group_word(board: Board, g: Array) -> String:
	if g[0] == "color":
		return "the %s area" % color_name(board.region_color(g[1]))
	return "%s %d" % ["row" if g[0] == "row" else "column", int(g[1]) + 1]


static func _cap(t: String) -> String:
	return t.substr(0, 1).to_upper() + t.substr(1)


static func _explain(board: Board, tech: int, trick: Dictionary) -> String:
	var groups: Array = trick.get("groups", [])
	match tech:
		PuzzleRater.LINE:
			return "%s only fits inside %s, so nothing else can go there. That leaves one spot right here!" % [
				_cap(_group_word(board, groups[0])), _group_word(board, groups[1])]
		PuzzleRater.TOUCH:
			return "A friend in some cells would block every spot %s has left, so those cells are out. That leaves this one!" % \
				_group_word(board, groups[0])
		PuzzleRater.PAIR, PuzzleRater.TRIPLE:
			var names: Array = groups.map(func(g): return _group_word(board, g))
			var count := "two" if groups.size() == 2 else ("three" if groups.size() == 3 else "four")
			if groups[0][0] == "color":
				var axis := "rows" if trick.get("axis", "row") == "row" else "columns"
				return "%s only fit in the same %s %s, so those %s are theirs. That leaves this spot!" % [
					_cap(" and ".join(names)), count, axis, axis]
			return "%s only have room for the same %s colours, so those colours stay there. That leaves this spot!" % [
				_cap(" and ".join(names)), count]
	return "Only this spot keeps every row, column and colour possible."


static func _blocked(board: Board, idx: int) -> bool:
	var n := board.n
	var r := idx / n
	var c := idx % n
	for i in n * n:
		if board.state[i] != Board.CAT:
			continue
		var ri := i / n
		var ci := i % n
		if ri == r or ci == c or board.regions[i] == board.regions[idx] or (absi(ri - r) <= 1 and absi(ci - c) <= 1):
			return true
	return false


static func _groups(board: Board) -> Array:
	var n := board.n
	var out := []
	for g in n:
		var cells := []
		for i in n * n:
			if board.regions[i] == g:
				cells.append(i)
		out.append({"kind": "color", "name": color_name(board.region_color(g)), "cells": cells})
	for r in n:
		out.append({"kind": "row", "name": "row", "cells": range(r * n, r * n + n)})
	for c in n:
		out.append({"kind": "col", "name": "column", "cells": range(c, n * n, n)})
	return out


static func _has_friend(board: Board, cells: Array) -> bool:
	for i in cells:
		if board.state[i] == Board.CAT:
			return true
	return false


static func _solution_in(board: Board, cells: Array) -> int:
	for i in cells:
		if int(board.solution[i / board.n]) == i % board.n:
			return i
	return cells[0]


## Friendly colour word for a region colour (hue based, works for every theme).
static func color_name(c: Color) -> String:
	if c.s < 0.18:
		return "grey"
	var h := c.h * 360.0
	if h < 22.0 or h >= 345.0:
		return "coral"
	if h < 42.0:
		return "orange" if c.s > 0.45 else "sand"
	if h < 62.0:
		return "yellow"
	if h < 95.0:
		return "lime"
	if h < 160.0:
		return "green"
	if h < 195.0:
		return "teal"
	if h < 240.0:
		return "blue"
	if h < 265.0:
		return "periwinkle"
	if h < 300.0:
		return "purple"
	return "pink"
