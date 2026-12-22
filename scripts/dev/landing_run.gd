@abstract
class_name LandingRun
extends RefCounted
## How far beside its own box a landing really runs (#25): to the end of the floor a rider can land
## and run on, over the landing's whole runout. The floor ends at
## - an edge, or a step higher or lower than a walk-over lip;
## - a surface that is no level floor by role;
## - anything standing in the rider's height anywhere along the runout, whatever its role.
##
## The walk is shared by both survey methods and the looking is not: `LandingRunBox` answers the
## questions below from box metadata, `LandingRunRay` from the physics space.
##
## Coordinates are the leg's frame. `_side` is the way the walk goes, ±1 along x; `d` is the depth
## into the landing from its lip, 0 to `_depth`.

## Floors a walk may chain; far more than any course lays side by side.
const _MAX_LINKS := 256
## Slack on a unit normal, so 0.08° at most: a 2° floor falls a step's height in 2.2 m.
const _FLAT := 1e-6

var _height: float
var _lip: float
var _side := 1.0
var _z_lip := 0.0
var _depth := 0.0


## `capsule` is the player's: x its radius, y its height. It meets a lip's edge at a floor angle,
## under `RAMP_MIN_DEG`, only up to r·(1 − cos 38°) — 0.074 m. Higher, and the edge is a wall to it.
func _init(capsule: Vector2) -> void:
	_lip = capsule.x * (1.0 - cos(deg_to_rad(CourseLaw.RAMP_MIN_DEG)))
	_height = capsule.y


## Whether a box stands upright with its sides along the axes, any quarter turn. Only such a
## landing has one height and one edge for a neighbour to meet.
static func is_true(row: Dictionary) -> bool:
	var basis := (row["basis"] as Basis).orthonormalized()
	return basis.y.y > 1.0 - _FLAT and maxf(absf(basis.x.x), absf(basis.z.x)) > 1.0 - _FLAT


## The x the run reaches toward `side`, from the landing's own `edge`. It is walked from the
## landing's `middle`, so what stands between the two cuts it off from everything past the edge.
func reach(
		middle: float, edge: float, top: float, side: float, z_lip: float, depth: float) -> float:
	_side = side
	_z_lip = z_lip
	_depth = depth
	if _before(_first_in(middle, edge, _runout(), _body_height(top)), edge):
		return edge
	return _nearest_end(_profile(edge, top))


## The run's end at each depth, as stretches (d from, d to, x end) covering the runout in order.
@abstract func _profile(edge: float, top: float) -> Array[Vector3]


## The topmost thing under (x, z) from a lip above `top` to a lip below: `{y, floor, …}`, or empty.
@abstract func _surface(x: float, z: float, top: float) -> Dictionary


## Where the top face of a `_surface` ends along z, going `_side`.
@abstract func _face_end(surface: Dictionary, z: float) -> float


## The first x from `from` on where anything stands within the z and y ranges, or `to`.
@abstract func _first_in(from: float, to: float, z: Vector2, y: Vector2) -> float


func _walk(z: float, edge: float, top: float) -> float:
	for _link in _MAX_LINKS:
		var next := _surface(edge + _side * CourseLaw.EPS, z, top)
		if next.is_empty():
			next = _surface(edge + _side * CourseLaw.MIN_SPAN, z, top)
		if next.is_empty() or not bool(next["floor"]):
			return edge
		top = next["y"]
		var end := _face_end(next, z)
		var stop := _first_in(edge, end, _runout(), _body_height(top))
		if _before(stop, end):
			return stop
		# Something under a lip high lies on this floor: it carries the run on if it is floor too.
		var rise := _first_in(edge, end, _line(z), Vector2(top + CourseLaw.EPS, top + _lip))
		if not _before(edge, rise):
			return edge
		edge = rise
	return edge


## The nearest end that holds over `MIN_SPAN` of the depth: anything thinner is a seam, along the
## leg as across it.
func _nearest_end(profile: Array[Vector3]) -> float:
	var nearest := profile[0].z
	var found := false
	for limit in profile:
		var held := 0.0
		for stretch in profile:
			held = 0.0 if _before(limit.z, stretch.z) else held + stretch.y - stretch.x
			if held > minf(CourseLaw.MIN_SPAN, _depth) - CourseLaw.EPS:
				if not found or _before(limit.z, nearest):
					nearest = limit.z
				found = true
				break
	return nearest


## Whether the walk meets `a` before `b`.
func _before(a: float, b: float) -> bool:
	return _side * (b - a) > CourseLaw.EPS


func _runout() -> Vector2:
	return Vector2(_z_lip - _depth + CourseLaw.EPS, _z_lip - CourseLaw.EPS)


func _line(z: float) -> Vector2:
	return Vector2(z - CourseLaw.EPS, z + CourseLaw.EPS)


func _body_height(top: float) -> Vector2:
	return Vector2(top + _lip, top + _height - CourseLaw.EPS)
