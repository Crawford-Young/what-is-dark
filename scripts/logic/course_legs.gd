class_name CourseLegs
extends RefCounted
## Leg frames (#26, user ruling "Leg frames"): the route is straight legs joined by turns, and
## every law the audit applies was written for a course running down −z. So each leg is rotated
## into a −z frame — by a whole number of quarter turns about Y, which keeps every AABB an AABB —
## and the existing machinery runs per leg, unchanged.
##
## Legs come from the course's own `CoursePath` polyline, nothing else: each segment takes its
## dominant cardinal heading, and consecutive segments sharing one merge into one leg. Pure — the
## collector (`scripts/dev/course_audit.gd`) reads the polyline and the boxes, this does the math.
##
## Every transform is a component swap and a negation, never trigonometry, so a frame round trip
## is exact and the identity leg (the slice) hands back the very numbers it was given. Coordinates
## travel as `float` pairs, not `Vector2`/`Vector3`: those are single precision, and one pass
## through them would move the audit's printed metres.

## How far a corner's surface top may sit from the line's height at the corner. The line is drawn
## on the surface it rides (respawns stand 1 m above it), so a metre either way finds the deck the
## turn stands on and nothing overhead or far below.
const CORNER_BAND := 1.0

## A plan length under this has no heading — a climb straight up.
const _FLAT := 0.000001


## The quarter-turn count of a segment's dominant plan axis (ties go to z, the slice's axis), or
## −1 for a segment with no plan length.
static func heading_turns(d: Vector3) -> int:
	if absf(d.x) < _FLAT and absf(d.z) < _FLAT:
		return -1
	if absf(d.z) >= absf(d.x):
		return 0 if d.z < 0.0 else 2
	return 1 if d.x > 0.0 else 3


## One row per leg, in route order: `index`, `turns` (quarter turns carrying its heading onto
## −z), `from` / `to` (arc-length offsets along the line, the units `marker_progresses` use),
## `start` / `end` (its first and last vertex — `end` is the corner into the next leg), and
## `lateral` (the frame x of the leg's longest segment, subtracted so the leg's own line sits on
## frame x = 0: a rounded turn starts a leg halfway round its arc, off that line).
static func derive(points: Array[Vector3]) -> Array[Dictionary]:
	var legs: Array[Dictionary] = []
	if points.size() < 2:
		var at := points[0] if points.size() == 1 else Vector3.ZERO
		legs.append(_leg(0, 0, 0.0, 0.0, at, at, at))
		return legs

	var turns: Array[int] = []
	for i in points.size() - 1:
		turns.append(heading_turns(points[i + 1] - points[i]))
	# A segment with no heading belongs to the leg it interrupts; a leading one takes the first
	# real heading; a line with none at all runs −z.
	var first := 0
	for t in turns:
		if t >= 0:
			first = t
			break
	var current := first
	for i in turns.size():
		if turns[i] < 0:
			turns[i] = current
		current = turns[i]

	var offset := 0.0
	var leg_from := 0.0
	var leg_start := 0
	var straight := 0
	var longest := -1.0
	for i in turns.size():
		var length := points[i].distance_to(points[i + 1])
		offset += length
		if length > longest:
			longest = length
			straight = i
		if i + 1 < turns.size() and turns[i + 1] == turns[i]:
			continue
		legs.append(_leg(
			legs.size(), turns[i], leg_from, offset, points[leg_start], points[i + 1], points[straight]
		))
		leg_from = offset
		leg_start = i + 1
		longest = -1.0
	return legs


static func _leg(
	index: int, turns: int, from: float, to: float, start: Vector3, end: Vector3, on_line: Vector3
) -> Dictionary:
	return {
		"index": index,
		"turns": turns,
		"from": from,
		"to": to,
		"start": start,
		"end": end,
		"lateral": _rotate(float(on_line.x), float(on_line.z), turns)[0],
	}


## World plan coordinates → the leg's frame: rotated onto −z, then shifted so the leg's line is
## frame x = 0. Height never changes, so callers pass y through untouched.
static func frame_xz(leg: Dictionary, x: float, z: float) -> Array[float]:
	var r := _rotate(x, z, int(leg["turns"]))
	return [r[0] - float(leg["lateral"]), r[1]] as Array[float]


## The exact inverse of `frame_xz`: where a frame-laid ray is cast in the world.
static func world_xz(leg: Dictionary, x: float, z: float) -> Array[float]:
	return _rotate(x + float(leg["lateral"]), z, (4 - int(leg["turns"])) % 4)


## A collector box row in the leg's frame: the plan AABB rotated (a quarter turn keeps it an
## AABB, its bounds swap and negate) and the basis rotated with it, so every face computation the
## collector makes off `basis` and the bounds reads the frame consistently. Height, size, role and
## the scene ref ride along untouched.
static func frame_row(leg: Dictionary, row: Dictionary) -> Dictionary:
	var out := row.duplicate()
	var turns := int(leg["turns"])
	var lateral := float(leg["lateral"])
	var x_min := float(row["x_min"])
	var x_max := float(row["x_max"])
	var z_min := float(row["z_min"])
	var z_max := float(row["z_max"])
	# Rotating (x, z) by the leg's turns: 1 → (z, −x), 2 → (−x, −z), 3 → (−z, x).
	match turns:
		1:
			out["x_min"] = z_min - lateral
			out["x_max"] = z_max - lateral
			out["z_min"] = -x_max
			out["z_max"] = -x_min
		2:
			out["x_min"] = -x_max - lateral
			out["x_max"] = -x_min - lateral
			out["z_min"] = -z_max
			out["z_max"] = -z_min
		3:
			out["x_min"] = -z_max - lateral
			out["x_max"] = -z_min - lateral
			out["z_min"] = x_min
			out["z_max"] = x_max
		_:
			out["x_min"] = x_min - lateral
			out["x_max"] = x_max - lateral
	if turns != 0 and row.has("basis"):
		var basis: Basis = row["basis"]
		out["basis"] = Basis(
			_rotate_vec(basis.x, turns), _rotate_vec(basis.y, turns), _rotate_vec(basis.z, turns)
		)
	return out


## Arc length to the point of the polyline nearest `p` (3D, so stacked legs stay apart). Ties go
## to the earlier offset.
static func closest_offset(points: Array[Vector3], p: Vector3) -> float:
	var best := INF
	var best_offset := 0.0
	var offset := 0.0
	for i in points.size() - 1:
		var a := points[i]
		var ab := points[i + 1] - a
		var length := ab.length()
		var t := 0.0
		if length > _FLAT:
			t = clampf((p - a).dot(ab) / (length * length), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		if d < best:
			best = d
			best_offset = offset + t * length
		offset += length
	return best_offset


## Every leg a box row belongs to: the SET of legs its 8 corners and centre project onto — never
## the interval between them, or a room-sized box would join every leg its corners bracket. Every
## point has a nearest place on the line, so no box is left out of every leg; a box spanning a
## corner lands in both legs (a sample on the corner itself lands in both), and on a one-leg
## course every box lands in it.
static func row_legs(
	legs: Array[Dictionary], points: Array[Vector3], row: Dictionary
) -> Array[int]:
	var xs := [float(row["x_min"]), float(row["x_max"])]
	var ys := [float(row["bottom"]), float(row["top"])]
	var zs := [float(row["z_min"]), float(row["z_max"])]
	var samples: Array[Vector3] = [
		Vector3((xs[0] + xs[1]) * 0.5, (ys[0] + ys[1]) * 0.5, (zs[0] + zs[1]) * 0.5)
	]
	for x in xs:
		for y in ys:
			for z in zs:
				samples.append(Vector3(x, y, z))
	var hit: Array[int] = []
	for sample in samples:
		for i in offset_legs(legs, closest_offset(points, sample), CourseLaw.EPS):
			if not hit.has(i):
				hit.append(i)
	hit.sort()
	return hit


## The legs whose offset range holds `offset`, give or take `tolerance` (a marker on a corner is
## checked in both legs). The first leg is open behind and the last open ahead.
static func offset_legs(legs: Array[Dictionary], offset: float, tolerance: float) -> Array[int]:
	var out: Array[int] = []
	for i in legs.size():
		var leg: Dictionary = legs[i]
		var after_start := i == 0 or offset >= float(leg["from"]) - tolerance
		var before_end := i == legs.size() - 1 or offset <= float(leg["to"]) + tolerance
		if after_start and before_end:
			out.append(i)
	return out


## The surface a corner's turn stands on — its junction's id: the highest box whose plan
## footprint holds the corner and whose top is within `CORNER_BAND` of the line there. "" when
## nothing is — a turn over void, which has no surface to declare.
static func corner_surface(rows: Array[Dictionary], at: Vector3) -> String:
	var best := ""
	var best_top := -INF
	for row in rows:
		if at.x < float(row["x_min"]) - CourseLaw.EPS or at.x > float(row["x_max"]) + CourseLaw.EPS:
			continue
		if at.z < float(row["z_min"]) - CourseLaw.EPS or at.z > float(row["z_max"]) + CourseLaw.EPS:
			continue
		var top := float(row["top"])
		if absf(top - at.y) > CORNER_BAND or top <= best_top:
			continue
		best = str(row["name"])
		best_top = top
	return best


## Whether a floor in `far_legs` may answer the successor search of a floor in leg `leg`
## launching at `near_top`: one of the leg's own floors, one of the next leg's (the corner
## hand-off), or — so the floor straight on past a corner, the gap a barrier exists to guard, is
## still found — a floor of a later leg running the SAME heading, within `JUMP_APEX` of the
## launch height. Anything else is another stretch of the route: a parallel return leg, a leg
## stacked above or below, a crossing leg. A span to it would be false and would hide the real
## one, because each floor offers exactly one successor.
static func successor_allowed(
	legs: Array[Dictionary], leg: int, far_legs: Array[int], near_top: float, far_top: float
) -> bool:
	if far_legs.has(leg) or far_legs.has(leg + 1):
		return true
	if absf(far_top - near_top) > CourseLaw.JUMP_APEX:
		return false
	return _on_a_later_same_heading_leg(legs, leg, far_legs)


## Whether a floor is a drop off the end of leg `leg` (#30): on a later leg running the same heading,
## its near lip (`far_lip`, a height) more than `JUMP_APEX` below the launch's lip (`near_lip`), and
## starting (`far_z_max`, its near edge in the leg's frame) at or past the corner that ends the
## leg. A floor starting before that corner runs beneath the leg. The collector asks this only when
## the successor search found no floor, so a drop never replaces an answer.
static func is_drop_past_corner(
	legs: Array[Dictionary], leg: int, far_legs: Array[int], near_lip: float, far_lip: float,
	far_z_max: float
) -> bool:
	if far_legs.has(leg) or far_legs.has(leg + 1):
		return false
	if near_lip - far_lip <= CourseLaw.JUMP_APEX:
		return false
	var corner: Vector3 = legs[leg]["end"]
	if far_z_max > frame_xz(legs[leg], corner.x, corner.z)[1] + CourseLaw.EPS:
		return false
	return _on_a_later_same_heading_leg(legs, leg, far_legs)


static func _on_a_later_same_heading_leg(
	legs: Array[Dictionary], leg: int, far_legs: Array[int]
) -> bool:
	var turns := int(legs[leg]["turns"])
	for j in far_legs:
		if j > leg and int(legs[j]["turns"]) == turns:
			return true
	return false


static func _rotate(x: float, z: float, turns: int) -> Array[float]:
	match turns:
		1:
			return [z, -x] as Array[float]
		2:
			return [-x, -z] as Array[float]
		3:
			return [-z, x] as Array[float]
	return [x, z] as Array[float]


static func _rotate_vec(v: Vector3, turns: int) -> Vector3:
	var r := _rotate(v.x, v.z, turns)
	return Vector3(r[0], v.y, r[1])
