class_name PuzzleRater
extends RefCounted
## Solves a puzzle the way a person would and rates it by the techniques it needs.
## It never guesses: if human logic gets stuck, the puzzle is rated STUCK.
##
## Techniques, easiest first (the solver always tries the easiest one that makes progress):
##   SINGLE   - a row, column or colour has only one possible cell left: the friend goes there.
##   LINE     - a colour fits only in one row/column, so the rest of that line is ruled out
##              (or a row/column only has cells of one colour, so the rest of that colour is out).
##   TOUCH    - a cell would rule out every remaining spot of some row/column/colour
##              (usually because friends can't touch), so it can't hold a friend.
##   PAIR     - two colours only fit in two rows (or columns), so those rows are theirs. And back.
##   TRIPLE   - the same with three or four colours/lines.
##   STUCK    - none of the above helps: would need guessing.
##
##   var r := PuzzleRater.rate(n, regions)
##   r.tier       -> hardest technique used (0..5)
##   r.score      -> effort: sum of technique weights over every step
##   r.solved     -> true if logic alone finds every friend
##   r.uses       -> {"single": 7, "line": 3, ...}

enum { SINGLE, LINE, TOUCH, PAIR, TRIPLE, STUCK }
const NAMES := ["single", "line", "touch", "pair", "triple", "stuck"]
const WEIGHTS := [1, 2, 4, 7, 11, 0]
const LABELS := ["Easy", "Easy", "Medium", "Hard", "Expert", "Expert"]

var n := 0
var regions: Array = []
var cand: Array = []           # bool per cell: could still hold a friend
var placed: Array = []         # cells holding a friend
var _row_done: Array = []
var _col_done: Array = []
var _reg_done: Array = []
var _blocks: Array = []        # per cell: cells it rules out
var last_step := {}            # {"tech": int, "cells": [...] (placed or removed), "groups": [...] }


static func rate(size: int, regs: Array) -> Dictionary:
	var r := PuzzleRater.new(size, regs)
	return r.run()


func _init(size: int, regs: Array) -> void:
	n = size
	regions = regs
	cand.resize(n * n)
	cand.fill(true)
	for arr in [_row_done, _col_done, _reg_done]:
		arr.resize(n)
		arr.fill(false)
	_blocks.resize(n * n)
	for i in n * n:
		var out: Array = []
		var r := i / n
		var c := i % n
		for j in n * n:
			if j == i:
				continue
			var rj := j / n
			var cj := j % n
			if rj == r or cj == c or regions[j] == regions[i] or (absi(rj - r) <= 1 and absi(cj - c) <= 1):
				out.append(j)
		_blocks[i] = out


## Starts from a part-solved board: these cells already hold friends.
func preset(cells: Array) -> void:
	for i in cells:
		_place(i)


func run(max_steps := 400) -> Dictionary:
	var uses := {}
	var tier := 0
	var score := 0
	var steps := 0
	while placed.size() < n and steps < max_steps:
		steps += 1
		var t := step()
		if t < 0:
			break
		if t == STUCK:
			tier = STUCK
			break
		tier = maxi(tier, t)
		score += WEIGHTS[t]
		uses[NAMES[t]] = int(uses.get(NAMES[t], 0)) + 1
	var solved := placed.size() == n
	return {"tier": tier if solved else STUCK, "score": score, "solved": solved, "uses": uses,
		"label": LABELS[tier if solved else STUCK], "placed": placed.duplicate()}


## Applies the easiest technique that makes progress. Returns its tier, STUCK, or -1 on a contradiction.
func step() -> int:
	var s := _single()
	if s != 0:
		return SINGLE if s > 0 else -1
	if _line():
		return LINE
	if _touch():
		return TOUCH
	var k := _sets()
	if k == 2:
		return PAIR
	if k >= 3:
		return TRIPLE
	return STUCK


# ---------------------------------------------------------------- bookkeeping

func _place(i: int) -> void:
	placed.append(i)
	cand[i] = false
	_row_done[i / n] = true
	_col_done[i % n] = true
	_reg_done[regions[i]] = true
	for j in _blocks[i]:
		cand[j] = false


func _row_cells(r: int) -> Array:
	return range(r * n, r * n + n)


func _col_cells(c: int) -> Array:
	return range(c, n * n, n)


func _reg_cells(g: int) -> Array:
	var out: Array = []
	for i in n * n:
		if regions[i] == g:
			out.append(i)
	return out


## Every unfinished group as [kind, index, live cells].
func _open_groups() -> Array:
	var out: Array = []
	for r in n:
		if not _row_done[r]:
			out.append(["row", r, _row_cells(r).filter(func(i): return cand[i])])
	for c in n:
		if not _col_done[c]:
			out.append(["col", c, _col_cells(c).filter(func(i): return cand[i])])
	for g in n:
		if not _reg_done[g]:
			out.append(["color", g, _reg_cells(g).filter(func(i): return cand[i])])
	return out


static func _bits(m: int) -> int:
	var c := 0
	while m:
		m &= m - 1
		c += 1
	return c


# ---------------------------------------------------------------- techniques

## 1 = placed a friend, 0 = nothing to do, -1 = a group has no cells left (contradiction).
func _single() -> int:
	for g in _open_groups():
		var live: Array = g[2]
		if live.is_empty():
			return -1
		if live.size() == 1:
			_place(live[0])
			last_step = {"tech": SINGLE, "cells": [live[0]], "groups": [[g[0], g[1]]]}
			return 1
	return 0


func _remove(cells: Array) -> Array:
	var out: Array = []
	for i in cells:
		if cand[i]:
			cand[i] = false
			out.append(i)
	return out


func _line() -> bool:
	for g in n:
		if _reg_done[g]:
			continue
		var live: Array = _reg_cells(g).filter(func(i): return cand[i])
		var rows := 0
		var cols := 0
		for i in live:
			rows |= 1 << (i / n)
			cols |= 1 << (i % n)
		if _bits(rows) == 1:
			var r: int = live[0] / n
			var gone := _remove(_row_cells(r).filter(func(i): return regions[i] != g))
			if gone.size() > 0:
				last_step = {"tech": LINE, "cells": gone, "groups": [["color", g], ["row", r]]}
				return true
		if _bits(cols) == 1:
			var c: int = live[0] % n
			var gone := _remove(_col_cells(c).filter(func(i): return regions[i] != g))
			if gone.size() > 0:
				last_step = {"tech": LINE, "cells": gone, "groups": [["color", g], ["col", c]]}
				return true
	for kind in ["row", "col"]:
		for k in n:
			if (kind == "row" and _row_done[k]) or (kind == "col" and _col_done[k]):
				continue
			var line := _row_cells(k) if kind == "row" else _col_cells(k)
			var live: Array = line.filter(func(i): return cand[i])
			var regs := {}
			for i in live:
				regs[regions[i]] = true
			if regs.size() == 1:
				var g: int = regs.keys()[0]
				var gone := _remove(_reg_cells(g).filter(func(i): return not line.has(i)))
				if gone.size() > 0:
					last_step = {"tech": LINE, "cells": gone, "groups": [[kind, k], ["color", g]]}
					return true
	return false


func _touch() -> bool:
	var groups := _open_groups()
	for x in n * n:
		if not cand[x]:
			continue
		var blocked := {}
		for j in _blocks[x]:
			blocked[j] = true
		for g in groups:
			var live: Array = g[2]
			if live.has(x) or live.is_empty():
				continue
			var all_blocked := true
			for i in live:
				if not blocked.has(i):
					all_blocked = false
					break
			if all_blocked:
				cand[x] = false
				last_step = {"tech": TOUCH, "cells": [x], "groups": [[g[0], g[1]]]}
				return true
	return false


## k colours squeezed into k rows (or columns), or k rows squeezed into k colours.
## Returns the k used (2..4), or 0 when nothing changes.
func _sets() -> int:
	var open_regs: Array = []
	var reg_rows := {}
	var reg_cols := {}
	for g in n:
		if _reg_done[g]:
			continue
		open_regs.append(g)
		var rm := 0
		var cm := 0
		for i in _reg_cells(g):
			if cand[i]:
				rm |= 1 << (i / n)
				cm |= 1 << (i % n)
		reg_rows[g] = rm
		reg_cols[g] = cm
	var open_rows: Array = range(n).filter(func(r): return not _row_done[r])
	var open_cols: Array = range(n).filter(func(c): return not _col_done[c])
	var line_regs := {}
	for r in open_rows:
		var m := 0
		for i in _row_cells(r):
			if cand[i]:
				m |= 1 << regions[i]
		line_regs["r%d" % r] = m
	for c in open_cols:
		var m := 0
		for i in _col_cells(c):
			if cand[i]:
				m |= 1 << regions[i]
		line_regs["c%d" % c] = m
	for k in range(2, 5):
		if k >= open_regs.size():
			break
		for combo in _combos(open_regs, k):
			for axis in ["row", "col"]:
				var m := 0
				for g in combo:
					m |= reg_rows[g] if axis == "row" else reg_cols[g]
				if _bits(m) != k:
					continue
				var gone: Array = []
				for i in n * n:
					var line := (i / n) if axis == "row" else (i % n)
					if cand[i] and (m >> line) & 1 and not combo.has(regions[i]):
						gone.append(i)
				gone = _remove(gone)
				if gone.size() > 0:
					last_step = {"tech": PAIR if k == 2 else TRIPLE, "cells": gone,
						"groups": combo.map(func(g): return ["color", g]), "axis": axis, "lines": m}
					return k
		for axis in ["row", "col"]:
			var lines: Array = open_rows if axis == "row" else open_cols
			if k >= lines.size():
				continue
			for combo in _combos(lines, k):
				var m := 0
				for l in combo:
					m |= line_regs[("r%d" if axis == "row" else "c%d") % l]
				if _bits(m) != k:
					continue
				var gone: Array = []
				for i in n * n:
					var line := (i / n) if axis == "row" else (i % n)
					if cand[i] and (m >> regions[i]) & 1 and not combo.has(line):
						gone.append(i)
				gone = _remove(gone)
				if gone.size() > 0:
					last_step = {"tech": PAIR if k == 2 else TRIPLE, "cells": gone,
						"groups": combo.map(func(l): return [axis, l]), "regions_mask": m}
					return k
	return 0


static func _combos(items: Array, k: int) -> Array:
	var out: Array = []
	_combo_rec(items, k, 0, [], out)
	return out


static func _combo_rec(items: Array, k: int, start: int, cur: Array, out: Array) -> void:
	if cur.size() == k:
		out.append(cur.duplicate())
		return
	for i in range(start, items.size()):
		cur.append(items[i])
		_combo_rec(items, k, i + 1, cur, out)
		cur.pop_back()
