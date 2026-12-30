class_name RideGate
extends RefCounted
## How each try at a gate lab lane went, on the blocks jump by jump (issue #26). A recording can't
## tell what the rider saw: whether they read the far blocks in time, or clicked the target when no
## block was landed on.

const CROSSED := "crossed"

const UNTOLD := "Where no block was landed on, it can't tell whether the target was clicked."
const _MISSED := "missed"
const _CUT_OFF := "cut off"
const _LIP := 1.0  ## metres before the lip that are still "off the lip"


## Every run that crossed its lane's approach line and left the near floor, so stepping past a lane
## with N or P is no try, nor is standing at the edge.
## Its `lane` (`RideLab.lanes`), `how` it went (CROSSED, FELL also when the rider started over on the
## way down, or as `RideLab.runs()` says), the row they went `down` on (or −1) and, on a blocks lane,
## its `stops` and how the last jump off them `ended`. `row` is where the run ends.
static func tries(trail: RideTrail, lab: RideLab) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for run in lab.runs(trail):
		for lane in lab.lanes:
			if lane["label"] == run["start"] and _reaches(trail, run, lane["line"], false):
				var stops := stops(trail, run, lane)
				# Behind a wall there is floor; past a void they have to come down on it. On the far
				# floor's very edge they stand a little short of it.
				var over := _reaches(trail, run, lane["far"], lane["kind"] != "retract") or stops.any(
					func(stop: Dictionary) -> bool: return stop["at"] > lane["blocks"].size())
				var down := lab.went_down(trail, run)
				if not over and down < 0 and _is_staying(trail, run, lane, stops, lab.radius):
					continue
				found.append({
					"lane": lane, "how": CROSSED if over else RideLab.FELL if down >= 0 else run["how"],
					"row": run["to"], "down": down, "stops": stops,
					"ended": last_jump(trail, lab, lane, stops, run["to"], down),
				})
	return found


static func lines(trail: RideTrail, lab: RideLab) -> Array[String]:
	var all := tries(trail, lab)
	var said: Array[String] = [_headline(all)]
	for lane in lab.lanes:
		var here := all.filter(func(one: Dictionary) -> bool: return one["lane"] == lane)
		if here.is_empty():
			continue
		said.append("%s: %s." % [lane["label"], counts(here)])
		if lane["kind"] == "blocks":
			said[-1] += " %s." % jumps(here)
			for i in here.size():
				said.append("  Try %d %s: %s." % [i + 1, here[i]["how"], path(trail, lab, here[i])])
	if all.any(func(one: Dictionary) -> bool:
			return one["ended"] == _MISSED and (one["stops"] as Array).size() == 1):
		said.append(UNTOLD)
	return said


## Did they never get off the near floor for good? A closed wall holds the rider there, so it can't
## tell there. A jump out over the lip and back again is no more than a look.
static func _is_staying(
	trail: RideTrail, run: Dictionary, lane: Dictionary, stops: Array, radius: float
) -> bool:
	if lane["kind"] == "retract" or stops.size() > 1:
		return false
	var edge: float = lane["lip"] - radius
	return trail.at(run["to"]).z >= edge and not _reaches(trail, run, edge - 0.001, true)


static func _reaches(trail: RideTrail, run: Dictionary, z: float, standing: bool) -> bool:
	for i in range(run["from"], run["to"] + 1):
		if trail.at(i).z <= z and (not standing or trail.table.number("on_floor", i) > 0.0):
			return true
	return false


## The boxes there are to land on, in the lane's order: the near floor, the blocks, the far floor.
static func _boxes(lane: Dictionary) -> Array:
	return [lane["start"]] + lane["blocks"] + [lane["floor"]]


## Where the rider touched down, hops on one block as one stop: `at` 0 for the near floor, then the
## blocks from 1, then the far floor. How long they `stood` there, first touch to last, the speed
## they went `off` at (−1 if they never did), whether they `jumped`, and the row they `left` on.
## Empty for a lane without blocks.
static func stops(trail: RideTrail, run: Dictionary, lane: Dictionary) -> Array[Dictionary]:
	var on_floor := trail.table.numbers("on_floor")
	if lane["kind"] != "blocks":
		return []
	var names := _boxes(lane)
	var stops: Array[Dictionary] = []
	var since := 0
	for landing in trail.landings:
		var row: int = landing["row"]
		var at := names.find(landing["box"])
		if row < run["from"] or row > run["to"] or at < 0:
			continue
		if stops.is_empty() or stops[-1]["at"] != at:
			stops.append({"at": at})
			since = row
		while row < run["to"] and on_floor[row + 1] > 0.0:
			row += 1
		var gone: bool = row < run["to"]
		stops[-1].merge({
			"stood": trail.seconds(since, row), "off": trail.speed(row + 1) if gone else -1.0,
			"jumped": gone and trail.table.number("vy", row + 1) > 0.0, "left": row + 1,
		}, true)
	return stops


## What became of a jump that nothing was landed on after: they went down, or the run stopped with
## the rider still over the tops. "" for a hop on the spot or off the outer end of either floor.
static func last_jump(
	trail: RideTrail, lab: RideLab, lane: Dictionary, stops: Array, row: int, down: int
) -> String:
	if stops.is_empty() or not stops[-1]["jumped"]:
		return ""
	var at := trail.at(down if down >= 0 else row)
	if at.z >= lane["lip"] or at.z <= lane["far"]:
		return ""
	if down >= 0:
		return _MISSED
	return "" if _past(lab, _boxes(lane)[stops[-1]["at"]], at) == Vector2.ZERO else _CUT_OFF


static func _headline(all: Array[Dictionary]) -> String:
	if not all.any(func(one: Dictionary) -> bool: return one["lane"]["kind"] == "blocks"):
		return "No try at the stepping blocks, the lanes the question is about."
	return "%s. A recording can't tell whether the far blocks were read in time." % jumps(all)


## Every jump from one box that came down on another, or on none. A step off the edge is none.
static func jumps(all: Array) -> String:
	var landed := 0
	var over := 0
	var back := 0
	for one: Dictionary in all:
		var stops: Array = one["stops"]
		for i in range(1, stops.size()):
			if stops[i - 1]["jumped"]:
				landed += 1
				over += int(absi(stops[i]["at"] - stops[i - 1]["at"]) > 1)
				back += int(stops[i]["at"] < stops[i - 1]["at"])
	var ended := all.map(func(one: Dictionary) -> String: return one["ended"])
	var jumps := landed + ended.count(_MISSED)
	var said := "%d of %s landed" % [landed, RideLaps.amount(jumps, "jump")]
	var cut := ended.count(_CUT_OFF)
	if jumps == 0:
		return "%s at the blocks, cut off in the air" % RideLaps.amount(cut, "jump") if cut > 0 \
			else "No jump at the blocks"
	if over > 0:
		said += ", %d of them over a block" % over
	if back > 0:
		said += ", %d of them going back" % back
	if cut > 0:
		said += ", %d more cut off in the air" % cut
	return said


static func counts(here: Array) -> String:
	var ends := {CROSSED: 0}
	for one: Dictionary in here:
		ends[one["how"]] = ends.get(one["how"], 0) + 1
	var said := "1 try" if here.size() == 1 else "%d tries" % here.size()
	for how: String in ends:
		said += ", %d %s" % [ends[how], how]
	return said


## With `paces`, a block also says whether it was hopped off or walked on.
static func path(trail: RideTrail, lab: RideLab, one: Dictionary, paces := false) -> String:
	var said := PackedStringArray()
	var stops: Array = one["stops"]
	var lane: Dictionary = one["lane"]
	var fall := _fall(trail, lab, one) if one["down"] >= 0 and not stops.is_empty() else ""
	for i in stops.size():
		var stop: Dictionary = stops[i]
		var off: String = "off" if stop["jumped"] else "stepped off"
		if i > 0 or stop["off"] < 0.0:
			said.append(_reached(stops, i, lane["blocks"].size() + 1, paces))
		if stop["at"] > lane["blocks"].size() or stop["off"] < 0.0:
			continue
		if stop["at"] > 0:
			said[-1] = said[-1].left(-1) + ", %s at %.1f)" % [off, stop["off"]]
		elif i == stops.size() - 1 and trail.at(one["down"] if fall else one["row"]).z > lane["lip"]:
			continue  # a hop on the near floor, or a fall that says it all
		else:
			var short: float = trail.at(stop["left"] - 1).z - lane["lip"]
			said.append("%s %s at %.1f m/s" % [
				off, "%.1f m before the lip" % short if short > _LIP else "the lip", stop["off"]])
	if fall:
		said.append(fall if said.is_empty() else "then " + fall)
	elif one["ended"] == _CUT_OFF:
		said.append("then still in the air")
	return ", ".join(said)


## The stop, with the blocks they went over on the way to it.
static func _reached(stops: Array, i: int, far: int, paces: bool) -> String:
	var at: int = stops[i]["at"]
	var from: int = stops[i - 1]["at"] if i > 0 else at
	var said := named(at, far)
	if at > 0 and at < far:
		var stood := " (%.1f s)" % stops[i]["stood"]
		if paces and stops[i]["jumped"]:
			stood = " (hopped on)" if is_hop(stops[i]) else " (%.1f s with steps)" % stops[i]["stood"]
		said += stood
	if at < from:
		return "back on " + said
	if at - from == 2:
		return "over block %d to %s" % [from + 1, said]
	return said if at - from < 2 else "over blocks %d%s to %s" % [
		from + 1, " and %d" % (at - 1) if at - from == 3 else " to %d" % (at - 1), said]


## Off again within a tick or two of landing.
static func is_hop(stop: Dictionary) -> bool:
	return stop["stood"] < 1.5 / 120.0


static func named(at: int, far: int) -> String:
	return "the near floor" if at == 0 else "the far floor" if at == far else "block %d" % at


## Where the rider went down, against the boxes on either side of that place.
static func _fall(trail: RideTrail, lab: RideLab, one: Dictionary) -> String:
	var at := trail.at(one["down"])
	var boxes := _boxes(one["lane"])
	var far := boxes.size() - 1
	var last: int = one["stops"][-1]["at"]
	if _past(lab, boxes[0], at).y > 0.0:
		return "off the back of the near floor at %.1f m/s" % one["stops"][-1]["off"]
	if _past(lab, boxes[far], at).y < 0.0:
		return "off the end of the far floor"
	var k := far  # the last box that starts before the place they went down at
	while _past(lab, boxes[k], at).y > 0.0:
		k -= 1
	var past := _past(lab, boxes[k], at)
	if past == Vector2.ZERO:
		return "through %s, not out yet" % named(k, far)
	if past.y == 0.0:
		return "%.1f m beside %s" % [past.x, named(k, far)]
	var to_next := "%.1f m short of %s" % [_past(lab, boxes[k + 1], at).y, named(k + 1, far)]
	if last == k:
		return to_next
	if last < k:
		return "%.1f m past %s and %s" % [-past.y, named(k, far), to_next]
	return "%.1f m short of %s, going back" % [-past.y, named(k, far)]


## How far `at` lies outside a box: x beside it, y short of it (negative: past it).
static func _past(lab: RideLab, box_name: String, at: Vector3) -> Vector2:
	var box := lab.place.box_named(box_name)
	var off: Vector3 = at - box["center"]
	var half: Vector3 = box["size"] / 2.0
	return Vector2(maxf(absf(off.x) - half.x, 0.0), off.z - clampf(off.z, -half.z, half.z))
