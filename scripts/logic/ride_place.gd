class_name RidePlace
extends RefCounted
## What a course's recording is read against (issue #26): its line, door, fall rule and, for a
## zone, its boxes. All of it comes from the course's own spec or sidecar.

var door_progress := INF
var fall_y := -INF
var fall_depth := 0.0
var line: CourseProgress  ## null when the fall rule needs no line (`fall_depth` 0)
var boxes: Array[Dictionary] = []  ## `ZoneSpec.boxes`; empty when the course has no sidecar

const FOOT := 0.35  ## the rider's capsule radius: how far past an edge they can still stand
const TOP := 0.15  ## how far their feet may lie off the box's top: they sink 0.07 at an edge

var _by_loop: Dictionary[int, Array] = {}


## The place a ride id is ridden on, or null for a ride that is no course.
static func for_ride(id: String) -> RidePlace:
	match id:
		"kitchen":
			return _from_zone(ZoneSpec.load_files(Kitchen.SIDECAR_PATH, Kitchen.DECL_PATH))
		"kitchen-dressed":
			return _from_zone(ZoneSpec.load_files(KitchenLook.SIDECAR_PATH, KitchenLook.DECL_PATH))
		"first-course":
			return _from_spec(Slice.spec())
		"first-course-blocks":
			return _from_spec(preload("res://scripts/slice_blocks.gd").spec())
	return null


## Every box as it stands at `loop`, eroded the way `Course` does it: its `name`, `low` and `high`
## corner.
func boxes_at(loop: int) -> Array:
	if not _by_loop.has(loop):
		var scale := ErosionLogic.world_scale(loop)
		_by_loop[loop] = boxes.map(func(box: Dictionary) -> Dictionary: return _at_scale(box, scale))
	return _by_loop[loop]


## The box a rider on the floor at `at` (their feet) stands on at `loop`, or "".
func box_under(at: Vector3, loop := 0) -> String:
	var found := ""
	var best := INF
	for box: Dictionary in boxes_at(loop):
		var low: Vector3 = box["low"]
		var high: Vector3 = box["high"]
		if absf(at.y - high.y) > TOP:
			continue
		var past := maxf(maxf(low.x - at.x, at.x - high.x), maxf(low.z - at.z, at.z - high.z))
		if past <= FOOT and maxf(past, 0.0) < best:
			best = maxf(past, 0.0)
			found = box["name"]
	return found


func box_named(box_name: String) -> Dictionary:
	for box in boxes:
		if box["name"] == box_name:
			return box
	return {}


## `Course`'s fall rule on one row of a recording, whose numbers are rounded to a millimetre.
func is_fallen(y: float, progress: float) -> bool:
	var line_y := line.point_at(progress).y if line else 0.0
	return CourseProgress.has_fallen(y - 0.001, fall_y, line_y, fall_depth)


static func _at_scale(box: Dictionary, scale: float) -> Dictionary:
	var center: Vector3 = box["center"]
	var size: Vector3 = box["size"]
	var erode: Dictionary = box.get("erode", {})
	if not erode.is_empty():
		var axis: int = erode["axis"]
		var pinned := ErosionLogic.pinned_axis(
			center[axis], size[axis], ErosionLogic.eroded_size(size[axis], erode["min"], scale),
			erode["anchor"]
		)
		center[axis] = pinned.x
		size[axis] = pinned.y
	return {"name": box["name"], "low": center - size / 2.0, "high": center + size / 2.0}


static func _from_spec(spec: CourseSpec) -> RidePlace:
	var place := RidePlace.new()
	place.door_progress = spec.door_progress
	place.fall_y = spec.fall_y
	place.fall_depth = spec.fall_depth
	return place


static func _from_zone(zone: ZoneSpec) -> RidePlace:
	var place := _from_spec(zone.course_spec())
	place.boxes = zone.boxes
	# The same baked points the course tracks progress on, so heights along it agree.
	var curve := Curve3D.new()
	for point in zone.path:
		curve.add_point(point)
	place.line = CourseProgress.new(curve.get_baked_points())
	return place
