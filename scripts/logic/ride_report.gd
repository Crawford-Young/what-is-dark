class_name RideReport
extends RefCounted
## What a recording says about its ride, in sentences (issue #26). `scripts/dev/ride_report_cli.gd`
## reads the files; this picks the answers: the ride's own from `answers()`, then the frames'.

## A file's name in its parts: the ride's own, `_frames` for its frames file, and the " (1)" a
## browser puts behind a second copy.
const _NAME := "^(.*?)(_frames)?( ?\\(\\d+\\))?\\.csv$"
## What a course's answer reads. The newer columns (`held`, `glance`) are not needed.
const NEEDED: Array[String] = [
	"time_s", "tick", "x", "y", "z", "vx", "vy", "vz", "on_floor", "riding", "progress_m", "loop",
	"void_gap_m",
]


## Ride id → the answer to that ride's question, a call from its `RideTable` to its sentences. Every
## ride of `RideEntries` has one; a lab's has a script of its own. `survey` builds a lab's scene to
## read it, which no script here may do: from a ride's id to its `RideLab` (`LabSurvey.of`).
static func answers(survey := Callable()) -> Dictionary:
	return {
		"kitchen": _course.bind("kitchen", RideKitchen.lines),
		"kitchen-dressed": _course.bind("kitchen-dressed", RideLaps.lines),
		"first-course-blocks": _course.bind("first-course-blocks", RideBlocks.lines),
		"first-course": _course.bind("first-course", RideLaps.lines),
		"pursuit-lab": _lab.bind("pursuit-lab", survey, RidePursuit.NEEDED, RidePursuit.lines),
		"gate-lab": _lab.bind("gate-lab", survey, RideLab.NEEDED, RideGate.lines),
		"obstacle-lab": _lab.bind("obstacle-lab", survey, RideLab.NEEDED, RideObstacle.lines),
		"surf-lab": _lab.bind("surf-lab", survey, RideLab.NEEDED, RideSurf.lines),
	}


## The `RideEntries` id a recording's name starts with, or "".
static func ride_id(file_name: String) -> String:
	var found := ""
	for entry in RideEntries.all():
		var id: String = entry["id"]
		if file_name.begins_with(id) and id.length() > found.length():
			found = id
	return found


## The recordings among a folder's file `names`, by name: each `ride` with its `frames`, "" for the
## one that is missing. A browser's copy goes with the copy of the same number, or else with the
## only one there is.
static func pair_up(names: PackedStringArray) -> Array[Dictionary]:
	var reads := RegEx.create_from_string(_NAME)
	var rides := {}  # the file's name by [the ride's, the copy's number]
	var frames := {}
	for file_name in names:
		var parts := reads.search(file_name)
		if parts:
			var kind := rides if parts.get_string(2).is_empty() else frames
			kind[[parts.get_string(1), parts.get_string(3)]] = file_name
	var pairs: Array[Dictionary] = []
	var used := {}
	for key: Array in rides:
		var same := frames.keys().filter(func(other: Array) -> bool: return other[0] == key[0])
		var its: Array = same[0] if same.size() == 1 else key
		pairs.append({"ride": rides[key], "frames": frames.get(its, "")})
		used[its] = true
	for key: Array in frames:
		if not used.has(key):
			pairs.append({"ride": "", "frames": frames[key]})
	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return named(a) < named(b))
	return pairs


## The name a pair goes by: the ride's, or its frames' without one, and no ".csv".
static func named(pair: Dictionary) -> String:
	return str(pair["ride"] if pair["ride"] else pair["frames"]).trim_suffix(".csv")


## Whether a file's text is a ride's or its frames', by its header, with a row under it. Null for a
## missing file.
static func is_recording(source: Variant) -> bool:
	if source == null:
		return false
	var text := str(source).strip_edges().split("\n", true, 1)
	var columns := text[0].strip_edges().split(",")
	return text.size() > 1 and columns.has("time_s") and (columns.has("tick") or columns.has("frame_ms"))


## The report on one ride. `ride` and `frames` are the two files' text, null for a missing file.
## A lab's ride needs the `survey`, see `answers()`.
static func lines(
	file_name: String, ride: Variant, frames: Variant, survey := Callable()
) -> Array[String]:
	var id := ride_id(file_name)
	var table: RideTable = RideTable.parse(ride) if ride != null else null
	var said: Array[String] = [_heading(id, file_name, table)]
	if table == null:
		said.append("The ride's own file is missing: only its frames are here.")
	else:
		said.append_array(_ride_lines(id, table, survey))
	if frames == null:
		said.append("No frames file beside this ride, so nothing on how smoothly it ran.")
	else:
		said.append_array(RideFrames.new(RideTable.parse(frames)).lines())
	return said


static func _heading(id: String, file_name: String, table: RideTable) -> String:
	var parts: Array[String] = [file_name]
	for entry in RideEntries.all():
		if entry["id"] == id:
			parts.push_front(entry["title"])
	if table != null and table.size > 0 and table.has("time_s"):
		parts.append("%.1f s" % table.number("time_s", table.size - 1))
	return ", ".join(parts) + ":"


static func _ride_lines(id: String, table: RideTable, survey: Callable) -> Array[String]:
	var said := table.problems.duplicate()
	if table.size > 0 and table.in_order:
		if id.is_empty():
			said.append("Its name does not say which ride this is: it should start with the ride's id.")
		else:
			said.append_array(answers(survey)[id].call(table))
	return said


static func _course(table: RideTable, id: String, answer: Callable) -> Array[String]:
	var lacking := table.missing(NEEDED)
	if not lacking.is_empty():
		return _foreign(lacking)
	return answer.call(RideTrail.new(table, RidePlace.for_ride(id)))


static func _lab(
	table: RideTable, id: String, survey: Callable, needed: Array, answer: Callable
) -> Array[String]:
	var lacking := table.missing(needed)
	if not lacking.is_empty():
		return _foreign(lacking)
	var lab: RideLab = survey.call(id)
	var start := lab.start_at(table, 0)
	if not lab.stations.has(start):
		return ["No answer: this lab has no start called \"%s\"." % start]
	return answer.call(RideTrail.new(table, lab.place), lab)


static func _foreign(lacking: Array[String]) -> Array[String]:
	return ["Not a ride recording this tool can read: it has no %s." % ", ".join(lacking)]
