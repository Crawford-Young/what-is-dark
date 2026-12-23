class_name RideLog
extends RefCounted
## A ride recording's file format (issue #26): CSV, one row per physics tick. A column the scene
## has nothing for stays empty. About 0.6 MB a minute.
##
## `time_s` is the wall clock since the ride began, `tick` the engine's physics tick: a frame's
## ticks come in a bunch, so a gap between bunches is a slow frame.

const DIR := "user://rides"
const COLUMNS: Array[String] = [
	"time_s", "tick", "x", "y", "z", "vx", "vy", "vz", "on_floor", "riding", "view_yaw_deg",
	"progress_m", "loop", "void_gap_m", "station",
]


static func header() -> String:
	return ",".join(PackedStringArray(COLUMNS))


static func row(sample: Dictionary) -> String:
	var cells := PackedStringArray()
	for column in COLUMNS:
		cells.append(_cell(sample.get(column)))
	return ",".join(cells)


## `when` is `Time.get_datetime_dict_from_system()`'s dictionary.
static func file_name(ride_id: String, when: Dictionary) -> String:
	return "%s_%04d-%02d-%02d_%02d-%02d-%02d.csv" % [
		ride_id, when["year"], when["month"], when["day"], when["hour"], when["minute"], when["second"]
	]


static func _cell(value: Variant) -> String:
	match typeof(value):
		TYPE_NIL:
			return ""
		TYPE_BOOL:
			return "1" if value else "0"
		TYPE_FLOAT:
			return "%.3f" % value
	var text := str(value)
	if "," in text or "\"" in text:
		return "\"%s\"" % text.replace("\"", "\"\"")
	return text
