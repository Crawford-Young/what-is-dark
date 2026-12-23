class_name RideKitchen
extends RefCounted
## The kitchen's own questions (issue #26): is the wall ride over the big gap hard but repeatable,
## do the stairs suit the jump rhythm, and how long riders circle to build speed for the gap.

## The barrier, as `02-kitchen.declarations.json` names it. Its lips are read from the sidecar.
const NEAR := "RugEnd_1"
const FAR := "FloorB_0"
## The objects that are flights of steps, a box per step.
const STAIRS := "Stair"

const BY_WALL := "crossed by wall ride"
const NO_WALL := "crossed without a wall ride"
const TURNED_BACK := "turned back"
const CLIMBED := "climbed"
const LEFT := "left"

const _LEAN := 1.0  ## metres past the lip, above the rug, that are still a hop at the edge, no try
const _LEVEL := 0.01  ## metres between two tops or faces that count as one
## Circling is the way over the ground turning one way for a full turn or more. It ends when the
## rider turns back by more than `_TURN_BACK`, turns less than `_LEAST_TURN` in `_LOOK` seconds,
## slows to a stand or is reset. Its two ends are then set where that rate of turning holds over
## `_EDGE` seconds, so its length is right to about a tenth of a second when they swing into it and
## out of it at once. A slow swing has no sharp end, and is counted from 30° a second on.
const _TURN_BACK := PI / 4.0
const _LEAST_TURN := PI / 12.0
const _LOOK := 0.5
const _EDGE := 0.1


## The gap, which the rider crosses toward −z: `lip` and `landing` are the z of its two edges,
## `left` and `right` the x range of the floor that ends on the lip, `top` that floor's height and
## `low` the far floor's.
static func gap(place: RidePlace) -> Dictionary:
	var near := place.box_named(NEAR)
	var far := place.box_named(FAR)
	var lip := _low(near).z
	var left := INF
	var right := -INF
	for box in place.boxes:
		var same_lip := absf(_low(box).z - lip) < _LEVEL
		if same_lip and absf(_high(box).y - _high(near).y) < _LEVEL:
			left = minf(left, _low(box).x)
			right = maxf(right, _high(box).x)
	return {
		"lip": lip, "landing": _high(far).z, "left": left, "right": right, "low": _high(far).y,
		"top": _high(near).y,
	}


## Every try at the gap: the rider leaves the floor before it and at any time in that flight is over
## the gap, in line with its floors, wherever they went past the lip. Standing at the edge is none,
## and neither is a hop there. `row`, `loop`, `speed` over the ground as they go past the lip
## (standing at the edge first: as they jump; more than once: the last time before it is a try), seconds on the `wall` over
## the gap, `how` it ended, metres `out` past the lip at that moment (turned back: at the most),
## and whether they had `cleared` it: over the far floor, but not down on it.
static func tries(trail: RideTrail) -> Array[Dictionary]:
	var over := gap(trail.place)
	var lip: float = over["lip"]
	var landing: float = over["landing"]
	var on_floor := trail.table.numbers("on_floor")
	var riding := trail.table.numbers("riding")
	var found: Array[Dictionary] = []
	var now := {}
	var next_reset := 0
	var from_rug := false  # they come from the floor before the gap, not back from the far one
	for i in trail.table.size:
		if next_reset < trail.resets.size() and trail.resets[next_reset]["at"] == i:
			_end_try(found, now, trail.resets[next_reset]["kind"], over)
			next_reset += 1
			from_rug = false
		var at := trail.at(i)
		# In line as far out as feet can stand on the far floor.
		var in_line: bool = (
			at.x >= over["left"] - RidePlace.FOOT and at.x <= over["right"] + RidePlace.FOOT
			and at.y >= over["low"] - RidePlace.TOP
		)
		if at.z < lip and in_line and not now.is_empty():
			now["over"] = true
			now["cleared"] = now["cleared"] or at.z <= landing
		if on_floor[i] > 0.0 and trail.feet_on(i) != "":  # nothing stands in the gap
			from_rug = _is_before(trail, i, lip)
			var crossed := BY_WALL if now.get("wall", 0.0) > 0.0 else NO_WALL
			_end_try(found, now, TURNED_BACK if from_rug else crossed, over)
		elif at.z >= lip:
			from_rug = from_rug or in_line
			if not now.get("over", false):
				now.clear()
		elif from_rug and now.is_empty() and on_floor[i] == 0.0:
			now = {
				"row": i, "loop": int(trail.table.number("loop", i)), "speed": trail.speed(i),
				"wall": 0.0, "most": 0.0, "over": in_line, "cleared": false,
			}
		if now.is_empty():
			continue
		now["most"] = maxf(now["most"], lip - at.z)
		now["y"] = at.y
		now["z"] = at.z
		if riding[i] > 0.0 and at.z < lip and at.z > landing:
			now["wall"] += 1.0 / Engine.physics_ticks_per_second
	var cut_short := next_reset < trail.resets.size()
	_end_try(found, now, trail.resets[next_reset]["kind"] if cut_short else RideLaps.UNFINISHED, over)
	return found


## Every go at a flight of steps, from the first step they stand on until they leave it: the
## `first` and `highest` step (from 1) `of` how many, the most steps landed `in_a_row` (each one
## exactly one up from the last), landings `repeated` on the same step or lower, steps `missed`
## on the way up, and `how` it ended. It is climbed once their feet are on a floor as high as its
## last step. Going down it is no try, nor is waiting on a step they were put on; a rider who turns
## round and climbs starts at the step they turned on.
static func climbs(trail: RideTrail) -> Array[Dictionary]:
	var steps := _steps(trail.place)
	var found: Array[Dictionary] = []
	var now := {}
	var next_reset := 0
	var stood := NAN  # the height of the floor they stood on before this one
	for footing in trail.footings:
		var row: int = footing["row"]
		while next_reset < trail.resets.size() and trail.resets[next_reset]["at"] <= row:
			var reset := trail.resets[next_reset]
			_end_climb(trail, found, now, reset["kind"], reset["at"])
			next_reset += 1
			stood = NAN
		var box := trail.place.box_named(footing["box"])
		if box.is_empty():
			continue
		var height := _high(box).y
		var step: Dictionary = steps.get(footing["box"], {})
		if not now.is_empty() and step.get("stair") != now["stair"]:
			_end_climb(trail, found, now, CLIMBED if height >= now["top"] - _LEVEL else LEFT, row)
		var up_by: int = 0 if step.is_empty() or now.is_empty() else step["step"] - now["step"]
		if not step.is_empty() and (now.is_empty() or up_by < 0 and not now["up"]):
			now = step.duplicate()
			now.merge({
				"row": row, "loop": int(trail.table.number("loop", row)), "height": height,
				"first": step["step"], "highest": step["step"], "in_a_row": 1, "run": 1,
				"repeated": 0, "missed": 0, "up": height > stood + _LEVEL,
				"down": height <= stood + _LEVEL,
			})
		elif not step.is_empty():
			now["run"] = now["run"] + 1 if up_by == 1 else 1
			now["repeated"] += 1 if up_by <= 0 else 0
			now["missed"] += maxi(up_by - 1, 0)
			now["in_a_row"] = maxi(now["in_a_row"], now["run"])
			now["highest"] = maxi(now["highest"], step["step"])
			now["step"] = step["step"]
			now["up"] = now["up"] or up_by > 0
		stood = height
	var cut_short := next_reset < trail.resets.size()
	var last: Dictionary = trail.resets[next_reset] if cut_short else {
		"kind": RideLaps.UNFINISHED, "at": trail.table.size
	}
	_end_climb(trail, found, now, last["kind"], last["at"])
	return found


## The longest circling on the floors before the gap, or {}: `seconds`, `turns`, the top `speed`
## over the ground in it, its first `row`, and the number of the try it led to (`before_try`, 0
## when a reset came first or no try followed).
static func circling(trail: RideTrail) -> Dictionary:
	var lip: float = gap(trail.place)["lip"]
	var longest := {}
	for side: float in [1.0, -1.0]:
		var found := _longest_circle(trail, lip, side)
		if found.get("seconds", 0.0) > longest.get("seconds", 0.0):
			longest = found
	if not longest.is_empty():
		longest["before_try"] = _try_after(trail, longest["row"])
	return longest


static func lines(trail: RideTrail) -> Array[String]:
	var said := _gap_lines(trail)
	said.append_array(_stair_lines(trail))
	var circle := circling(trail)
	if circle.is_empty():
		said.append("No circling before the gap.")
	else:
		var led_to: int = circle["before_try"]
		said.append("Longest circling before the gap: %.1f s, %.1f turns, up to %.1f m/s%s." % [
			circle["seconds"], circle["turns"], circle["speed"],
			", before try %d" % led_to if led_to > 0 else ", no try after it",
		])
	said.append_array(RideLaps.lines(trail))
	return said


static func _gap_lines(trail: RideTrail) -> Array[String]:
	var over := gap(trail.place)
	var wide := "The %.0f m gap" % (over["lip"] - over["landing"])
	var all := tries(trail)
	if all.is_empty():
		return ["%s: no tries." % wide]
	var ends := {}
	var past := 0
	for one in all:
		if _is_past(one):
			past += 1
		else:
			ends[one["how"]] = ends.get(one["how"], 0) + 1
	var by_wall: int = ends.get(BY_WALL, 0)
	var without: int = ends.get(NO_WALL, 0)
	var said: Array[String] = [
		"%s: %d %s, %d crossed (%d by wall ride, %d without), %s%d fell, %d caught." % [
			wide, all.size(), "try" if all.size() == 1 else "tries", by_wall + without, by_wall,
			without, "%d cleared but flew past the landing, " % past if past > 0 else "",
			ends.get(RideTrail.FALL, 0), ends.get(RideTrail.CATCH, 0),
		]
	]
	for i in all.size():
		var one := all[i]
		var how: String = _how(one["how"])
		if _is_past(one):
			how = "cleared the gap, flew past the landing, %s %.0f m on" % [
				how, one["out"] - over["lip"] + over["landing"]
			]
		elif one["how"] not in [BY_WALL, NO_WALL]:
			how += " %.0f m past the lip" % one["out"]
		if one["wall"] > 0.0:
			how += ", %.1f s on the wall" % maxf(one["wall"], 0.1)
		said.append("Try %d (loop %d): %s, %.1f m/s at the lip." % [
			i + 1, one["loop"], how, one["speed"]
		])
	return said


static func _stair_lines(trail: RideTrail) -> Array[String]:
	var all := climbs(trail)
	if all.is_empty():
		return ["The stairs: no tries."]
	var climbed := 0
	var fell := 0
	var in_a_row := 0
	for one in all:
		climbed += 1 if one["how"] == CLIMBED else 0
		fell += 1 if one["how"] == RideTrail.FALL else 0
		in_a_row = maxi(in_a_row, one["in_a_row"])
	var said: Array[String] = [
		"The stairs: %d %s, %d climbed, %d fell; at most %d steps in a row, one landing each." % [
			all.size(), "try" if all.size() == 1 else "tries", climbed, fell, in_a_row
		]
	]
	for one in all:
		said.append(
			"%s (loop %d): %s, steps %d to %d of %d, %d in a row, %d landed on again, %d missed." % [
				one["stair"], one["loop"], _how(one["how"]), one["first"], one["highest"], one["of"],
				one["in_a_row"], one["repeated"], one["missed"],
			]
		)
	return said


static func _how(how: String) -> String:
	match how:
		RideLaps.UNFINISHED:
			return "still going when the recording stops,"
		RideTrail.SKIP:
			return "left with L"
		RideTrail.UNCLEAR:
			return "unclear how it ended,"
	return how


## Over the far edge and off the course behind it: no crossing, and no failure to reach it.
static func _is_past(one: Dictionary) -> bool:
	return one["cleared"] and one["how"] in [RideTrail.FALL, RideTrail.CATCH]


## The box under their feet lies before the lip, as far as its far edge.
static func _is_before(trail: RideTrail, row: int, lip: float) -> bool:
	var box := trail.place.box_named(trail.feet_on(row))
	return _low(box).z >= lip - _LEVEL


static func _end_try(
	found: Array[Dictionary], now: Dictionary, how: String, over: Dictionary
) -> void:
	if not now.get("over", false):
		now.clear()
		return
	var at_the_edge: bool = now["most"] <= _LEAN and now["y"] >= over["top"] - RidePlace.TOP
	if how == RideTrail.FALL or not at_the_edge:
		var ended := now.duplicate()
		ended["how"] = how
		ended["out"] = now["most"] if how == TURNED_BACK else over["lip"] - now["z"]
		ended["cleared"] = now["cleared"] and now["z"] <= over["landing"]
		found.append(ended)
	now.clear()


## `end` is the first row after it.
static func _end_climb(
	trail: RideTrail, found: Array[Dictionary], now: Dictionary, how: String, end: int
) -> void:
	if not now.is_empty() and (now["up"] or not now["down"] and _has_hopped(trail, now, end)):
		var ended := now.duplicate()
		ended["how"] = how
		found.append(ended)
	now.clear()


static func _has_hopped(trail: RideTrail, now: Dictionary, end: int) -> bool:
	for row in range(now["row"], end):
		if trail.at(row).y > now["height"] + RideTrail.HOP:
			return true
	return false


## Each step box's `stair` (its object), `step` from the bottom, `of` how many, and the flight's
## `top` height. An object of one box is a base, not a flight.
static func _steps(place: RidePlace) -> Dictionary:
	var flights: Dictionary[String, Array] = {}
	for box in place.boxes:
		var object: String = box["object"]
		if object.begins_with(STAIRS):
			flights.get_or_add(object, []).append(box)
	var steps := {}
	for stair in flights:
		var flight := flights[stair]
		if flight.size() < 2:
			continue
		flight.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _high(a).y < _high(b).y)
		for i in flight.size():
			steps[flight[i]["name"]] = {
				"stair": stair, "step": i + 1, "of": flight.size(), "top": _high(flight[-1]).y
			}
	return steps


static func _longest_circle(trail: RideTrail, lip: float, side: float) -> Dictionary:
	var longest := {}
	for ride: Vector2i in _rides_before(trail, lip):
		var turned := _turned(trail, ride, side)
		var start := 0
		var most_row := 0
		var look_row := 0  # half a second before `i`, once the stretch is that old
		for i in range(1, turned.size() + 1):
			var going := i < turned.size()
			if going:
				if turned[i] > turned[most_row]:
					most_row = i
				while trail.seconds(ride.x + look_row + 1, ride.x + i) >= _LOOK:
					look_row += 1
				if trail.seconds(ride.x + look_row, ride.x + i) >= _LOOK:
					going = turned[i] - turned[look_row] >= _LEAST_TURN
				going = going and turned[i] >= turned[start]
				going = going and turned[most_row] - turned[i] <= _TURN_BACK
			if going:
				continue
			longest = _longer(trail, longest, ride.x, turned, _ends(turned, start, most_row))
			# A row that breaks one stretch by its turning can start the next.
			start = i
			most_row = i
			look_row = i
	return longest


## The stretches the rider rides before the lip, or in a hop at it, with no stand and no reset in
## them, as first row and the row after the last.
static func _rides_before(trail: RideTrail, lip: float) -> Array[Vector2i]:
	var starts := {}
	for reset in trail.resets:
		starts[reset["at"]] = true
	var found: Array[Vector2i] = []
	var from := -1
	for i in trail.table.size + 1:
		var rides: bool = (
			i < trail.table.size and trail.at(i).z > lip - _LEAN
			and trail.speed(i) >= RideTrail.MOVING
		)
		if from >= 0 and (not rides or starts.has(i)):
			found.append(Vector2i(from, i))
			from = -1
		if rides and from < 0:
			from = i
	return found


## How far the way over the ground has turned to `side` since the ride's first row, on each row.
static func _turned(trail: RideTrail, ride: Vector2i, side: float) -> PackedFloat64Array:
	var velocity_x := trail.table.numbers("vx")
	var velocity_z := trail.table.numbers("vz")
	var turned := PackedFloat64Array([0.0])
	var before := atan2(velocity_x[ride.x], -velocity_z[ride.x])
	for row in range(ride.x + 1, ride.y):
		var heading := atan2(velocity_x[row], -velocity_z[row])
		turned.append(turned[-1] + angle_difference(before, heading) * side)
		before = heading
	return turned


## Where the turning found between `from` and `to` really starts and stops.
static func _ends(turned: PackedFloat64Array, from: int, to: int) -> Vector2i:
	var span := roundi(_EDGE * Engine.physics_ticks_per_second)
	var least := _LEAST_TURN * _EDGE / _LOOK
	while from + span <= to and turned[from + span] - turned[from] < least:
		from += 1
	while from > 0 and from + span <= turned.size():
		if turned[from + span - 1] - turned[from - 1] < least:
			break
		from -= 1
	while to - span >= from and turned[to] - turned[to - span] < least:
		to -= 1
	return Vector2i(from, to)


static func _longer(
	trail: RideTrail, longest: Dictionary, first: int, turned: PackedFloat64Array, ends: Vector2i
) -> Dictionary:
	var lasted := trail.seconds(first + ends.x, first + ends.y)
	if lasted <= longest.get("seconds", 0.0) or turned[ends.y] - turned[ends.x] < TAU:
		return longest
	var fastest := 0.0
	for row in range(first + ends.x, first + ends.y + 1):
		fastest = maxf(fastest, trail.speed(row))
	return {
		"row": first + ends.x, "seconds": lasted, "speed": fastest,
		"turns": (turned[ends.y] - turned[ends.x]) / TAU,
	}


static func _try_after(trail: RideTrail, row: int) -> int:
	var all := tries(trail)
	for i in all.size():
		if all[i]["row"] < row:
			continue
		for reset in trail.resets:
			if reset["row"] >= row and reset["at"] <= all[i]["row"]:
				return 0
		return i + 1
	return 0


static func _low(box: Dictionary) -> Vector3:
	return (box["center"] as Vector3) - (box["size"] as Vector3) * 0.5


static func _high(box: Dictionary) -> Vector3:
	return (box["center"] as Vector3) + (box["size"] as Vector3) * 0.5
