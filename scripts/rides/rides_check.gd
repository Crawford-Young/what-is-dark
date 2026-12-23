class_name RidesCheck
extends Node
## The download's check of itself (issue #26): `WhatIsDarkRides.exe --headless -- --check-rides`.
## It works the real list with key presses, rides every entry for a few seconds, comes back each
## time, reads the recording and prints a line per ride. Exits 0 only when every ride opened, moved,
## was recorded and left nothing behind, and nothing in the program raised an error or a warning.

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
	var player := scene.get_node("Player") as Player
	var from := player.global_position
	Input.action_press(&"move_forward")
	if not await _until(func() -> bool: return recorder.rows >= RIDE_TICKS):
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
	return "ticks=%d moved=%.1fm loop=%s recording=%s bytes=%d" % [
		recorder.rows, moved, loop, recorder.path.get_file(), recorded.to_utf8_buffer().size()
	]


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
