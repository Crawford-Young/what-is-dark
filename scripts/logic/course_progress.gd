class_name CourseProgress
extends RefCounted
## Windowed progress along the course line (#26, user ruling "Reseed + ±10 m").
##
## A nearest-point projection of the rider onto the whole line jumps between stacked or adjacent
## legs: a false catch, a wrong setback or respawn, an early door. So each frame progress is the
## nearest offset within ±`WINDOW` of the last one; every teleport reseeds it at the marker it
## lands on; only an unseeded track (the first frame) searches the whole line. It never JUMPS a
## leg, but it can WALK: a rider cutting a compact detour (a gap the line runs round) is followed
## along the line at up to `WINDOW` a frame, so a short detour earns its progress within about a
## second. Route design keeps detours from paying (#26 step 2b review).
##
## Pure: `Course` hands in its `CoursePath`'s baked polyline (path-local, the offsets
## `sample_baked` uses) and the rider's path-local position.

## Legit motion is ≤ ~0.6 m a frame at 35 m/s, so ten metres follows any ride and still keeps a
## leg 1.5 m away, or overhead, out of reach.
const WINDOW := 10.0
## The heading at an offset is the chord to this many metres on — the look-ahead the respawn
## facing and the void's sheet always used — so a marker on a corner faces down the next leg.
const LOOK_AHEAD := 1.0
## A plan length under this has no heading — a climb straight up (as in `CourseLegs`).
const _FLAT := 0.000001

var _points: PackedVector3Array
## Arc length at each point; `_offsets[-1]` is the line's length.
var _offsets := PackedFloat64Array()
var _progress := 0.0
var _seeded := false


func _init(points: PackedVector3Array) -> void:
	_points = points
	var run := 0.0
	for i in _points.size():
		if i > 0:
			run += _points[i - 1].distance_to(_points[i])
		_offsets.append(run)


func length() -> float:
	return _offsets[-1] if not _offsets.is_empty() else 0.0


## The last tracked (or reseeded) offset; 0 before the first frame.
func progress() -> float:
	return _progress


func is_seeded() -> bool:
	return _seeded


## A teleport landed at `offset` (a marker): the next frame searches round it.
func reseed(offset: float) -> void:
	_progress = clampf(offset, 0.0, length())
	_seeded = true


## The offset nearest `p` anywhere on the line. Ties go to the earlier offset.
func nearest(p: Vector3) -> float:
	return _nearest_in(p, 0.0, length())


## One frame: the nearest offset within ±`WINDOW` of the last, or anywhere when unseeded.
func track(p: Vector3) -> float:
	if _seeded:
		_progress = _nearest_in(p, _progress - WINDOW, _progress + WINDOW)
	else:
		_progress = nearest(p)
		_seeded = true
	return _progress


## The line's point at `offset`, clamped onto the line.
func point_at(offset: float) -> Vector3:
	if _points.is_empty():
		return Vector3.ZERO
	var at := clampf(offset, 0.0, length())
	var i := _segment_at(at)
	if i < 0:
		return _points[0]
	var span := _offsets[i + 1] - _offsets[i]
	var t := 0.0 if span <= _FLAT else (at - _offsets[i]) / span
	return _points[i].lerp(_points[i + 1], t)


## Where the void's sheet stands at `offset`: on the line, or — for the head start behind the
## line's start — back along the first PLAN heading, at the start's height.
func sheet_point(offset: float) -> Vector3:
	if offset < 0.0:
		return point_at(0.0) + horizontal_tangent(0.0) * offset
	return point_at(offset)


## The plan heading at `offset`, unit length and level: the chord to `LOOK_AHEAD` metres on,
## flattened. Where the chord has no plan length — a climb straight up, or the line's very end —
## the heading of the leg it interrupts (the segment before, else the one after); a line with no
## plan length at all faces `Vector3.FORWARD`.
func horizontal_tangent(offset: float) -> Vector3:
	if _points.size() < 2:
		return Vector3.FORWARD
	var at := clampf(offset, 0.0, length())
	var chord := point_at(at + LOOK_AHEAD) - point_at(at)
	var flat := Vector3(chord.x, 0.0, chord.z)
	if flat.length() > _FLAT:
		return flat.normalized()
	var here := maxi(_segment_at(at), 0)
	for i in range(here, -1, -1):
		var heading := _plan(i)
		if heading != Vector3.ZERO:
			return heading
	for i in range(here + 1, _points.size() - 1):
		var heading := _plan(i)
		if heading != Vector3.ZERO:
			return heading
	return Vector3.FORWARD


## The fall rule (#26, user ruling "6 m below line"): below the absolute `fall_y` plane, or —
## when the course opts in with a `fall_depth` > 0 — more than `fall_depth` under the line's
## height at the rider's progress. A depth of 0 keeps the plane only (the slice).
static func has_fallen(y: float, fall_y: float, line_y: float, fall_depth: float) -> bool:
	return y < fall_y or (fall_depth > 0.0 and y < line_y - fall_depth)


## The segment holding `offset` — the one it starts or runs through, the last one at the very
## end — or −1 on a line of fewer than two points.
func _segment_at(offset: float) -> int:
	var count := _points.size() - 1
	if count < 1:
		return -1
	return clampi(_offsets.bsearch(offset, false) - 1, 0, count - 1)


func _plan(i: int) -> Vector3:
	var d := _points[i + 1] - _points[i]
	var flat := Vector3(d.x, 0.0, d.z)
	return flat.normalized() if flat.length() > _FLAT else Vector3.ZERO


## The nearest offset to `p` among the line's points with offsets in [lo, hi].
func _nearest_in(p: Vector3, lo: float, hi: float) -> float:
	var count := _points.size() - 1
	if count < 1:
		return 0.0
	lo = clampf(lo, 0.0, length())
	hi = clampf(hi, lo, length())
	var best := INF
	var best_offset := lo
	for i in range(_segment_at(lo), count):
		var s0 := _offsets[i]
		if s0 > hi:
			break
		var span := _offsets[i + 1] - s0
		var a := _points[i]
		var ab := _points[i + 1] - a
		var t := 0.0
		if span > _FLAT:
			var t_lo := clampf((lo - s0) / span, 0.0, 1.0)
			var t_hi := clampf((hi - s0) / span, 0.0, 1.0)
			t = clampf((p - a).dot(ab) / (span * span), t_lo, t_hi)
		var d := p.distance_to(a + ab * t)
		if d < best:
			best = d
			best_offset = s0 + t * span
	return best_offset
