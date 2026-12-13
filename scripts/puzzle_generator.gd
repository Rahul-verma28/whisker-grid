class_name PuzzleGenerator
extends RefCounted
## Generates "hidden cats" puzzles:
##   an N x N grid split into N coloured regions, with exactly one cat per
##   row, column and region, and no two cats touching (diagonals included).
## Puzzles are deterministic per level (seeded) and almost always have a
## single unique solution.

var n: int = 5
var rng := RandomNumberGenerator.new()


const LEVEL_COUNT := 100
## [size, first level, last level] for the 100-level campaign.
const BANDS := [[4, 1, 5], [5, 6, 12], [6, 13, 22], [7, 23, 36], [8, 37, 54], [9, 55, 76], [10, 77, 100]]

static var _levels: Array = []


## The pre-built campaign level (1..100), loaded from assets/levels.json.
static func campaign_level(level: int) -> Dictionary:
	if _levels.is_empty():
		var f := FileAccess.open("res://assets/levels.json", FileAccess.READ)
		if f:
			_levels = JSON.parse_string(f.get_as_text())
	if level >= 1 and level <= _levels.size():
		var d: Dictionary = _levels[level - 1].duplicate(true)
		d["size"] = int(d["size"])
		d["regions"] = d["regions"].map(func(v): return int(v))
		d["solution"] = d["solution"].map(func(v): return int(v))
		return d
	return PuzzleGenerator.new().generate_level(level)


## Difficulty curve, in PuzzleRater "rating" units (see rating()): 0 = only singles,
## 1 = colour-in-one-line, 2 = touching logic, 3 = pairs, 4 = triples. Within a tier the
## fraction grows with how many steps the puzzle needs.
## [start, end] of the gentle base line for each board size.
const CURVE := {4: [0.1, 0.1], 5: [0.3, 1.2], 6: [0.8, 1.6], 7: [1.2, 2.0], 8: [1.5, 2.4], 9: [1.9, 2.7], 10: [2.2, 3.0]}
const SPIKE := 0.9
## Generous "par" times per board size (seconds), scaled a little by difficulty: beat it for 3 stars.
const PAR := {4: 60, 5: 90, 6: 150, 7: 210, 8: 300, 9: 420, 10: 540}


## Saw-tooth: inside each size band every third level is a harder "spike" followed by two
## gentler breathers. The last level of every world is always a spike (a little boss level).
static func is_spike(level: int) -> bool:
	if level <= 5:
		return false
	if Worlds.is_world_end(level):
		return true
	# a world's last level is its own spike, so the levels on either side of it stay gentle
	if Worlds.is_world_end(level - 1) or Worlds.is_world_end(level + 1):
		return false
	return (level - band_for_level(level)[1]) % 3 == 2


static func target_rating(level: int) -> float:
	if level >= LEVEL_COUNT:
		return 4.3
	var b := band_for_level(level)
	var c: Array = CURVE[b[0]]
	var t := lerpf(c[0], c[1], progress_in_band(level))
	return t + (SPIKE if is_spike(level) else 0.0)


## One number for how hard a rated puzzle is (99 if logic alone can't solve it).
static func rating(r: Dictionary, size: int) -> float:
	if not r.get("solved", false):
		return 99.0
	return float(r["tier"]) + minf(float(r["score"]) / (size * 6.0), 0.95)


static func label_for(value: float) -> String:
	if value < 1.6:
		return "Easy"
	if value < 2.6:
		return "Medium"
	if value < 3.4:
		return "Hard"
	return "Expert"


static func par_seconds(size: int, value: float) -> float:
	return float(PAR.get(size, 600)) * (0.85 + 0.15 * clampf(value, 0.0, 4.5))


static func band_for_level(level: int) -> Array:
	for b in BANDS:
		if level <= b[2]:
			return b
	return BANDS[-1]


static func size_for_level(level: int) -> int:
	return band_for_level(level)[0]


## 0.0 at the start of a size band (easiest) -> 1.0 at its end (hardest).
static func progress_in_band(level: int) -> float:
	var b := band_for_level(level)
	return clampf(float(level - b[1]) / maxf(1.0, b[2] - b[1]), 0.0, 1.0)


## Fallback for levels past the pre-built campaign: a rated puzzle near the curve.
func generate_level(level: int) -> Dictionary:
	return generate_rated(size_for_level(level), level * 7919 + 17, target_rating(level), 6)


## Tries up to `tries` puzzles and returns the one whose rating is closest to `target`,
## never one that needs guessing (unless every try did). Adds "rating", "tier", "label".
func generate_rated(size: int, seed_value: int, target: float, tries: int) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for k in tries:
		var p := generate(size, seed_value + k * 104729)
		if p.is_empty():
			continue
		var r := PuzzleRater.rate(size, p["regions"])
		var v := PuzzleGenerator.rating(r, size)
		var d := absf(v - target) + (50.0 if v >= 99.0 else 0.0)
		if d < best_d:
			best_d = d
			best = p
			best["rating"] = v
			best["tier"] = r["tier"]
			best["label"] = PuzzleGenerator.label_for(v)
		if d < 0.15:
			break
	return best


func generate(size: int, seed_value: int) -> Dictionary:
	n = size
	rng.seed = seed_value
	var best: Dictionary = {}
	var best_count: int = 1 << 30
	for _attempt in 30:
		var sol: Array = _random_solution()
		if sol.is_empty():
			continue
		var regions: Array = _grow_regions(sol)
		var count: int = _make_unique(regions, sol)
		if count < best_count:
			best_count = count
			best = {"size": n, "regions": regions, "solution": sol}
		if count == 1:
			break
	return best


# ---------------------------------------------------------------- solution

func _shuffled_range(count: int) -> Array:
	var a: Array = range(count)
	for i in range(count - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t
	return a


func _random_solution() -> Array:
	var cols: Array = []
	var used: Array = []
	used.resize(n)
	used.fill(false)
	if _place(0, cols, used):
		return cols
	return []


func _place(r: int, cols: Array, used: Array) -> bool:
	if r == n:
		return true
	for c in _shuffled_range(n):
		if used[c]:
			continue
		if r > 0 and absi(c - int(cols[r - 1])) <= 1:
			continue
		cols.append(c)
		used[c] = true
		if _place(r + 1, cols, used):
			return true
		cols.pop_back()
		used[c] = false
	return false


# ---------------------------------------------------------------- regions

func _neighbors4(idx: int) -> Array:
	var r: int = idx / n
	var c: int = idx % n
	var out: Array = []
	if r > 0: out.append(idx - n)
	if r < n - 1: out.append(idx + n)
	if c > 0: out.append(idx - 1)
	if c < n - 1: out.append(idx + 1)
	return out


func _grow_regions(sol: Array) -> Array:
	var regions: Array = []
	regions.resize(n * n)
	regions.fill(-1)
	var assigned: Array = []
	for r in n:
		var idx: int = r * n + int(sol[r])
		regions[idx] = r
		assigned.append(idx)
	# Random growth: picking a random already-coloured cell means big regions
	# grow faster, giving the uneven shapes that make puzzles interesting.
	while assigned.size() < n * n:
		var from: int = assigned[rng.randi_range(0, assigned.size() - 1)]
		var nb: Array = _neighbors4(from)
		var to: int = nb[rng.randi_range(0, nb.size() - 1)]
		if regions[to] == -1:
			regions[to] = regions[from]
			assigned.append(to)
	return regions


func _region_connected_without(regions: Array, region: int, removed: int) -> bool:
	var cells: Array = []
	for i in n * n:
		if regions[i] == region and i != removed:
			cells.append(i)
	if cells.is_empty():
		return false
	var seen := {cells[0]: true}
	var stack: Array = [cells[0]]
	while not stack.is_empty():
		var cur: int = stack.pop_back()
		for nb in _neighbors4(cur):
			if nb != removed and regions[nb] == region and not seen.has(nb):
				seen[nb] = true
				stack.append(nb)
	return seen.size() == cells.size()


## Repeatedly finds an alternative solution and breaks it by moving one of its
## cats' cells into a neighbouring region. Returns the final solution count
## (1 = unique, 2 = still ambiguous).
func _make_unique(regions: Array, sol: Array) -> int:
	for _iter in 80:
		var sols: Array = solve(regions, 2)
		if sols.size() <= 1:
			return sols.size()
		var alt: Array = sols[0] if sols[0] != sol else sols[1]
		var fixed := false
		for r in _shuffled_range(n):
			if int(alt[r]) == int(sol[r]):
				continue
			var idx: int = r * n + int(alt[r])
			var own: int = regions[idx]
			if not _region_connected_without(regions, own, idx):
				continue
			for nb in _neighbors4(idx):
				if regions[nb] != own:
					regions[idx] = regions[nb]
					fixed = true
					break
			if fixed:
				break
		if not fixed:
			return 2
	return solve(regions, 2).size()


# ---------------------------------------------------------------- solver

## Returns up to `limit` solutions (each an Array of column-per-row).
func solve(regions: Array, limit: int) -> Array:
	var out: Array = []
	var cols: Array = []
	var used_c: Array = []
	used_c.resize(n)
	used_c.fill(false)
	var used_r: Array = []
	used_r.resize(n)
	used_r.fill(false)
	_solve_row(0, regions, cols, used_c, used_r, out, limit)
	return out


func _solve_row(r: int, regions: Array, cols: Array, used_c: Array, used_r: Array, out: Array, limit: int) -> void:
	if out.size() >= limit:
		return
	if r == n:
		out.append(cols.duplicate())
		return
	for c in n:
		if used_c[c]:
			continue
		if r > 0 and absi(c - int(cols[r - 1])) <= 1:
			continue
		var reg: int = regions[r * n + c]
		if used_r[reg]:
			continue
		cols.append(c)
		used_c[c] = true
		used_r[reg] = true
		_solve_row(r + 1, regions, cols, used_c, used_r, out, limit)
		cols.pop_back()
		used_c[c] = false
		used_r[reg] = false
		if out.size() >= limit:
			return
