class_name RideFrames
extends RefCounted
## Whether a ride ran smoothly, from the frames file beside it (issue #26): a row per drawn frame,
## its settings cells filled on the first row and again where one changed.
##
## The bar has two halves. Fewer than `BAR` of the frames may come late: more than `LATE` of the
## screen's own refresh, a quarter over so that a frame on time but measured a little off is not
## counted. And all but the longest must come at least `RATE_BAR` as fast as the screen can
## show them, because a screen that waits for the card (G-Sync, FreeSync) shows 116 a second on 144
## Hz with no frame late. Frames begun in the first `START_UP` seconds (loading, shader compiles) are counted
## apart, and each window, refresh rate and vsync the ride had is judged by its own frames.

const BAR := 0.01
const LATE := 1.25
## Why 97: a ride that passes the first half can still lose frames, up to 1 in 100, and each of them
## may stand for up to four refreshes: 1 / 1.03. Jitter averages out, a screen that says 144 and runs
## at 143.86 is off by 0.1 %, and the usual limit just under a waiting screen, 141 of 144, is 97.9 %.
const RATE_BAR := 0.97
const START_UP := 2.0
const SLOWEST := 0.01
const NEEDED: Array[String] = ["time_s", "frame_ms"]
const FALLBACK_HZ := 60.0  ## the bar when the file can't say the screen's own
## The drivers with Godot's frame queue, which is what sets `FrameLog.GPU_ROWS_LATE`.
const QUEUED_DRIVERS: Array[String] = ["vulkan", "d3d12"]
const _SETTINGS: Array[String] = ["card", "driver", "window", "refresh_hz", "vsync"]
const _ON_SCREEN: Array[String] = ["window", "refresh_hz", "vsync"]
## Seconds before a change that may already be under it: the recorder asks the screen that often.
const _ASKED := FrameRecorder.SETTINGS_USEC / 1000000.0
const _HOLE := 0.1  ## seconds without a frame's row that are told

var table: RideTable

var _refresh := PackedFloat64Array()  ## Hz on each row, 0 when unknown
var _screens: Array[String] = []  ## the window, refresh rate and vsync on each row, in words
var _changes: Array[String] = []
var _first := {}


func _init(from: RideTable) -> void:
	table = from
	var now := {}
	var screen := ""
	for row in table.size:
		var told := row == 0
		for setting in _SETTINGS:
			var cell := table.text(setting, row)
			if row == 0:
				_first[setting] = cell
			elif not cell.is_empty() and cell != now[setting]:
				_changes.append("At %.1f s: %s." % [
					table.number("time_s", row), _setting_words(setting, cell)
				])
			if row == 0 or not cell.is_empty():
				now[setting] = cell
				told = true
		var empty := table.number("time_s", row) - table.number("time_s", row - 1) if row > 0 else 0.0
		empty -= table.number("frame_ms", row) / 1000.0
		if empty > _HOLE:
			_changes.append("At %.1f s: no frames for %.1f s before it (window minimised, or rows missing)." % [
				table.number("time_s", row), empty
			])
		if told:
			screen = ", ".join(_ON_SCREEN.map(func(setting: String) -> String:
				return _setting_words(setting, now[setting])
			))
		_screens.append(screen)
		var hertz: String = now["refresh_hz"]
		_refresh.append(maxf(hertz.to_float(), 0.0) if hertz.is_valid_float() else 0.0)


func start_up() -> Array[int]:
	return _rows_where(func(row: int) -> bool: return _began(row) < START_UP)


func settled() -> Array[int]:
	return _rows_where(func(row: int) -> bool: return _began(row) >= START_UP)


## `time_s` is a frame's end, so a first frame that takes 8 s still belongs to the start-up.
func _began(row: int) -> float:
	return table.number("time_s", row) - table.number("frame_ms", row) / 1000.0


## Over `rows`: how many `frames`, how many `per_second` (frames over the time they took), the
## longest, `worst_ms`, on `worst_row`, the share that came `late`, `steady`, how many a second
## all but the longest one were, and `slow_ms`, the average of the slowest 1 %.
func stats(rows: Array) -> Dictionary:
	var times := PackedFloat64Array()
	var total := 0.0
	var late := 0
	var worst_row := -1
	for row: int in rows:
		var ms := table.number("frame_ms", row)
		times.append(ms)
		total += ms
		late += int(ms > LATE * 1000.0 / _hertz(row))
		if worst_row < 0 or ms > table.number("frame_ms", worst_row):
			worst_row = row
	var worst := table.number("frame_ms", worst_row) if worst_row >= 0 else 0.0
	return {
		"frames": times.size(), "per_second": times.size() * 1000.0 / total if total > 0.0 else 0.0,
		"steady": (times.size() - 1) * 1000.0 / (total - worst) if total > worst else 0.0,
		"worst_ms": worst, "worst_row": worst_row,
		"late": float(late) / times.size() if not times.is_empty() else 0.0,
		"slow_ms": _slowest(times),
	}


func lines() -> Array[String]:
	var lacking := table.missing(NEEDED)
	var unread := table.size == 0 or not table.in_order
	if unread or not lacking.is_empty():
		var why := " ".join(table.problems) if unread else (
			"This is no frames file: it has no %s column." % ", ".join(lacking)
		)
		return ["Frames: no answer. %s" % why]
	var said: Array[String] = []
	for problem in table.problems:
		said.append("The frames file: %s" % problem)
	var by_screen := {}
	for row in _surely_on(settled()):
		by_screen.get_or_add(_screens[row], []).append(row)
	if by_screen.is_empty():
		said.append("Frames: no verdict, the ride ended within its start-up.")
	for screen: String in by_screen:
		var of := "Frames" if by_screen.size() == 1 else "Frames in %s" % screen
		said.append_array(_settled_lines(of, by_screen[screen]))
	said.append(_start_up_line())
	var settings: Array[String] = []
	for setting in _SETTINGS:
		settings.append(_setting_words(setting, _first[setting]))
	if settings[0] == "card unknown":
		settings[0] = "Card unknown"
	said.append("; ".join(settings) + ".")
	said.append_array(_changes)
	return said


## The first row's frame time runs from the ride's own start: it is the loading, not a stall.
func _start_up_line() -> String:
	var line := "Not counted above: the first frame, with the loading in it, %.1f ms" % (
		table.number("frame_ms", 0)
	)
	var early := stats(start_up().filter(func(row: int) -> bool: return row > 0))
	if early["frames"] == 0:
		return line + "."
	return line + "; the rest of the first %.0f s, %s, longest %.1f ms." % [
		START_UP, RideLaps.amount(early["frames"], "frame"), early["worst_ms"]
	]


## `rows` without those in the last `_ASKED` seconds before the screen's settings changed.
func _surely_on(rows: Array[int]) -> Array[int]:
	var sure: Array[int] = []
	var changed := INF
	for i in range(rows.size() - 1, -1, -1):
		if i + 1 < rows.size() and _screens[rows[i]] != _screens[rows[i + 1]]:
			changed = table.number("time_s", rows[i + 1])
		if changed - table.number("time_s", rows[i]) > _ASKED:
			sure.append(rows[i])
	sure.reverse()
	return sure


## The answer for `rows`, all with the same settings, which `of` names when there were others.
func _settled_lines(of: String, rows: Array) -> Array[String]:
	if rows.size() * BAR <= 1.0:  # one late frame would decide it
		return ["%s: no verdict, too few frames after its start-up." % of]
	var all := stats(rows)
	var in_time: bool = all["late"] < BAR
	var enough: bool = all["steady"] >= RATE_BAR * _hertz(rows[0])
	var why: Array[String] = []
	if not in_time or enough:
		why.append("%.1f %% of frames came late (the bar: under %.0f %%)" % [
			all["late"] * 100.0, BAR * 100.0
		])
	if not enough:
		why.append("%.0f a second, below %s%.0f" % [
			all["steady"], "the screen's " if _refresh[rows[0]] > 0.0 else "", _hertz(rows[0])
		])
	var said: Array[String] = [
		"%s: %s %s: %s." % [
			of, "keeps up with" if in_time and enough else "does NOT keep up with", _screen(rows[0]),
			", ".join(why),
		],
		"%.1f a second on average; the slowest 1 %% took %.1f ms (%.0f a second)." % [
			all["per_second"], all["slow_ms"], 1000.0 / all["slow_ms"]
		],
		"Longest stall %.1f ms (%.0f a second), %.1f s into the ride%s." % [
			all["worst_ms"], 1000.0 / all["worst_ms"], table.number("time_s", all["worst_row"]),
			_loop_words(all["worst_row"]),
		],
		_gpu_line(rows),
	]
	var by_loop := {}
	for row in rows:
		var loop := table.number("loop", row)
		if not is_nan(loop):
			by_loop.get_or_add(int(loop), []).append(row)
	for loop: int in by_loop:
		var here := stats(by_loop[loop])
		said.append("Loop %d: %.1f a second, %.1f %% late, longest %.1f ms." % [
			loop, here["per_second"], here["late"] * 100.0, here["worst_ms"]
		])
	return said


## A frame's time stands `FrameLog.GPU_ROWS_LATE` rows below it, so the ride's first rows, which
## still carry the times of the ride before, are read for no frame.
func _gpu_line(rows: Array) -> String:
	var times := PackedFloat64Array()
	var total := 0.0
	for row: int in rows:
		var told := row + FrameLog.GPU_ROWS_LATE
		var ms := table.number("gpu_ms", told) if told < table.size else NAN
		if not is_nan(ms):
			times.append(ms)
			total += ms
	if times.is_empty():
		return "The card's own time was not measured."
	var driver: String = _first["driver"]
	if not QUEUED_DRIVERS.any(func(queued: String) -> bool: return driver.begins_with(queued)):
		return "The card's own time can't be matched to its frames with this driver."
	return "The card itself needed %.1f ms a frame on average, %.1f ms in the slowest 1 %%." % [
		total / times.size(), _slowest(times)
	]


func _screen(row: int) -> String:
	if _refresh[row] > 0.0:
		return "the %.0f Hz screen" % _refresh[row]
	return "%.0f a second (the screen's refresh rate is unknown)" % FALLBACK_HZ


func _hertz(row: int) -> float:
	return _refresh[row] if _refresh[row] > 0.0 else FALLBACK_HZ


func _loop_words(row: int) -> String:
	var loop := table.number("loop", row)
	return "" if is_nan(loop) else " (loop %d)" % int(loop)


func _rows_where(keep: Callable) -> Array[int]:
	var rows: Array[int] = []
	for row in table.size:
		if keep.call(row):
			rows.append(row)
	return rows


static func _slowest(times: PackedFloat64Array) -> float:
	if times.is_empty():
		return 0.0
	var sorted := times.duplicate()
	sorted.sort()
	var count := ceili(sorted.size() * SLOWEST)
	var total := 0.0
	for i in count:
		total += sorted[sorted.size() - 1 - i]
	return total / count


static func _setting_words(setting: String, cell: String) -> String:
	match setting:
		"card":
			return "card unknown" if cell in ["", "unknown"] else cell
		"refresh_hz":
			return "%s Hz" % cell if cell.is_valid_float() else "refresh rate unknown"
	return "%s %s" % [setting, "not given" if cell.is_empty() else cell]
