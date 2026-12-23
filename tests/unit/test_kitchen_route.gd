extends GutTest
## The kitchen's route holds against riders who don't follow the line (#26): the barrier outruns
## anything a run-up on the rug can build, no standable line round a turn lets the pace-leash void
## close in on a rider who never slows, and no landing behind a turn's block strands the windowed
## progress. All of it is geometry, read off the shipped sidecar.
##
## Plan coordinates at a corner (where the two straight lines would meet): `a` metres off the
## incoming line toward the inside of the turn, `b` metres short of the outgoing line, which is
## toward the inside too. The outside of the turn is negative on both.

const SIDECAR := "res://data/course/02-kitchen.json"
const DECLARATIONS := "res://data/course/02-kitchen.declarations.json"

const TURNS := 2
const DT := 1.0 / 120.0
const PLATEAU := ErosionLogic.PLATEAU_LOOP
## Head room a standing rider needs over a top (the capsule is 1.8 m), and its radius.
const HEAD := 1.8
const BODY := 0.35

## The sweep round a turn: lines this far off the line on either side (past every floor's half
## width), this far before and after the corner.
const LATERAL := 22
const REACH := 45.0
## The void trails a loop-5 rider by 25 m; a rider who never slows keeps at least this much of it.
const LEAST_GAP := 10.0

## The longest run-up the barrier is measured against, seconds of perfect air strafing.
const RUN_UP := 15.0
## The ride rays' length (`scenes/player.tscn`): a face further back than this carries no ride.
const RIDE_RAY := 0.7

var _zone: ZoneSpec
var _boxes := {}


func before_all() -> void:
	_zone = ZoneSpec.load_files(SIDECAR, DECLARATIONS)
	for box in _zone.boxes:
		_boxes[box["name"]] = AABB(box["center"] - box["size"] * 0.5, box["size"])


## `{at, along, into}` per turn: where the two straight lines meet, and the legs' headings.
func _corners() -> Array[Dictionary]:
	var legs := CourseLegs.derive(_zone.path)
	var corners: Array[Dictionary] = []
	for i in legs.size() - 1:
		var along := _heading(legs[i])
		var into := _heading(legs[i + 1])
		var on_in := CourseLegs.world_xz(legs[i], 0.0, 0.0)
		var on_out := CourseLegs.world_xz(legs[i + 1], 0.0, 0.0)
		var at := Vector3(on_in[0], (legs[i]["end"] as Vector3).y, on_out[1])
		if absf(along.x) > 0.5:
			at = Vector3(on_out[0], at.y, on_in[1])
		corners.append({"at": at, "along": along, "into": into})
	return corners


func _heading(leg: Dictionary) -> Vector3:
	var origin := CourseLegs.world_xz(leg, 0.0, 0.0)
	var ahead := CourseLegs.world_xz(leg, 0.0, -1.0)
	return Vector3(ahead[0] - origin[0], 0.0, ahead[1] - origin[1])


func _plan(corner: Dictionary, a: float, b: float) -> Vector3:
	return corner["at"] + corner["into"] * a - corner["along"] * b


## The boxes within reach of a turn, so the sweep doesn't read the whole room at every step.
func _near(corner: Dictionary) -> Array[AABB]:
	var reach := Vector3(REACH + 5.0, 400.0, REACH + 5.0)
	var around := AABB(corner["at"] - reach, reach * 2.0)
	var out: Array[AABB] = []
	for box: AABB in _boxes.values():
		if around.intersects(box):
			out.append(box)
	return out


## The height a rider stands at in plan point `p`, or NAN: the highest top under the line's own
## band there (no more than the fall depth below it, or a jump above), with head room, no closer to
## a block's face than the rider's body.
func _stand(near: Array[AABB], p: Vector3, line_y: float) -> float:
	var best := NAN
	for box in near:
		if p.x < box.position.x or p.x > box.end.x or p.z < box.position.z or p.z > box.end.z:
			continue
		var top := box.end.y
		if top < line_y - _zone.fall_depth or top > line_y + CourseLaw.JUMP_APEX:
			continue
		if is_nan(best) or top > best:
			best = top
	if is_nan(best):
		return NAN
	for box in near:
		if box.position.y < best + HEAD and box.end.y > best + CourseLaw.JUMP_APEX:
			if box.grow(BODY).has_point(Vector3(p.x, best + HEAD * 0.5, p.z)):
				return NAN
	return best


func test_the_route_turns_twice() -> void:
	assert_eq(_zone.errors, [] as Array[String])
	assert_eq(_corners().size(), TURNS)


# --- the void round a turn -----------------------------------------------------------------------


## Rides one line at run speed, never slowing, with the void starting at the plateau's trail
## distance. Returns the smallest gap per loop in `loops`, or [] when the line leaves the floor.
func _ride(
	corner: Dictionary, near: Array[AABB], line: PackedVector2Array, loops: Array[int]
) -> Array[float]:
	var track := CourseProgress.new(PackedVector3Array(_zone.path))
	var step := SourceMove.RUN_SPEED * DT
	var voids: Array[VoidLogic] = []
	var least: Array[float] = []
	var y: float = corner["at"].y
	for leg in line.size() - 1:
		var length := line[leg].distance_to(line[leg + 1])
		for s in int(length / step):
			var at := line[leg].move_toward(line[leg + 1], s * step)
			var p := _plan(corner, at.x, at.y)
			if s % 5 == 0:
				y = _stand(near, p, track.point_at(track.progress()).y if track.is_seeded() else y)
				if is_nan(y):
					return []
			p.y = y
			var now := track.track(p)
			for i in loops.size():
				if voids.size() == i:
					voids.append(VoidLogic.new(now - VoidLogic.TRAIL_TARGET_PLATEAU))
					least.append(INF)
				voids[i].advance(now, Posture.AWAY, DT, loops[i])
				least[i] = minf(least[i], now - voids[i].progress)
	return least


## Every line round each turn: straight in at `a`, a square corner, straight out at `b`, and the same
## corners reached from (or left toward) the far side of the floor. Outside a square corner the whole
## width projects onto one point of the line: the progress stops, and the void takes that for a stall.
func test_no_standable_line_round_a_turn_lets_the_void_close() -> void:
	var loops: Array[int] = [0, PLATEAU]
	for i in _corners().size():
		var corner := _corners()[i]
		var near := _near(corner)
		corner["at"].y = _stand_line_y(corner)
		var ridden := 0
		var least := INF
		var worst := ""
		for a in range(-LATERAL, LATERAL + 1, 2):
			for b in range(-LATERAL, LATERAL + 1, 2):
				for from: int in [a, -10, 10]:
					for to: int in [b, -10, 10]:
						var line := PackedVector2Array(
							[Vector2(from, REACH), Vector2(a, b), Vector2(REACH, to)]
						)
						var gaps := _ride(corner, near, line, loops)
						if gaps.is_empty():
							continue
						ridden += 1
						for k in gaps.size():
							if gaps[k] < least:
								least = gaps[k]
								worst = "loop %d, in %d, corner (%d, %d), out %d" % [loops[k], from, a, b, to]
		gut.p("turn %d: %d standable lines, smallest gap %.1f m (%s)" % [i + 1, ridden, least, worst])
		assert_gt(ridden, 400, "turn %d: the sweep found the floor" % (i + 1))
		assert_gte(least, LEAST_GAP, "turn %d: the void closes to %.1f m (%s)" % [i + 1, least, worst])


## The line's height on the way into a turn, where the sweep starts.
func _stand_line_y(corner: Dictionary) -> float:
	var track := CourseProgress.new(PackedVector3Array(_zone.path))
	return track.point_at(track.nearest(_plan(corner, 0.0, REACH))).y


## A rider who jumps round the back of a turn's block lands on the leg out while the progress still
## stands somewhere on the leg in. Wherever it stands, it must walk on to the landing, so the cut
## costs nothing at any speed and any curve: no footing on the leg out is a dead end for it.
func test_no_landing_past_a_turn_strands_the_progress() -> void:
	for i in _corners().size():
		var corner := _corners()[i]
		var near := _near(corner)
		var track := CourseProgress.new(PackedVector3Array(_zone.path))
		var turn := track.nearest(corner["at"])
		var landings := 0
		var stranded := {}
		for a in range(3, int(REACH)):
			for b in range(-LATERAL, LATERAL + 1):
				var p := _plan(corner, a, b)
				p.y = track.point_at(track.nearest(_plan(corner, a, 0.0))).y
				if a <= b:
					continue
				p.y = _stand(near, p, p.y)
				if is_nan(p.y):
					continue
				landings += 1
				var there := track.nearest(p)
				for back in range(0, 61, 5):
					track.reseed(turn - back)
					for frame in 30:
						track.track(p)
					if absf(track.progress() - there) > 1.0:
						stranded[Vector2(a, b)] = "held %.0f m short" % (there - track.progress())
		gut.p("turn %d: %d landings, %d stranded" % [i + 1, landings, stranded.size()])
		assert_gt(landings, 400, "turn %d: the leg out was read" % (i + 1))
		assert_eq(stranded.size(), 0, "turn %d: %s" % [i + 1, str(stranded).left(200)])


# --- the stairs ----------------------------------------------------------------------------------


## The climb `stair`_0, `stair`_1, ... off the floor `from` onto `onto`: how many risers it read, and
## every one a jump can't take. A riser goes up by less than the jump apex; the step off the top
## may also be level.
func _climb(boxes: Dictionary, from: String, stair: String, onto: String) -> Dictionary:
	var under: AABB = boxes[from]
	var top := under.end.y
	var risers := 0
	var bad: Array[String] = []
	while boxes.has("%s_%d" % [stair, risers]):
		var step: AABB = boxes["%s_%d" % [stair, risers]]
		var rise := step.end.y - top
		if rise <= 0.001 or rise >= CourseLaw.JUMP_APEX:
			bad.append("%s_%d rises %.2f m" % [stair, risers, rise])
		top = step.end.y
		risers += 1
	var landing: AABB = boxes[onto]
	var off := landing.end.y - top
	if off < -0.001 or off >= CourseLaw.JUMP_APEX:
		bad.append("onto %s rises %.2f m" % [onto, off])
	return {"risers": risers, "bad": bad}


func test_every_riser_of_both_stairs_is_within_a_jump() -> void:
	var a := _climb(_boxes, "FloorE_0", "StairA", "ChairSeat_0")
	var b := _climb(_boxes, "StairBBase_0", "StairB", "Table_0")
	assert_eq([a["risers"], b["risers"]], [22, 15], "risers read")
	assert_eq(a["bad"], [] as Array[String])
	assert_eq(b["bad"], [] as Array[String])


## The negative control: one step of the shipped stair raised 0.8 m is past the apex.
func test_the_stair_check_catches_a_raised_step() -> void:
	var raised := _boxes.duplicate()
	var step: AABB = raised["StairA_5"]
	step.position.y += 0.8
	raised["StairA_5"] = step
	var bad: Array[String] = _climb(raised, "FloorE_0", "StairA", "ChairSeat_0")["bad"]
	assert_eq(bad, ["StairA_5 rises 2.85 m"] as Array[String])


# --- the barrier and its wall --------------------------------------------------------------------


## The rug is open floor, so a rider can circle on it and build speed. Air strafing adds at most
## `AIR_CAP`² to the squared speed each tick, so a run-up of `RUN_UP` seconds has a ceiling, and the
## barrier must need more than that off its lip.
func test_the_barrier_outruns_a_run_up_on_the_rug() -> void:
	var lip: AABB = _boxes["RugEnd_1"]
	var landing: AABB = _boxes["FloorB_0"]
	var fall := lip.end.y - landing.end.y
	var up := SourceMove.JUMP_SPEED
	var airborne := (up + sqrt(up * up + 2.0 * SourceMove.GRAVITY * fall)) / SourceMove.GRAVITY
	var needed := (lip.position.z - landing.end.z - 2.0 * BODY) / airborne
	var gained := SourceMove.AIR_CAP * SourceMove.AIR_CAP / DT * RUN_UP
	var ceiling := sqrt(SourceMove.RUN_SPEED * SourceMove.RUN_SPEED + gained)
	gut.p("the barrier needs %.1f m/s; %.0f s of strafing gives %.1f" % [needed, RUN_UP, ceiling])
	assert_gt(needed, ceiling)


func _doors() -> Array[AABB]:
	var doors: Array[AABB] = []
	while _boxes.has("Doors_%d" % doors.size()):
		doors.append(_boxes["Doors_%d" % doors.size()])
	return doors


## The doors run flush with the floor's edge, from before the lip to past the landing, broken by
## recesses deeper than the ride rays reach; the counter's body stands behind them all.
func test_the_doors_stand_on_the_floors_edge_and_the_counter_behind_them() -> void:
	var doors := _doors()
	var edge: float = (_boxes["RugEnd_0"] as AABB).end.x
	assert_eq((_boxes["FloorB_0"] as AABB).end.x, edge, "lip and landing share the edge")
	for i in doors.size():
		assert_almost_eq(doors[i].position.x, edge, 0.001, "door %d's face" % i)
		assert_lte(doors[i].size.z, CourseLaw.MAX_UNBROKEN_SHELL, "door %d" % i)
		if i > 0:
			assert_almost_eq(doors[i - 1].position.z - doors[i].end.z, 1.0, 0.001, "recess %d" % i)
	assert_gt(doors[0].end.z, (_boxes["RugEnd_0"] as AABB).position.z, "from before the lip")
	assert_lt(doors[-1].position.z, (_boxes["FloorB_0"] as AABB).end.z, "to past the landing")
	var counter: AABB = _boxes["Counter_0"]
	assert_gt(counter.position.x - edge, RIDE_RAY, "the counter is out of the ride rays' reach")
	assert_almost_eq(counter.position.x, doors[0].end.x, 0.001, "and the doors hang on its front")


## Wall jumps chain up a wall for as long as there is wall to ride, and the counter is 90 m of it. So
## the doors are the only thing on the course that carries a ride, and what carries it ends 12 m
## above the rug: nobody climbs to the worktop, or up the chair's back to the table.
func test_only_the_low_doors_carry_a_ride() -> void:
	var others: Array[String] = []
	for box in _zone.boxes:
		if box["ride"] and not str(box["name"]).begins_with("Doors_"):
			others.append(str(box["name"]))
	assert_eq(others, [] as Array[String])
	var rug: float = (_boxes["RugEnd_0"] as AABB).end.y
	for door in _doors():
		assert_lte(door.end.y, rug + 12.0)
		assert_gt((_boxes["Counter_0"] as AABB).end.y, door.end.y + 60.0)
