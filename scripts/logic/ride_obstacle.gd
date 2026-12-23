class_name RideObstacle
extends RefCounted
## The obstacle lab's question (issue #26): can riders read the openings at speed? Each row they
## came to, passed clean, clipped or fallen at. The recording has no contacts, so a touch of the
## screen is derived: something other than the rider's own speed moved them, or took their speed.
## Softer than about 1 m/s into the surface, a touch stays under the recording's rounding.

const CLEAN := "clean"
const CLIPPED := "clipped"
const FELL := RideLab.FELL

const _BUMP := 0.005  ## metres off the speed's own way; the rounding alone makes 0.002
const _KEYS := SourceMove.AIR_ACCEL * SourceMove.AIR_CAP  ## m/s², the most the keys give
const _NEAR := 0.05  ## metres from the screen that still count as at it
const _SILL := 0.05  ## metres over the floor: a landing higher up is on the screen
const _LISTED := 3  ## touches at one row told one by one


## Every try at a row, in order: its `lane`, `how` it went (or how the run ended there), the `speed`
## over the ground at the lip (on the straight, at the screen), whether they were going `back`,
## whether they got `past` the screen, whether rows are `missing` there, and whether they `touched`
## it: then the speed `before` the first touch, the lowest on any touch, `after`, and `where` the
## first was. A clean way back is no try, nor is a look over the edge.
static func tries(trail: RideTrail, lab: RideLab) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for run in lab.runs(trail):
		var here: Array[Dictionary] = []
		for lane in _rows_of(lab, run):
			here.append_array(_tries_at(trail, lab, run, lane))
		here.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["row"] < b["row"])
		found.append_array(here)
	return found


## The falls that were into no row's void: which end of the floor each went off.
static func other_falls(trail: RideTrail, lab: RideLab) -> Array[String]:
	var found: Array[String] = []
	for run in lab.runs(trail):
		var down := lab.went_down(trail, run)
		var rows := _rows_of(lab, run)
		if down < 0 or rows.any(func(lane: Dictionary) -> bool: return _is_over(trail, lane, down)):
			continue
		var is_behind := rows.all(
			func(lane: Dictionary) -> bool: return trail.at(down).z > lane["near"])
		found.append("start" if is_behind else "end")
	return found


## The rows the run's start leads to.
static func _rows_of(lab: RideLab, run: Dictionary) -> Array[Dictionary]:
	return lab.lanes.filter(
		func(lane: Dictionary) -> bool: return lane["x"] == lab.stations[run["start"]].x)


## Is the rider over the row's void, between its two lips?
static func _is_over(trail: RideTrail, lane: Dictionary, row: int) -> bool:
	return lane["void"] and trail.at(row).z < lane["near"] and trail.at(row).z > lane["far"]


static func _tries_at(
	trail: RideTrail, lab: RideLab, run: Dictionary, lane: Dictionary
) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var down := lab.went_down(trail, run)
	var reach: float = lane["depth"] + lab.radius + _NEAR
	var side := 1 if trail.at(run["from"]).z > lane["z"] else -1
	var now := {}
	for row in range(run["from"] + 1, run["to"] + 1):
		var at := 0  # under the floor there is no way out
		if down < 0 or row < down:
			at = _side(trail, lab, lane, row)
		elif now.is_empty() and not _is_over(trail, lane, row):
			break
		if now.is_empty():
			if at == side:
				continue
			now = {
				"lane": lane, "row": row, "speed": trail.speed(row), "back": side < 0,
				"past": false, "missing": false, "touched": false, "how": "",
			}
		if _is_touched(trail, row, lane, lab):
			if not now["touched"]:
				now.merge({
					"touched": true, "before": trail.speed(row - 1), "after": INF,
					"where": _where(lab, lane, trail.at(row)),
				}, true)
			now["after"] = minf(now["after"], trail.speed(row))
		var z: float = trail.at(row).z - lane["z"]
		var last_z: float = trail.at(row - 1).z - lane["z"]
		if trail.seconds(row - 1, row) * Engine.physics_ticks_per_second > 1.5:
			now["missing"] = now["missing"] or minf(z, last_z) < reach and maxf(z, last_z) > -reach
		if down < 0 or row <= down:
			now["past"] = z * side < -reach
		var stands: bool = not lane["void"] or trail.table.number("on_floor", row) > 0.0
		if at == -side and stands:
			side = at
			if now["touched"] or not now["back"]:
				now["how"] = CLIPPED if now["touched"] else CLEAN
				found.append(now)
			now = {}
		elif at == side and not now["touched"]:
			now = {}
		elif at == side and now["back"] and stands:
			now["how"] = CLIPPED
			found.append(now)
			now = {}
	if now.is_empty():
		return found
	if down >= 0 and _is_over(trail, lane, down):
		now["how"] = FELL
	elif now["touched"]:
		now["how"] = CLIPPED
	elif not now["back"]:
		now["how"] = run["how"]
	if now["how"]:
		found.append(now)
	return found


## Before the row (1), past it (−1) or at it (0): over its void, or on the straight at its screen.
## Standing on a lip, the rider's middle may be a little over the edge.
static func _side(trail: RideTrail, lab: RideLab, lane: Dictionary, row: int) -> int:
	var z := trail.at(row).z
	var past: float = lane["depth"] + lab.radius + _NEAR
	if lane["void"]:
		past = -lab.radius if trail.table.number("on_floor", row) > 0.0 else 0.0
	return 1 if z >= lane["near"] + past else -1 if z <= lane["far"] - past else 0


## How far the rider was from fitting through the nearest opening.
static func _where(lab: RideLab, lane: Dictionary, at: Vector3) -> String:
	var best := Vector2(INF, INF)
	for opening: Dictionary in lane["openings"]:
		var beside: float = maxf(opening["x0"] + lab.radius - at.x, at.x - opening["x1"] + lab.radius)
		var under: float = opening["y0"] - at.y
		var over: float = at.y + lab.height - opening["y1"]
		var off := Vector2(maxf(beside, 0.0), under if under > 0.0 else -maxf(over, 0.0))
		best = off if off.length() < best.length() else best
	if best.length() < 0.05:
		return "at an opening's edge"
	if best.x >= absf(best.y):
		return "%.1f m beside an opening" % best.x
	return "%.1f m %s an opening" % [absf(best.y), "under" if best.y > 0.0 else "over"]


## Did something other than the rider's own speed move them in the tick that ended on `row`? In
## free flight a tick's way is exactly its speed. A landing on a flat floor only stops the fall, so
## there only the way over the ground counts. Nor do rows that are missing say how the speed
## changed in them: then a hop may hide there, and the keys may have bent the way.
static func is_bumped(trail: RideTrail, row: int) -> bool:
	var velocity := Vector3(
		trail.table.number("vx", row), trail.table.number("vy", row), trail.table.number("vz", row))
	var off := trail.at(row) - trail.at(row - 1) - velocity * trail.seconds(row - 1, row)
	var lost := trail.seconds(row - 1, row) - 1.0 / Engine.physics_ticks_per_second
	if trail.table.number("on_floor", row) > 0.0 or lost > _BUMP / 100.0:
		off.y = 0.0
	return off.length() > _BUMP + _KEYS * lost * trail.seconds(row - 1, row)


static func lines(trail: RideTrail, lab: RideLab) -> Array[String]:
	var all := tries(trail, lab)
	var others := other_falls(trail, lab)
	var said: Array[String] = []
	if all.is_empty():
		said.append("The openings: no row reached.")
	else:
		said = _rows(all, lab)
	if not others.is_empty():
		var ends := PackedStringArray()
		for end: String in ["start", "end"]:
			if end in others:
				ends.append("%d off the %s of the floor" % [others.count(end), end])
		said.append("Falls at no row: %s." % ", ".join(ends))
	var missing := all.filter(
		func(one: Dictionary) -> bool: return one["missing"] and not one["touched"]).size()
	if missing > 0:
		said.append("Rows are missing at the screen in %d of these tries: a touch there would not show."
			% missing)
	if _of(all, CLIPPED).size() + _of(all, FELL).size() > 0:
		said.append("Why does not show: a misread opening and a failed jump look the same.")
	return said


static func _rows(all: Array, lab: RideLab) -> Array[String]:
	var rows: Array[String] = []
	var clean: Array[String] = []
	var reached := 0
	for lane in lab.lanes:
		var here := all.filter(func(one: Dictionary) -> bool: return one["lane"] == lane)
		if here.is_empty():
			continue
		reached += 1
		var row := "%s %s" % [lane["label"], "over the void" if lane["void"] else "on the straight"]
		var passed := _of(here, CLEAN)
		if passed.size() == here.size():
			clean.append("%s (%d, %s)" % [row, passed.size(), _speeds(passed)])
		else:
			rows.append("%s: %s." % [row, ", ".join(_parts(here))])
	var counts: Array[String] = []
	for how: String in [CLEAN, CLIPPED, FELL]:
		if not _of(all, how).is_empty():
			counts.append("%d %s" % [_of(all, how).size(), how])
	var hit := _of(all, FELL).filter(func(one: Dictionary) -> bool: return one["touched"]).size()
	if hit > 0:
		counts[-1] += " (%d touched the screen)" % hit
	var rest := _unfinished(all)
	if rest > 0:
		counts.append("%d not finished" % rest)
	var said: Array[String] = ["The openings: %d %s at %d %s: %s." % [
		all.size(), "try" if all.size() == 1 else "tries", reached,
		"row" if reached == 1 else "rows", ", ".join(counts),
	]]
	said.append_array(rows)
	if not clean.is_empty():
		said.append("Clean every time: %s." % ", ".join(clean))
	return said


## Is the rider against the row's screen on this tick? The straight's side walls run up to it, so
## there a bump alone may be the wall; what costs speed along the lane never is.
static func _is_touched(trail: RideTrail, row: int, lane: Dictionary, lab: RideLab) -> bool:
	var at := trail.at(row)
	if absf(at.z - lane["z"]) > lane["depth"] + lab.radius + _NEAR:
		return false
	if trail.table.number("on_floor", row) > 0.0 and at.y > _SILL:
		return true
	var shed := absf(trail.table.number("vz", row) - trail.table.number("vz", row - 1))
	if shed > _KEYS * trail.seconds(row - 1, row) + 0.01:
		return true
	var at_wall: bool = absf(at.x - lane["x"]) >= lane["wall"] - lab.radius - _NEAR
	return is_bumped(trail, row) and not at_wall


static func _of(all: Array, how: String) -> Array:
	return all.filter(func(one: Dictionary) -> bool: return one["how"] == how)


static func _unfinished(some: Array) -> int:
	return some.size() - [CLEAN, CLIPPED, FELL].reduce(
		func(total: int, how: String) -> int: return total + _of(some, how).size(), 0)


static func _parts(here: Array) -> Array[String]:
	var parts: Array[String] = []
	var passed := _of(here, CLEAN)
	if not passed.is_empty():
		parts.append("%d clean (%s)" % [passed.size(), _speeds(passed)])
	for back: bool in [false, true]:
		var going := " going back" if back else ""
		var ways := here.filter(func(one: Dictionary) -> bool: return one["back"] == back)
		var clipped := _of(ways, CLIPPED)
		if not clipped.is_empty():
			parts.append("%d clipped%s (%s)" % [clipped.size(), going, _losses(clipped)])
			var held := clipped.filter(func(one: Dictionary) -> bool: return not one["past"]).size()
			if held > 0:
				parts.append("never past it" if held == clipped.size() else "%d of them never past it" % held)
		var fell := _of(ways, FELL)
		var hit := fell.filter(func(one: Dictionary) -> bool: return one["touched"])
		if not hit.is_empty():
			parts.append("%d fell%s (%s at the edge, %s)" % [
				hit.size(), going, _speeds(hit), _losses(hit, " on the screen")])
		for past: bool in [false, true]:
			var missed := fell.filter(func(one: Dictionary) -> bool:
				return not one["touched"] and one["past"] == past)
			if not missed.is_empty():
				parts.append("%d fell%s (%s at the edge, never touched the screen%s)" % [
					missed.size(), going, _speeds(missed), ", past it" if past else ""])
	if _unfinished(here) > 0:
		parts.append("%d not finished" % _unfinished(here))
	return parts


## Each touch: the speed before and after, and where; the average where a list would run long.
static func _losses(touched: Array, on := "") -> String:
	if touched.size() <= _LISTED:
		return "; ".join(touched.map(func(one: Dictionary) -> String:
			return "%.1f to %.1f m/s%s, %s" % [one["before"], one["after"], on, one["where"]]))
	var sum := func(key: String) -> float:
		return touched.reduce(func(total: float, one: Dictionary) -> float: return total + one[key], 0.0)
	return "%.1f to %.1f m/s%s on average" % [
		sum.call("before") / touched.size(), sum.call("after") / touched.size(), on]


static func _speeds(some: Array) -> String:
	var speeds := some.map(func(one: Dictionary) -> float: return one["speed"])
	var low := "%.1f" % speeds.min()
	var high := "%.1f" % speeds.max()
	return "%s m/s" % low if low == high else "between %s and %s m/s" % [low, high]
