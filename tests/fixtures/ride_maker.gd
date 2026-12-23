extends RefCounted
## Builds a ride file tick by tick for the ride report's tests (issue #26): straight moves, holds
## and jumps, with progress read off the place's own line. `columns` picks the format: the old
## files' or part 1's, with `held` and `glance` at the end.

const TICKS := 120.0
const OLD: Array[String] = [
	"time_s", "tick", "x", "y", "z", "vx", "vy", "vz", "on_floor", "riding", "view_yaw_deg",
	"progress_m", "loop", "void_gap_m", "station",
]

var columns: Array[String] = OLD.duplicate()
var at := Vector3.ZERO
var gap := 40.0
var loop := 0
var tick := 0
var rows := 0

var _place: RidePlace
var _last := Vector3.ZERO
var _lines := PackedStringArray()


func _init(place: RidePlace, start: Vector3) -> void:
	_place = place
	at = start


func with_new_columns() -> RefCounted:
	columns = OLD.duplicate()
	columns.append_array(["held", "glance"])
	return self


## A straight move to `to` at a constant speed, the last row standing at `to`.
func go(to: Vector3, speed: float, cells := {}) -> RefCounted:
	var from := at
	var count := maxi(roundi(from.distance_to(to) / speed * TICKS), 1)
	var velocity := (to - from).normalized() * speed
	for i in count:
		at = from.lerp(to, float(i + 1) / count)
		_row(velocity, cells)
	return self


## The same place for a while, with whatever velocity the row still carries.
func stay(seconds: float, velocity := Vector3.ZERO, cells := {}) -> RefCounted:
	for i in roundi(seconds * TICKS):
		_row(velocity, cells)
	return self


## A course fall as `SwallowDirector` does it: held, moved to `marker`, held a little more.
func fall_to(marker: Vector3) -> RefCounted:
	stay(0.12, Vector3(0, -20, 0), {"held": 1})
	at = marker
	gap = 6.0
	return stay(0.18, Vector3.ZERO, {"held": 1})


## A course catch: the gap closed, 3.1 s in the dark, one marker back, the dark 18 m behind.
func catch_to(marker: Vector3) -> RefCounted:
	gap = 0.0
	stay(3.1, Vector3(0, 0, -1), {"held": 1, "on_floor": 1})
	at = marker
	gap = 18.0
	return stay(0.8, Vector3.ZERO, {"held": 1})


func text() -> String:
	return ",".join(PackedStringArray(columns)) + "\n" + "\n".join(_lines) + "\n"


func table() -> RideTable:
	return RideTable.parse(text())


func trail() -> RideTrail:
	return RideTrail.new(table(), _place)


func _row(velocity: Vector3, extra: Dictionary) -> void:
	var progress := -at.z
	if _place.line:
		if rows == 0 or at.distance_to(_last) > 5.0:
			_place.line.reseed(_place.line.nearest(at))
		progress = _place.line.track(at)
	_last = at
	var cells := {
		"time_s": tick / TICKS, "tick": tick, "x": at.x, "y": at.y, "z": at.z,
		"vx": velocity.x, "vy": velocity.y, "vz": velocity.z, "on_floor": 0, "riding": 0,
		"view_yaw_deg": 0.0, "progress_m": progress, "loop": loop, "void_gap_m": gap,
		"station": "", "held": 0, "glance": 0,
	}
	cells.merge(extra, true)
	var row := PackedStringArray()
	for column in columns:
		var value: Variant = cells[column]
		row.append("%.3f" % value if value is float else str(value))
	_lines.append(",".join(row))
	tick += 1
	rows += 1
