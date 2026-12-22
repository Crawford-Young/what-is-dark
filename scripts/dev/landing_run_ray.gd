class_name LandingRunRay
extends LandingRun
## `LandingRun` read off the live physics space. Rays find the surfaces and a box swept along the
## run finds what stands on it, however thin; every size here is measured. The one thing handed in
## is which bodies declare themselves floor, because a role is intent and no ray can read it.

const _BISECTIONS := 20
## How far above and below its height a surface is looked for: `CourseAudit`'s face window.
const _FACE_ABOVE := 0.02
const _FACE_BELOW := 0.1

var casts := 0

var _space: PhysicsDirectSpaceState3D
var _leg: Dictionary
var _exclude: Array[RID]
var _floors: Array
var _ends := {}  ## body -> the end its top was last found to have, on this side
var _firsts := {}  ## a `_first_in` over the whole runout -> its answer


func _init(
	capsule: Vector2, space: PhysicsDirectSpaceState3D, leg: Dictionary, exclude: Array[RID],
	floors: Array
) -> void:
	super(capsule)
	_space = space
	_leg = leg
	_exclude = exclude
	_floors = floors


## The landing's whole width: `own` its left and right edge, `near_top` roughly its height.
func width(body: Object, near_top: float, own: Vector2, z_lip: float) -> float:
	var middle := (own.x + own.y) * 0.5
	var hit := _cast(
		middle, z_lip - CourseLaw.EPS, near_top + _FACE_ABOVE, near_top - _FACE_BELOW, false
	)
	if hit.is_empty() or hit["collider"] != body:
		return own.y - own.x
	var top := (hit["position"] as Vector3).y
	var depth := CourseLaw.CHASM_RUNOUT_MIN
	if not _is_top(body, middle, z_lip - depth + CourseLaw.EPS, top):
		depth = _bisect(CourseLaw.EPS, depth, func(d: float) -> bool:
			return _is_top(body, middle, z_lip - d, top)
		)
	var ends := Vector2.ZERO
	for side: float in [-1.0, 1.0]:
		if side < 0.0:
			ends.x = reach(middle, own.x, top, side, z_lip, depth)
		else:
			ends.y = reach(middle, own.y, top, side, z_lip, depth)
	return ends.y - ends.x


## Lines no further apart than `MIN_SPAN`, so no hole that counts slips between two; where two
## neighbouring lines end apart, the depth at which the run changes is bisected.
func _profile(edge: float, top: float) -> Array[Vector3]:
	var lines := ceili(_depth / CourseLaw.MIN_SPAN)
	var step := _depth / lines
	var profile: Array[Vector3] = []
	var from := 0.0
	var end := _walk(_z_lip - step * 0.5, edge, top)
	for i in range(1, lines):
		var d := (i + 0.5) * step
		var next := _walk(_z_lip - d, edge, top)
		var to := d - step * 0.5
		if absf(next - end) > CourseLaw.MIN_SPAN:
			var here := end
			to = _bisect(d - step, d, func(at: float) -> bool:
				var found := _walk(_z_lip - at, edge, top)
				return absf(found - here) < absf(found - next)
			)
		profile.append(Vector3(from, to, end))
		from = to
		end = next
	profile.append(Vector3(from, _depth, end))
	return profile


func _surface(x: float, z: float, top: float) -> Dictionary:
	var hit := _cast(x, z, top + _lip, top - _lip, true)
	if hit.is_empty():
		return {}
	var flat := (hit["normal"] as Vector3).y > 1.0 - _FLAT
	return {
		"y": (hit["position"] as Vector3).y,
		"floor": flat and _floors.has(hit["collider"]),
		"body": hit["collider"],
		"x": x,
	}


func _face_end(surface: Dictionary, z: float) -> float:
	var body: Object = surface["body"]
	var top: float = surface["y"]
	var x: float = surface["x"]
	var known: float = _ends.get(body, x)
	if (
		_before(x, known)
		and _is_top(body, known - _side * CourseLaw.EPS, z, top)
		and not _is_top(body, known + _side * CourseLaw.EPS, z, top)
	):
		return known
	var past := 1.0
	while _is_top(body, x + _side * past, z, top):
		past *= 2.0
	var end := _bisect(x, x + _side * past, func(at: float) -> bool: return _is_top(body, at, z, top))
	_ends[body] = end
	return end


func _first_in(from: float, to: float, z: Vector2, y: Vector2) -> float:
	var key := [from, to, z, y]
	if _firsts.has(key):
		return _firsts[key]
	var first := to
	if _is_filled(from, to, z, y):
		first = _bisect(from, to, func(at: float) -> bool: return not _is_filled(from, at, z, y))
	_firsts[key] = first
	return first


## Whether any body reaches into the box between `from` and `to`.
func _is_filled(from: float, to: float, z: Vector2, y: Vector2) -> bool:
	var length := _side * (to - from) - CourseLaw.EPS
	if length <= 0.0:
		return false
	casts += 1
	var box := BoxShape3D.new()
	var turned := int(_leg["turns"]) % 2 == 1
	var deep := z.y - z.x
	box.size = Vector3(deep if turned else length, y.y - y.x, length if turned else deep)
	var at := CourseLegs.world_xz(_leg, to - _side * length * 0.5, (z.x + z.y) * 0.5)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform.origin = Vector3(at[0], (y.x + y.y) * 0.5, at[1])
	query.exclude = _exclude
	return not _space.intersect_shape(query, 1).is_empty()


## Whether the surface at (x, z) is `body`'s, at the height `top`.
func _is_top(body: Object, x: float, z: float, top: float) -> bool:
	var hit := _cast(x, z, top + _FACE_ABOVE, top - _FACE_BELOW, false)
	return not hit.is_empty() and hit["collider"] == body


func _cast(x: float, z: float, y_from: float, y_to: float, from_inside: bool) -> Dictionary:
	casts += 1
	var at := CourseLegs.world_xz(_leg, x, z)
	var query := PhysicsRayQueryParameters3D.create(
		Vector3(at[0], y_from, at[1]), Vector3(at[0], y_to, at[1])
	)
	query.exclude = _exclude
	query.hit_from_inside = from_inside
	return _space.intersect_ray(query)


## The value between `yes`, where `holds` is true, and `no` where it stops being so.
func _bisect(yes: float, no: float, holds: Callable) -> float:
	for _i in _BISECTIONS:
		var mid := (yes + no) * 0.5
		if holds.call(mid):
			yes = mid
		else:
			no = mid
	return (yes + no) * 0.5
