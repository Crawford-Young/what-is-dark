class_name RidesCheck
extends Node
## The download's check of itself (issue #26): `WhatIsDarkRides.exe --headless -- --check-rides`.
## It works the real list with key presses, rides every entry for a few seconds, comes back each
## time, reads both files of the recording and prints a line per ride. Exits 0 only when every ride
## opened, moved, was recorded and left nothing behind, and nothing in the program raised an error or
## a warning.

const ARGUMENT := "--check-rides"
const NODE_NAME := "RidesCheck"
const RIDE_TICKS := 360  ## three seconds
const PATIENCE := 180.0  ## seconds any one step may take; drawing in software is slow

var _trouble := Trouble.new()


## Counts what the engine logs as an error or a warning, from any thread.
class Trouble:
	extends Logger

	var _count := 0
	var _lock := Mutex.new()

	func count() -> int:
		_lock.lock()
		var counted := _count
		_lock.unlock()
		return counted

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		_lock.lock()
		_count += 1
		_lock.unlock()


static func is_asked_for() -> bool:
	return ARGUMENT in OS.get_cmdline_user_args()


func _init() -> void:
	name = NODE_NAME


func _ready() -> void:
	OS.add_logger(_trouble)
	_run()


func _exit_tree() -> void:
	OS.remove_logger(_trouble)


func _run() -> void:
	await _until(func() -> bool: return _menu() != null)
	var beside := get_tree().root.get_child_count()
	var entries := RideEntries.all()
	var passed := 0
	for i in entries.size():
		var before := _trouble.count()
		var problems: Array[String] = []
		var report := await _ride(i, entries[i], beside, problems)
		if _trouble.count() > before:
			problems.append("%d errors or warnings" % (_trouble.count() - before))
		passed += int(problems.is_empty())
		print("RIDE %d %s %s %s" % [
			i + 1, entries[i]["id"], report, "ok" if problems.is_empty() else "FAILED: " + "; ".join(problems)
		])
	print("RIDES passed=%d of %d errors=%d" % [passed, entries.size(), _trouble.count()])
	get_tree().quit(0 if passed == entries.size() and _trouble.count() == 0 else 1)


## One ride, there and back. Adds what went wrong to `problems`; returns the counts to print.
func _ride(index: int, entry: Dictionary, beside: int, problems: Array[String]) -> String:
	if _menu() == null:
		problems.append("the list was not there")
		return "-"
	_menu().ride_buttons()[index].grab_focus()
	_press(KEY_ENTER)
	if not await _until(func() -> bool: return _session() != null and _session().is_riding()):
		problems.append("did not open")
		return "-"
	var scene := get_tree().current_scene
	if scene.scene_file_path != entry["scene"]:
		problems.append("opened %s" % scene.scene_file_path)
	var recorder := _session().recorder
	var frames := _session().frames
	var player := scene.get_node("Player") as Player
	var from := player.global_position
	Input.action_press(&"move_forward")
	if not await _until(func() -> bool: return recorder.rows >= RIDE_TICKS or not recorder.is_open()):
		problems.append("recorded only %d ticks" % recorder.rows)
	Input.action_release(&"move_forward")
	var moved := from.distance_to(player.global_position)
	if moved < 1.0:
		problems.append("the rider did not move")
	var loop := "-"
	var course := scene as Course
	if course:
		_press(KEY_L)
		if not await _until(func() -> bool: return course.loop_logic.loop_count == 1):
			problems.append("L did not step the loop")
		loop = str(course.loop_logic.loop_count)
		var drawn := frames.rows
		# The loop's own frames; with none so far there are none to wait for.
		if drawn > 0:
			await _until(func() -> bool: return frames.rows > drawn + 1 or not frames.is_open())

	_press(RideSession.BACK_KEY)
	if not await _until(func() -> bool: return _menu() != null and _session() == null):
		problems.append("did not come back to the list")
	if get_tree().root.get_child_count() != beside:
		problems.append("left a node behind")
	if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		problems.append("left the mouse caught")
	if get_tree().paused or Engine.time_scale != 1.0:
		problems.append("left the clock changed")

	var recorded := FileAccess.get_file_as_string(recorder.path)
	var lines := recorded.count("\n") - 1  # the header's
	if lines != recorder.rows or lines < RIDE_TICKS:
		problems.append("recording has %d rows of %d ticks" % [maxi(lines, 0), recorder.rows])
	_read_frames(recorder, frames, "" if loop == "-" else loop, problems)
	for path: String in [recorder.path, frames.path]:
		var word := found_in(values(rows_of(path)), personal_words())
		if word:
			problems.append("the recording says \"%s\"" % word)
	return "ticks=%d moved=%.1fm loop=%s recording=%s bytes=%d frames=%d" % [
		recorder.rows, moved, loop, recorder.path.get_file(), recorded.to_utf8_buffer().size(),
		frames.rows
	]


## The frames file must hold every frame of this ride: the same stem, the same clock, the loop the
## course ended on (`loop`, empty where there is none), and the settings on its first row.
func _read_frames(
	recorder: RideRecorder, frames: FrameRecorder, loop: String, problems: Array[String]
) -> void:
	if frames.path != FrameLog.path_beside(recorder.path):
		problems.append("the frames are in %s" % frames.path.get_file())
	var rows := rows_of(frames.path)
	if rows.size() < 3 or rows.size() - 1 != frames.rows:
		problems.append("the frames file has %d rows of %d" % [maxi(rows.size() - 1, 0), frames.rows])
		return
	if rows[1].slice(FrameLog.COLUMNS.find("card")).has(""):
		problems.append("the first frame lacks a setting: %s" % ",".join(rows[1]))
	if not RideSession.is_headless():
		problems.append_array(drawn_problems(rows, get_tree().root.size))
	var last := rows[-1]
	if loop and last[FrameLog.COLUMNS.find("loop")] != loop:
		problems.append("the last frame says loop %s" % last[FrameLog.COLUMNS.find("loop")])
	# The ride file's last tick lies within the last frame or so.
	var ticks := FileAccess.get_file_as_string(recorder.path).strip_edges().split("\n")
	var apart := absf(last[0].to_float() - ticks[-1].get_slice(",", 0).to_float())
	if apart > 1.0 + last[1].to_float() / 1000.0:
		problems.append("the frames end %.1f s from the ride's end" % apart)


## What only a real renderer can get wrong: the graphics card's time, and the window as it is now.
static func drawn_problems(rows: Array[PackedStringArray], window: Vector2i) -> Array[String]:
	var problems: Array[String] = []
	var is_measured := false
	var said := ""
	for row in rows.slice(1):
		is_measured = is_measured or row[FrameLog.COLUMNS.find("gpu_ms")].to_float() > 0.0
		if row[FrameLog.COLUMNS.find("window")]:
			said = row[FrameLog.COLUMNS.find("window")]
	if not is_measured:
		problems.append("no frame has the graphics card's time")
	if said != "%dx%d" % [window.x, window.y]:
		problems.append("the window is %dx%d, the frames say %s" % [window.x, window.y, said])
	return problems


## A recording's lines as cells, the header first.
static func rows_of(path: String) -> Array[PackedStringArray]:
	var rows: Array[PackedStringArray] = []
	var file := FileAccess.open(path, FileAccess.READ)
	while file and file.get_position() < file.get_length():
		rows.append(file.get_csv_line())
	return rows


## What the computer had to say in a recording, a cell a line. The rest is the program's own words,
## which may well be somebody's name: the header, the station, "enabled", "vulkan" and the numbers.
static func values(rows: Array[PackedStringArray]) -> String:
	var own_words := FrameRecorder.VSYNC + ([
		FrameLog.UNKNOWN, RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_current_rendering_method(),
	] as Array[String])
	var said := PackedStringArray()
	for row in rows.slice(1):
		for i in row.size():
			if rows[0][i] == "station" or row[i].is_empty() or row[i].is_valid_float():
				continue
			said.append(" ".join(Array(row[i].split(" ")).filter(
				func(word: String) -> bool: return word not in own_words
			)))
	return "\n".join(said)


## What would say whose computer this is.
static func personal_words() -> PackedStringArray:
	var words := PackedStringArray([OS.get_user_data_dir(), OS.get_executable_path().get_base_dir()])
	for variable in ["USER", "USERNAME", "LOGNAME", "COMPUTERNAME", "HOSTNAME", "HOME", "USERPROFILE"]:
		words.append(OS.get_environment(variable))
	return words


## The first of `words` that `text` holds, whatever the case; a word of one or two letters is in
## any text, so it doesn't count.
static func found_in(text: String, words: PackedStringArray) -> String:
	for word in words:
		if word.length() > 2 and text.containsn(word):
			return word
	return ""


func _menu() -> RidesMenu:
	return get_tree().current_scene as RidesMenu


func _session() -> RideSession:
	return get_tree().root.get_node_or_null(RideSession.NODE_NAME) as RideSession


func _press(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		get_tree().root.push_input(event)


func _until(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + PATIENCE * 1000.0
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true
