class_name LandingRunBox
extends LandingRun
## `LandingRun` read off box metadata, exactly: the depth is cut wherever a box begins or ends, not
## sampled, unless a box is askew.

var _boxes: Array[Dictionary]
var _is_floor: Callable
var _near: Array[Dictionary] = []


## `boxes` are the collector's rows in the leg's frame; `is_floor` tells a row's role.
func _init(capsule: Vector2, boxes: Array[Dictionary], is_floor: Callable) -> void:
	super(capsule)
	_boxes = boxes
	_is_floor = is_floor


func _profile(edge: float, top: float) -> Array[Vector3]:
	var runout := _runout()
	_near = _boxes.filter(func(row: Dictionary) -> bool:
		return float(row["z_max"]) > runout.x and float(row["z_min"]) < runout.y
	)
	var cuts: Array[float] = [0.0, _depth]
	for row in _near:
		for z: float in [row["z_min"], row["z_max"]]:
			if z > runout.x and z < runout.y:
				cuts.append(_z_lip - z)
	if not _near.all(is_true):
		var lines := ceili(_depth / CourseLaw.MIN_SPAN)
		for i in lines:
			cuts.append(_depth * i / lines)
	cuts.sort()
	var profile: Array[Vector3] = []
	for i in cuts.size() - 1:
		var from := cuts[i]
		var to := cuts[i + 1]
		if to > from:
			profile.append(Vector3(from, to, _walk(_z_lip - (from + to) * 0.5, edge, top)))
	return profile


func _surface(x: float, z: float, top: float) -> Dictionary:
	var best := {}
	for row in _near:
		if x < float(row["x_min"]) or x > float(row["x_max"]):
			continue
		var centre := _centre(row)
		var to_local := (row["basis"] as Basis).inverse()
		var size: Vector3 = row["size"]
		var hit: Variant = AABB(-size * 0.5, size).intersects_segment(
			to_local * Vector3(x - centre[0], top + _lip - centre[1], z - centre[2]),
			to_local * Vector3(x - centre[0], top - _lip - centre[1], z - centre[2])
		)
		if hit == null:
			continue
		var y: float = ((row["basis"] as Basis) * (hit as Vector3)).y + centre[1]
		if best.is_empty() or y > float(best["y"]):
			var flat := (row["basis"] as Basis).y.normalized().y > 1.0 - _FLAT
			# A box reaching past the look's start is met at its side, not on its top.
			var on_top := float(row["top"]) <= top + _lip
			best = {"y": y, "floor": flat and on_top and bool(_is_floor.call(row)), "row": row}
	return best


func _face_end(surface: Dictionary, z: float) -> float:
	var row: Dictionary = surface["row"]
	var top := float(row["top"])
	var span := _x_range(row, _line(z), Vector2(top - CourseLaw.EPS, top))
	return span.y if _side > 0.0 else span.x


func _first_in(from: float, to: float, z: Vector2, y: Vector2) -> float:
	var first := to
	for row in _boxes:
		var span := _x_range(row, z, y)
		if not span.is_finite():
			continue
		var enters := span.x if _side > 0.0 else span.y
		var leaves := span.y if _side > 0.0 else span.x
		if _before(from, leaves) and _before(enters, first):
			first = from if _before(enters, from) else enters
	return first


## The stretch of x a box fills within the z and y ranges; infinite when it fills none.
func _x_range(row: Dictionary, z: Vector2, y: Vector2) -> Vector2:
	if (
		float(row["z_max"]) < z.x or float(row["z_min"]) > z.y
		or float(row["top"]) < y.x or float(row["bottom"]) > y.y
	):
		return Vector2.INF
	if is_true(row):
		return Vector2(row["x_min"], row["x_max"])
	return _clipped_x_range(row, z, y)


## The same for a box askew or tilted: its faces clipped to the ranges.
func _clipped_x_range(row: Dictionary, z: Vector2, y: Vector2) -> Vector2:
	var centre := _centre(row)
	var basis: Basis = row["basis"]
	var half: Vector3 = (row["size"] as Vector3) * 0.5
	var planes: Array[Plane] = [
		Plane(Vector3.UP, y.y - centre[1]), Plane(Vector3.DOWN, centre[1] - y.x),
		Plane(Vector3.BACK, z.y - centre[2]), Plane(Vector3.FORWARD, centre[2] - z.x),
	]
	var span := Vector2(INF, -INF)
	for axis in 3:
		for sign_ in [-1.0, 1.0]:
			var corners := PackedVector3Array()
			for uv: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var corner := Vector3.ZERO
				corner[axis] = sign_ * half[axis]
				corner[(axis + 1) % 3] = uv.x * half[(axis + 1) % 3]
				corner[(axis + 2) % 3] = uv.y * half[(axis + 2) % 3]
				corners.append(basis * corner)
			for plane in planes:
				corners = Geometry3D.clip_polygon(corners, plane)
			for corner in corners:
				span.x = minf(span.x, corner.x + centre[0])
				span.y = maxf(span.y, corner.x + centre[0])
	return span if span.x <= span.y else Vector2.INF


## In doubles: a `Vector3` far from the origin would round it.
func _centre(row: Dictionary) -> Array[float]:
	return [
		(float(row["x_min"]) + float(row["x_max"])) * 0.5,
		(float(row["bottom"]) + float(row["top"])) * 0.5,
		(float(row["z_min"]) + float(row["z_max"])) * 0.5,
	]
