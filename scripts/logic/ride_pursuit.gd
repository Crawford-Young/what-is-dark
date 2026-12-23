class_name RidePursuit
extends RefCounted
## What came just before each catch on the pursuit lab (issue #26). A recording can't tell whether a
## catch felt fair, only what the rider and the dark did.

const NEEDED: Array[String] = RideLab.NEEDED + ["progress_m", "loop", "void_gap_m"]

## Shorter steps forward than this, in seconds, don't end a stall: the dark barely notices them.
const _BRIEF := 0.25
const _STOP := 2.0  ## a last stall shorter than this, in seconds, isn't the whole story
const _WHILE := 10  ## so the headway over this many seconds is said too
const _OWN_WAY := 0.5  ## m/s of the closing speed worth calling the rider's own
const _PITCH := "view_pitch_deg"  ## up is positive; recordings from before it lack the column


## Every catch: its `start`, `loop`, `seconds` since the reset and the `speed` over the ground. Then
## its last stall, the time the rider made under `VoidLogic.STALL_EPS` forward: how long they were
## `stalled`, the `gap` when that began, the m/s it was `closing` at, and how much of that was their
## `own` way back. `ahead`: the m/s forward over their last `_WHILE` seconds. `looked`: seconds since
## they last turned toward the dark (`_posture()`), −1 for never in that run. `falling`: already off the lane.
## `feeder`: caught on the feeder, where the dark counts no headway; the stall is then their time there.
static func catches(trail: RideTrail, lab: RideLab) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for run in lab.runs(trail):
		if run["how"] != RideLab.CAUGHT:
			continue
		var from: int = run["from"]
		var to: int = run["to"]
		var is_feeder := _on_feeder(trail, to)
		var stall := _feeder_from(trail, from, to) if is_feeder else _stall(trail, from, to)
		var gap := trail.table.number("void_gap_m", stall)
		var stalled := trail.seconds(stall, to)
		var back := trail.table.number("progress_m", stall) - trail.table.number("progress_m", to)
		var closed := gap - trail.table.number("void_gap_m", to)
		found.append({
			"start": run["start"], "loop": int(trail.table.number("loop", to)),
			"seconds": trail.seconds(from, to), "speed": trail.speed(to), "stalled": stalled,
			"gap": gap, "closing": closed / maxf(stalled, 0.001), "own": back / maxf(stalled, 0.001),
			"looked": _looked(trail, lab, run), "ahead": _ahead(trail, from, to),
			"falling": lab.went_down(trail, run) >= 0, "feeder": is_feeder,
		})
	return found


static func lines(trail: RideTrail, lab: RideLab) -> Array[String]:
	var falls := 0
	var unclear := 0
	for run in lab.runs(trail):
		var is_down: bool = lab.went_down(trail, run) >= 0 and run["how"] != RideLab.CAUGHT
		falls += int(is_down or run["how"] == RideLab.FELL)
		unclear += int(run["how"] == RideLab.UNCLEAR and not is_down)
	var all := catches(trail, lab)
	var has_pitch := trail.table.has(_PITCH)
	var said: Array[String] = ["%s, %s. %s" % [
		RideLaps.amount(all.size(), "catch"), RideLaps.amount(falls, "fall"),
		"The dark came no closer than %.1f m." % _closest(trail) if all.is_empty()
		else "Whether it felt fair a recording can't tell; what came before:",
	]]
	for i in all.size():
		var one := all[i]
		var own := ", %.1f of it their own way back" % one["own"] if one["own"] > _OWN_WAY else ""
		var where := "on the feeder, where the dark counts no headway," if one["feeder"] \
			else "under %.0f m/s forward" % VoidLogic.STALL_EPS
		var story := ""
		if one["stalled"] < _STOP and not one["feeder"]:
			story = " Over their last %.0f s they made %.1f m/s forward." % [
				minf(_WHILE, one["seconds"]), one["ahead"]]
		said.append(
			("Catch %d (%s, loop %d, %.1f s after the reset): at %.1f m/s,%s %s for the last %.1f s."
			+ " The dark was %.1f m behind and closed at %.1f m/s%s.%s %s") % [
				i + 1, one["start"], one["loop"], one["seconds"], one["speed"],
				" already falling off the lane," if one["falling"] else "", where, one["stalled"],
				one["gap"], one["closing"], own, story, _looked_words(one["looked"], has_pitch),
			]
		)
	if not has_pitch and all.any(func(one: Dictionary) -> bool: return one["looked"] >= 0.0):
		said.append("How far up or down they looked isn't recorded: far enough and the dark counts them"
			+ " as turned away.")
	if unclear > 0:
		said.append("Unclear: %s ended with a jump to no start of this lab, or at missing rows." %
			RideLaps.amount(unclear, "run"))
	return said


## The lane's progress stands at 0 until the straight begins.
static func _on_feeder(trail: RideTrail, row: int) -> bool:
	return trail.table.number("progress_m", row) <= 0.0


## The row from which the run's last stay on the feeder counts.
static func _feeder_from(trail: RideTrail, from: int, to: int) -> int:
	var row := to
	while row > from and _on_feeder(trail, row - 1):
		row -= 1
	return row


## The way forward over the last `_WHILE` seconds of a run, in m/s. Lost rows count by the clock.
static func _ahead(trail: RideTrail, from: int, to: int) -> float:
	var row := to
	while row > from and trail.seconds(row, to) < _WHILE:
		row -= 1
	return (trail.at(row).z - trail.at(to).z) / maxf(trail.seconds(row, to), 0.001)


## The row the run's last stall begins on, by the way they made along the lane, feeder or not.
static func _stall(trail: RideTrail, from: int, to: int) -> int:
	var start := to
	for i in range(to, from, -1):
		if (trail.at(i - 1).z - trail.at(i).z) / trail.seconds(i - 1, i) < VoidLogic.STALL_EPS:
			start = i - 1
		elif trail.seconds(i - 1, start) >= _BRIEF:
			break
	return start


static func _looked(trail: RideTrail, lab: RideLab, run: Dictionary) -> float:
	var middle: float = lab.stations[run["start"]].x
	for row in range(run["to"], run["from"], -1):
		# On the last row the dark can be past them already, and so ahead of a rider who never turned.
		if trail.table.number("void_gap_m", row) > 0.0 and _posture(trail, middle, row) != Posture.AWAY:
			return trail.seconds(row, run["to"])
	return -1.0


## The rider's posture toward the dark on a row, as the lab works it out from what that tick left:
## the dark's sheet stands in the `middle` of the lane, `void_gap_m` behind them. Without the pitch the view counts
## as level and the dark as straight back along the lane, which is only near enough.
static func _posture(trail: RideTrail, middle: float, row: int) -> int:
	var table := trail.table
	var yaw := deg_to_rad(table.number("view_yaw_deg", row))
	if not table.has(_PITCH):
		return Posture.evaluate(Vector3.FORWARD.rotated(Vector3.UP, yaw), Vector3.BACK, false)
	var pitch := deg_to_rad(table.number(_PITCH, row))
	var view := Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD
	var at := trail.at(row)
	var sheet := table.number("void_gap_m", row) - table.number("progress_m", row)
	var to_dark := Vector3(middle - at.x, 0.0, sheet - at.z)
	return Posture.evaluate(view, to_dark, table.number("glance", row) > 0.0)


## With the pitch it is the dark's own count; a rider can turn round and look too far up or down.
static func _looked_words(looked: float, has_pitch: bool) -> String:
	if has_pitch:
		if looked < 0.0:
			return "The dark never counted them as looking back."
		return "The dark counted them as looking back." if looked == 0.0 \
			else "The dark last counted them as looking back %.1f s before." % looked
	if looked < 0.0:
		return "Never looked back."
	return "Turned toward it." if looked == 0.0 else "Last turned toward it %.1f s before." % looked


static func _closest(trail: RideTrail) -> float:
	var closest := INF
	for gap in trail.table.numbers("void_gap_m"):
		closest = minf(closest, gap)
	return closest
