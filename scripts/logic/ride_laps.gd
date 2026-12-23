class_name RideLaps
extends RefCounted
## Laps, falls and catches of a recorded course ride, in sentences (issue #26).

const UNFINISHED := "unfinished"


## Each lap: its `loop`, `seconds`, how it ended (`RideTrail.DOOR`, `.SKIP`, `UNFINISHED`, or
## `.UNCLEAR` when the rows that would tell are missing), how far it `reached`, and its `falls` and
## `catches`. A lap's time runs from the rider's first move to the row that passes the door, without
## the flash after it; falls and catches are part of it. Its first and last row are `from` and `to`.
static func laps(trail: RideTrail) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var from := 0
	var loops := trail.table.numbers("loop")
	for reset in trail.resets:
		var next: int = reset["at"]
		var looped := next < trail.table.size and loops[next] > loops[reset["row"]]
		if looped or reset["kind"] == RideTrail.DOOR:
			found.append(_lap(trail, from, reset["row"], reset["kind"], reset.get("crossed", reset["row"])))
			from = next
	if from < trail.table.size:
		found.append(_lap(trail, from, trail.table.size - 1, UNFINISHED, trail.table.size - 1))
	return found


static func lines(trail: RideTrail) -> Array[String]:
	var all := laps(trail)
	var said: Array[String] = [_headline(trail, all)]
	for i in all.size():
		said.append("Lap %d (loop %d): %s, %s." % [
			i + 1, all[i]["loop"], _lap_words(trail, all[i]),
			_mishaps(all[i]["falls"], all[i]["catches"]),
		])
	said.append_array(_reset_lines(trail))
	return said


## `count` of `noun`, as "1 fall" or "3 falls".
static func amount(count: int, noun: String) -> String:
	return "%d %s%s" % [count, noun, "" if count == 1 else ("es" if noun.ends_with("ch") else "s")]


static func count_resets(trail: RideTrail, kind: String, from := 0, to := -1) -> int:
	var count := 0
	for reset in trail.resets:
		if reset["kind"] == kind and reset["row"] >= from and (to < 0 or reset["row"] <= to):
			count += 1
	return count


static func _lap(trail: RideTrail, from: int, to: int, how: String, stop: int) -> Dictionary:
	var moving := trail.first_moving(from, to + 1)
	var reached := 0.0
	for row in range(from, to + 1):
		reached = maxf(reached, trail.table.number("progress_m", row))
	return {
		"loop": int(trail.table.number("loop", from)), "from": from, "to": to, "how": how,
		"seconds": trail.seconds(moving, stop) if moving >= 0 else 0.0, "reached": reached,
		"falls": count_resets(trail, RideTrail.FALL, from, to),
		"catches": count_resets(trail, RideTrail.CATCH, from, to),
	}


static func _headline(trail: RideTrail, all: Array[Dictionary]) -> String:
	var best := INF
	var finished := 0
	for lap in all:
		if lap["how"] == RideTrail.DOOR:
			finished += 1
			best = minf(best, lap["seconds"])
	var first := int(all[0]["loop"])
	var last := int(all[-1]["loop"])
	return "%s. %s. Loops ridden: %s." % [
		"No lap finished" if finished == 0
		else "%s finished, best %.1f s" % [amount(finished, "lap"), best],
		_mishaps(count_resets(trail, RideTrail.FALL), count_resets(trail, RideTrail.CATCH)),
		str(first) if first == last else "%d to %d" % [first, last],
	]


static func _lap_words(trail: RideTrail, lap: Dictionary) -> String:
	match lap["how"]:
		RideTrail.DOOR:
			return "%.1f s" % lap["seconds"]
		RideTrail.SKIP:
			return "skipped with L at %.0f m" % trail.table.number("progress_m", lap["to"])
	return "%s, got to %.0f m of %.0f m" % [
		"unclear how it ended" if lap["how"] == RideTrail.UNCLEAR else "not finished", lap["reached"],
		trail.place.door_progress,
	]


static func _mishaps(falls: int, catches: int) -> String:
	return "%s, %s" % [amount(falls, "fall"), amount(catches, "catch")]


static func _reset_lines(trail: RideTrail) -> Array[String]:
	var said: Array[String] = []
	var waits: Array[float] = []
	for reset in trail.resets:
		var where := "%.0f m%s (loop %d, %.1f s into the ride)" % [
			trail.table.number("progress_m", reset["row"]), _last_stood(trail, reset["row"]),
			int(trail.table.number("loop", reset["row"])), trail.table.number("time_s", reset["row"]),
		]
		var wait := trail.seconds_to_moving(reset)
		var after := "moving again after %.1f s" % wait if wait >= 0.0 else "not moving again after it"
		match reset["kind"]:
			RideTrail.FALL:
				said.append("Fall at %s: %s." % [where, after])
				if wait >= 0.0:
					waits.append(wait)
			RideTrail.CATCH:
				said.append("Caught at %s: %s." % [where, after])
			RideTrail.UNCLEAR:
				said.append("Unclear at %s: %s." % [where, reset["why"]])
	if not waits.is_empty():
		said.append("After a fall, moving again in %.1f s on average, %.1f s at most." % [
			waits.reduce(func(sum: float, wait: float) -> float: return sum + wait) / waits.size(),
			waits.max(),
		])
	return said


static func _last_stood(trail: RideTrail, row: int) -> String:
	var box := trail.box_before(row)
	return ", last on %s" % box if not box.is_empty() else ""
