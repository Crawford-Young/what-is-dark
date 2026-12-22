extends GutTest
## The kitchen's two turns keep windowed progress moving (#26). `CourseProgress` looks ±10 m along
## the line, so a rider wide on the inside of a square corner has the next leg outside the window:
## the progress holds one value while the rider runs on, and the pace-leash void reads a stall.
## The fix is geometry: a block fills each inside corner from `INSIDE` off both lines outwards.
## Everything here reads the shipped sidecar.
##
## Plan coordinates at a corner: `a` metres off the incoming leg's line toward the inside of the
## turn, `b` metres short of the outgoing leg's line. A rider held at `b` short of the corner only
## reaches the next leg once a > (w² + b²) / 2w, w = 10 − b: 9.7 m at b = 7, but 41 m at b = 9.

const SIDECAR := "res://data/course/02-kitchen.json"
const DECLARATIONS := "res://data/course/02-kitchen.declarations.json"

## The wide part of an inside corner that must hold no floor, metres off both lines.
const INSIDE := 7.0
## How far out the probe looks: past the blocks and past every floor's half width (22.5 m).
const OUTSIDE := 40.0
const STEP := 0.5
const TURNS := 2
## Head room a standing rider needs over a top (the capsule is 1.8 m).
const HEAD := 1.8
## The rider's capsule radius: how close it can hug a block.
const BODY := 0.35
const DT := 1.0 / 120.0

var _zone: ZoneSpec


func before_all() -> void:
	_zone = ZoneSpec.load_files(SIDECAR, DECLARATIONS)


## `{at, along, into}` per corner: the corner on the line and the two legs' headings.
func _corners() -> Array[Dictionary]:
	var legs := CourseLegs.derive(_zone.path)
	var corners: Array[Dictionary] = []
	for i in legs.size() - 1:
		corners.append({
			"at": legs[i]["end"], "along": _heading(legs[i]), "into": _heading(legs[i + 1])
		})
	return corners


func _heading(leg: Dictionary) -> Vector3:
	var origin := CourseLegs.world_xz(leg, 0.0, 0.0)
	var ahead := CourseLegs.world_xz(leg, 0.0, -1.0)
	return Vector3(ahead[0] - origin[0], 0.0, ahead[1] - origin[1])


func _plan(corner: Dictionary, a: float, b: float) -> Vector3:
	return corner["at"] + corner["into"] * a - corner["along"] * b


func _covers(box: Dictionary, p: Vector3) -> bool:
	var half: Vector3 = box["size"] * 0.5
	var from: Vector3 = (p - box["center"]).abs()
	return from.x <= half.x and from.z <= half.z


func _top(box: Dictionary) -> float:
	return box["center"].y + box["size"].y * 0.5


func _bottom(box: Dictionary) -> float:
	return box["center"].y - box["size"].y * 0.5


## The boxes a rider could stand on at `p`: a top no more than the fall depth under the line there
## or a jump over it, with head room.
func _footing(p: Vector3) -> Array[String]:
	var names: Array[String] = []
	var over: Array[Dictionary] = []
	for box in _zone.boxes:
		if _covers(box, p):
			over.append(box)
	for box in over:
		var top := _top(box)
		if top < p.y - _zone.fall_depth or top > p.y + CourseLaw.JUMP_APEX:
			continue
		var blocked := false
		for other in over:
			if _bottom(other) < top + HEAD and _top(other) > top:
				blocked = true
		if not blocked:
			names.append(str(box["name"]))
	return names


func test_the_route_turns_twice() -> void:
	assert_eq(_zone.errors, [] as Array[String])
	assert_eq(_corners().size(), TURNS)


func test_no_floor_lies_wide_inside_a_turn() -> void:
	var samples := 0
	for i in _corners().size():
		var corner := _corners()[i]
		var standable := 0
		var on := {}
		var steps := int((OUTSIDE - INSIDE) / STEP)
		for ai in range(1, steps + 1):
			for bi in range(1, steps + 1):
				var a := INSIDE + ai * STEP
				var b := INSIDE + bi * STEP
				samples += 1
				# Past either floor's own reach the corner is a jump, checked below.
				if maxf(a, b) > 22.5:
					continue
				for name in _footing(_plan(corner, a, b)):
					standable += 1
					on[name] = true
		assert_eq(standable, 0, "turn %d: footing at %d points on %s" % [i + 1, standable, on.keys()])
	gut.p("inside-turn samples: %d" % samples)
	assert_eq(samples, TURNS * 66 * 66)


## The nearest footing to the block's outer corner on each leg, and the jump between them round
## it: longer than the farthest a rider can fly, so nobody cuts the corner behind the block. One
## metre apart, out to 50 m (every floor edge near a turn is on a whole metre from the lines).
func test_no_jump_cuts_behind_a_turn() -> void:
	var samples := 0
	for i in _corners().size():
		var corner := _corners()[i]
		var before: Array[Vector2] = []
		var after: Array[Vector2] = []
		for ai in range(1, 51):
			for bi in range(1, 51):
				samples += 1
				var at := Vector2(ai, bi)
				if ai == bi or _footing(_plan(corner, at.x, at.y)).is_empty():
					continue
				if at.y > at.x:
					before.append(at)
				else:
					after.append(at)
		assert_gt(before.size(), 0, "turn %d: the leg in was read" % (i + 1))
		assert_gt(after.size(), 0, "turn %d: the leg out was read" % (i + 1))
		var shortest := INF
		for from in before:
			for to in after:
				if from.distance_to(to) < shortest and not _blocked(corner, from, to):
					shortest = from.distance_to(to)
		gut.p("turn %d: %.2f m round the block" % [i + 1, shortest])
		assert_gt(shortest, CourseLaw.BARRIER_REACH, "turn %d: %.2f m round the block" % [i + 1, shortest])
	gut.p("corner-cut samples: %d" % samples)


## True when the way between two footings crosses the turn's diagonal on the inner floor every rider
## uses, or a box too tall to jump stands across it.
func _blocked(corner: Dictionary, from: Vector2, to: Vector2) -> bool:
	var before := from.y - from.x
	if from.lerp(to, before / (before + to.x - to.y)).x <= INSIDE:
		return true
	var chest := Vector3.UP * HEAD * 0.5
	var here := _plan(corner, from.x, from.y) + chest
	var there := _plan(corner, to.x, to.y) + chest
	for box in _zone.boxes:
		if _bottom(box) > here.y or _top(box) < corner["at"].y + CourseLaw.JUMP_APEX + HEAD:
			continue
		if AABB(box["center"] - box["size"] * 0.5, box["size"]).intersects_segment(here, there):
			return true
	return false


## The tightest cut there is: a rider hugging the block's two faces at run speed. The progress may
## wait at the corner, but not for longer than half a second.
func test_the_tightest_cut_never_stalls_the_progress() -> void:
	var hug := INSIDE - BODY
	for i in _corners().size():
		var corner := _corners()[i]
		var track := CourseProgress.new(PackedVector3Array(_zone.path))
		var line := PackedVector2Array([Vector2(hug, 45.0), Vector2(hug, hug), Vector2(45.0, hug)])
		var held := 0.0
		var longest := 0.0
		var ticks := 0
		var step := SourceMove.RUN_SPEED * DT
		var last := track.track(_plan(corner, line[0].x, line[0].y))
		for leg in 2:
			var length := line[leg].distance_to(line[leg + 1])
			for s in int(length / step):
				var at := line[leg].move_toward(line[leg + 1], (s + 1) * step)
				var now := track.track(_plan(corner, at.x, at.y))
				held = held + DT if now - last < VoidLogic.STALL_EPS * DT else 0.0
				longest = maxf(longest, held)
				last = now
				ticks += 1
		gut.p("turn %d: %d ticks, longest hold %.2f s" % [i + 1, ticks, longest])
		assert_lt(longest, 0.5, "turn %d: the progress holds %.2f s" % [i + 1, longest])
