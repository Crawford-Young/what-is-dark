class_name RideSurf
extends RefCounted
## The surf lab's question (issue #26): are the rounded joins better to ride than the sharp ones?
## Each run past a lane's first join, finished or not, with its speed in and out and its time off
## the ramp, and each sharp lane beside the rounded one of the same angle and entry speed.

const FINISHED := "finished"
const FLOWN := "flew over the last ramp"  ## past the last lip, but never on the ramp before it
const FELL := RideLab.FELL
const BROKEN_OFF := "broken off"  ## stopped while still on the ramp: neither finished nor fallen
const SHORT := "fell before the first join"

const _UNDER := 0.5  ## metres the feet may be under the face and still count as on the lane
const _CREST := 1.0  ## metres past a join where the capsule may still be touching it
const _FREE := 0.005  ## m/s a tick: free fall within the recording's rounding; a face slows it by 0.08 or more


## Every run that came to a lane's first join, or fell before it: its `lane` and `how` it went. From
## the join on also the last `ramp` it touched (1 is the way in), the speed `in` at the middle of the
## join, the speed `out` at the last lip (0 when it never got there), the seconds `off` the ramps
## from the join on, and how many of the later ramps it flew `over` without a touch.
## A lane left earlier without a fall (N on the way to another) is no run.
static func tries(trail: RideTrail, lab: RideLab) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for run in lab.runs(trail):
		var on := lab.lanes.filter(
			func(lane: Dictionary) -> bool: return lane["label"] == run["start"])
		if on.is_empty():
			continue
		var lane: Dictionary = on[0]
		var join: Dictionary = lane["joins"][0]
		var into := _last_before(trail, run, lane, (join["from"] + join["to"]) / 2.0)
		var end := _last_before(trail, run, lane, (lane["spine"][-1] as Vector3).z)
		var is_off := end < 0 and _over(trail.at(run["to"]), lane) < -_UNDER
		var touched := _touched(trail, run, lane)
		var last: int = touched["last"]
		var ridden: Dictionary = touched["ridden"]
		if is_off and trail.at(last).z > join["from"] + _CREST:
			found.append({"lane": lane, "how": SHORT})
			continue
		if into < 0 and not is_off:
			continue
		var ramps: int = lane["joins"].size() + 1
		var one := {
			"lane": lane, "how": FELL if is_off else BROKEN_OFF, "ramp": touched["ramp"],
			"in": _speed(trail, into if into >= 0 else last), "out": 0.0, "off": 0.0,
			"over": range(2, ramps + 1).filter(func(i: int) -> bool: return not ridden.has(i)).size(),
		}
		if end >= 0:
			one["how"] = FINISHED if ridden.has(ramps) else FLOWN
			one["out"] = _speed(trail, end)
		var to: int = end if end >= 0 else run["to"]
		for row in range(run["from"] + 1, to + 1):
			if trail.at(row).z < join["from"] and _is_free(trail, row):
				one["off"] += trail.seconds(row - 1, row)
		found.append(one)
	return found


static func lines(trail: RideTrail, lab: RideLab) -> Array[String]:
	var all := tries(trail, lab)
	var short := _of(all, SHORT).size()
	var past := all.filter(func(one: Dictionary) -> bool: return one["how"] != SHORT)
	var said: Array[String] = []
	if past.is_empty():
		said.append("The joins: no run reached one.")
	else:
		said.append_array(_compared(past, lab))
	if short > 0:
		said.append("%d %s before the first join." % [short, "run fell" if short == 1 else "runs fell"])
	if _ended(past) > 0:
		said.append("Speeds here include the falling speed, so they read higher than the lab's own display.")
	if not past.is_empty():
		said.append("Why does not show: steering off the face and being thrown off by a join look the same.")
	return said


## The answer over every pair of lanes with a finish or a fall both ways, then the lanes themselves.
static func _compared(past: Array, lab: RideLab) -> Array[String]:
	var pairs: Array[String] = []
	var alone: Array[String] = []
	var open: Array[String] = []  # ridden both ways, but a side has no run that came to its own end
	var better := {1: 0, -1: 0, 0: 0}  # which finished the larger share: rounded, sharp, neither
	var gained: Array[float] = []
	var longer_off: Array[float] = []
	for lane in lab.lanes:
		var label: String = lane["label"]
		if "R-" in label:
			continue
		var both: Array[Array] = []
		for name: String in [label, label.replace("-", "R-")]:
			var here := past.filter(func(one: Dictionary) -> bool: return one["lane"]["label"] == name)
			if not here.is_empty():
				both.append(here)
		var words := both.map(_words)
		if both.size() < 2:
			alone.append_array(words)
			continue
		if both.any(func(here: Array) -> bool: return _ended(here) == 0):
			open.append("; ".join(words) + ".")
			continue
		pairs.append("; ".join(words) + ".")
		var shares := both.map(
			func(here: Array) -> float: return float(_of(here, FINISHED).size()) / _ended(here))
		better[int(signf(shares[1] - shares[0]))] += 1
		var sharp := _of(both[0], FINISHED)
		var rounded := _of(both[1], FINISHED)
		if not sharp.is_empty() and not rounded.is_empty():
			gained.append(
				_mean(rounded, "out") - _mean(rounded, "in") - _mean(sharp, "out") + _mean(sharp, "in"))
			longer_off.append(_mean(rounded, "off") - _mean(sharp, "off"))
	var said: Array[String] = []
	if pairs.is_empty():
		said.append("The joins: none to compare yet.")
	else:
		var often := ", finished as often either way"
		if better[0] < pairs.size():
			often = ". Rounded finished more often on %d, sharp on %d" % [better[1], better[-1]]
			if better[0] > 0:
				often += ", both the same on %d" % better[0]
		said.append("The joins: %s compared, sharp against rounded%s." % [_pairs(pairs.size(), "lane "), often])
	if not gained.is_empty():
		said.append("Where both finished (%s), rounded gained %s and was off the ramp %s." % [
			_pairs(gained.size()), _more("%.1f m/s", _average(gained), "as much"),
			_more("%.2f s", _average(longer_off), "as long")])
	said.append_array(pairs)
	if not open.is_empty():
		said.append("Both kinds ridden, but one or both always broken off: %s" % " ".join(open))
	if not alone.is_empty():
		said.append("One kind only: %s." % "; ".join(alone))
	return said


## One lane: how many of its runs finished, and the averages of those that did.
static func _words(here: Array) -> String:
	var finished := _of(here, FINISHED)
	var parts: Array[String] = []
	if _ended(here) > 0:
		parts.append("%d of %d finished" % [finished.size(), _ended(here)])
	var flown := _of(here, FLOWN)
	if not flown.is_empty():
		parts.append("%d %s" % [flown.size(), FLOWN])
	var fell := _of(here, FELL)
	if not fell.is_empty():
		var ramps := {}
		for one: Dictionary in fell:
			ramps[one["ramp"]] = true
		var which := ramps.keys()
		which.sort()
		parts.append("%d fell (off ramp%s %s of %d)" % [
			fell.size(), "" if which.size() == 1 else "s", ", ".join(which), _later(here) + 1])
	if _ended(here) < here.size():
		parts.append("%d broken off" % (here.size() - _ended(here)))
	if not finished.is_empty():
		parts.append("%.1f m/s in, %.1f out, %.2f s off the ramp" % [
			_mean(finished, "in"), _mean(finished, "out"), _mean(finished, "off")])
	elif _ended(here) > 0:
		parts.append("%.1f m/s in" % _mean(flown + fell, "in"))
	var over := 0
	for one: Dictionary in finished + flown:
		over += one["over"]
	if over > 0:
		parts.append("%d of %d later ramps flown over" % [
			over, _later(here) * (finished + flown).size()])
	return "%s %s" % [here[0]["lane"]["label"], ", ".join(parts)]


## How many ramps follow the first join of the lane these runs were on.
static func _later(here: Array) -> int:
	return here[0]["lane"]["joins"].size()


## What a run touched of its lane: which ramps it has `ridden`, by number (1 is the way in), the
## `last` row it touched anything and the `ramp` that was. In a rounded bend, or just past a sharp
## join, where the capsule still leaves the edge, it is on neither ramp yet. A graze of the last lip from
## behind it is nothing.
static func _touched(trail: RideTrail, run: Dictionary, lane: Dictionary) -> Dictionary:
	var end: float = lane["spine"][-1].z
	var found := {"ridden": {}, "last": run["from"], "ramp": 1}
	for row in range(run["from"] + 1, run["to"] + 1):
		var at := trail.at(row)
		if at.z <= end:
			break
		if _is_free(trail, row) or _over(at, lane) < -_UNDER:
			continue
		var ramp := 1
		var is_between := false
		for join: Dictionary in lane["joins"]:
			ramp += int(at.z < join["to"] - _CREST)
			is_between = is_between or (at.z < join["from"] and at.z >= join["to"] - _CREST)
		found["last"] = row
		found["ramp"] = ramp
		if not is_between:
			found["ridden"][ramp] = true
	return found


## The last row before the run first passes `z`, or −1 when it never does or was off the lane there.
static func _last_before(trail: RideTrail, run: Dictionary, lane: Dictionary, z: float) -> int:
	for row in range(run["from"] + 1, run["to"] + 1):
		if trail.at(row).z <= z:
			return row - 1 if _over(trail.at(row - 1), lane) >= -_UNDER else -1
	return -1


## How far over the lane's faces a point is, −INF beside them.
static func _over(at: Vector3, lane: Dictionary) -> float:
	var side: Vector3 = lane["side"]
	var across := absf(at.x - lane["x"])
	if across > side.x:
		return -INF
	var spine: Array[Vector3] = lane["spine"]
	var i := 1
	while i < spine.size() - 1 and at.z < spine[i].z:
		i += 1
	var along := clampf(inverse_lerp(spine[i - 1].z, spine[i].z, at.z), 0.0, 1.0)
	return at.y - lerpf(spine[i - 1].y, spine[i].y, along) + across * side.y / side.x


## Did nothing but gravity change the rider's fall in the tick that ended on `row`?
static func _is_free(trail: RideTrail, row: int) -> bool:
	var fall := trail.table.number("vy", row) - trail.table.number("vy", row - 1)
	return absf(fall + SourceMove.GRAVITY * trail.seconds(row - 1, row)) < _FREE


## The rider's whole speed: on a ramp much of it is downward.
static func _speed(trail: RideTrail, row: int) -> float:
	return Vector2(trail.speed(row), trail.table.number("vy", row)).length()


static func _of(all: Array, how: String) -> Array:
	return all.filter(func(one: Dictionary) -> bool: return one["how"] == how)


## The runs that came to an end of their own: finished, flown or fallen.
static func _ended(here: Array) -> int:
	return here.size() - _of(here, BROKEN_OFF).size()


static func _mean(some: Array, key: String) -> float:
	return _average(some.map(func(one: Dictionary) -> float: return one[key]))


static func _average(values: Array) -> float:
	return values.reduce(func(total: float, value: float) -> float: return total + value, 0.0) / values.size()


static func _pairs(count: int, kind := "") -> String:
	return "%d %spair%s" % [count, kind, "" if count == 1 else "s"]


## "0.9 m/s more", or `same` where the printed number would be 0.
static func _more(format: String, value: float, same: String) -> String:
	var said := format % absf(value)
	return same if said == format % 0.0 else "%s %s" % [said, "more" if value > 0.0 else "less"]
