extends GutTest
## The rides list and the way into a ride and back (issue #26), through the same calls the
## download makes. The built program checks itself on all seven rides: `--check-rides`.

const MENU := "res://scenes/rides.tscn"
const WAIT := 10.0

var _files: Array[String] = []


## The check without its run through the whole list, so one ride can be tried.
class OneRide:
	extends RidesCheck

	func _run() -> void:
		pass


class RefusedFrames:
	extends FrameRecorder

	func open(_ride_path: String, _started: int) -> bool:
		return false


func before_each() -> void:
	get_tree().change_scene_to_file(MENU)
	await wait_until(func() -> bool: return _menu() != null, WAIT)


func after_each() -> void:
	if _session():
		_session().free()
	get_tree().unload_current_scene()
	for path in _files:
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(FrameLog.path_beside(path))
	_files.clear()
	await wait_process_frames(2)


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


func _start(id: String) -> void:
	for i in RideEntries.all().size():
		if RideEntries.all()[i]["id"] == id:
			_menu().start(i)
	await wait_until(func() -> bool: return _session() != null and _session().is_riding(), WAIT)
	_files.append(_session().recorder.path)


func _go_back() -> void:
	_press(RideSession.BACK_KEY)
	await wait_until(func() -> bool: return _menu() != null and _session() == null, WAIT)


func _cells(line: String) -> Dictionary:
	var cells := line.split(",")
	var by_column := {}
	for i in RideLog.COLUMNS.size():
		by_column[RideLog.COLUMNS[i]] = cells[i]
	return by_column


func test_the_list_has_a_row_per_ride_with_all_its_words() -> void:
	var rows := _menu().ride_buttons()
	assert_eq(rows.size(), RideEntries.all().size())
	for i in rows.size():
		var words := ""
		for label: Label in rows[i].get_parent().find_children("*", "Label", true, false):
			words += label.text + "\n"
		for field in ["title", "judge", "keys"]:
			assert_string_contains(words, RideEntries.all()[i][field])


func test_the_list_starts_on_the_first_ride_and_the_arrows_move() -> void:
	assert_true(_menu().ride_buttons()[0].has_focus())
	_press(KEY_DOWN)
	assert_true(_menu().ride_buttons()[1].has_focus())
	_press(KEY_UP)
	assert_true(_menu().ride_buttons()[0].has_focus())


func test_enter_starts_the_ride_in_focus_and_the_back_key_returns_to_it() -> void:
	_menu().ride_buttons()[5].grab_focus()
	_press(KEY_ENTER)
	await wait_until(func() -> bool: return _session() != null and _session().is_riding(), WAIT)
	_files.append(_session().recorder.path)
	assert_eq(get_tree().current_scene.scene_file_path, "res://scenes/pursuit_lab.tscn")
	await _go_back()
	assert_not_null(_menu())
	assert_true(_menu().ride_buttons()[5].has_focus(), "the ride just ridden is in focus")


## The list's own words must fit: no scrolling at the smallest window the page is made for.
func test_the_list_fits_its_window() -> void:
	var before := get_tree().root.size
	for window: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(3840, 2160)]:
		get_tree().root.size = window
		await wait_process_frames(4)
		var page := _menu().get_node("Page") as Control
		assert_lte(page.get_combined_minimum_size().y, float(window.y), "%s high" % window)
		assert_lte(page.get_combined_minimum_size().x, float(window.x), "%s wide" % window)
		assert_almost_eq(
			float(_menu().get_theme_default_font_size()) / window.y,
			float(RidesMenu.FONT_SIZE) / RidesMenu.FONT_WINDOW, 0.001, "text grows with the window"
		)
	get_tree().root.size = before


func test_a_course_ride_records_the_lap_and_l_steps_the_loop() -> void:
	await _start("kitchen")
	var course := get_tree().current_scene as Kitchen
	await wait_physics_frames(30)
	_press(KEY_L)
	await wait_until(func() -> bool: return course.loop_logic.loop_count == 1, WAIT)
	await wait_physics_frames(60)
	assert_eq(course.loop_logic.loop_count, 1, "one press is one loop")
	var rows := _session().recorder.rows
	var path := _session().recorder.path
	await _go_back()

	var lines := FileAccess.get_file_as_string(path).strip_edges().split("\n")
	assert_eq(lines[0], RideLog.header())
	assert_eq(lines.size() - 1, rows, "a line per tick, all on disk")
	assert_gt(rows, 90)
	var last := _cells(lines[-1])
	assert_eq(last["loop"], "1")
	assert_ne(last["progress_m"], "")
	assert_ne(last["void_gap_m"], "")
	assert_eq(last["station"], "")
	assert_eq(int(_cells(lines[2])["tick"]) - int(_cells(lines[1])["tick"]), 1)


func test_a_ride_writes_its_frames_beside_it() -> void:
	await _start("kitchen")
	var course := get_tree().current_scene as Kitchen
	await wait_process_frames(10)
	course.loop_logic.advance_loop()
	await wait_process_frames(10)
	var path := _session().recorder.path
	var frames := _session().frames
	assert_eq(frames.path, FrameLog.path_beside(path))
	await _go_back()

	var lines := FileAccess.get_file_as_string(frames.path).strip_edges().split("\n")
	assert_eq(lines[0], RideLog.header(FrameLog.COLUMNS))
	assert_eq(lines.size() - 1, frames.rows, "a line per frame, all on disk")
	assert_gt(frames.rows, 15)
	assert_eq(lines[1].split(",")[3], "0")
	assert_eq(lines[-1].split(",")[3], "1")
	var ticks := FileAccess.get_file_as_string(path).strip_edges().split("\n")
	assert_almost_eq(
		lines[-1].get_slice(",", 0).to_float(), ticks[-1].get_slice(",", 0).to_float(), 0.5,
		"both files are on one clock"
	)


## Read off the files' own text: nothing of the rider or their computer, but their graphics card.
func test_neither_file_says_whose_computer_it_is() -> void:
	await _start("gate-lab")
	await wait_until(
		func() -> bool: return _session().frames.rows > 5 and _session().recorder.rows > 5, WAIT
	)
	var paths := [_session().recorder.path, _session().frames.path]
	await _go_back()
	var personal := RidesCheck.personal_words()
	personal.append(FileAccess.get_file_as_string("/etc/hostname").strip_edges())
	assert_gt(personal.size(), 2)
	for path: String in paths:
		var text := FileAccess.get_file_as_string(path)
		assert_gt(text.count("\n"), 5)
		assert_eq(RidesCheck.found_in(RidesCheck.values(RidesCheck.rows_of(path)), personal), "", path)
		assert_false("/" in text or "\\" in text, "a file path in %s" % path)
	assert_eq(RidesCheck.found_in("x C:\\Users\\Ada y", PackedStringArray(["ada"])), "ada")


## `held` is the course's own hold, not a rider who stands still.
func test_a_row_says_when_the_course_holds_the_rider() -> void:
	await _start("kitchen")
	var course := get_tree().current_scene as Kitchen
	var player := course.get_node("Player") as Player
	assert_false(RideRecorder.sample(course)["held"])
	player.global_position.y = course.fall_y - 5.0
	await wait_until(func() -> bool: return player.frozen, WAIT)
	assert_true(RideRecorder.sample(course)["held"])
	await wait_until(func() -> bool: return not player.frozen, WAIT)
	assert_false(RideRecorder.sample(course)["held"])


func test_a_row_tells_the_look_behind_key_from_turning_round() -> void:
	await _start("gate-lab")
	var lab := get_tree().current_scene
	var player := lab.get_node("Player") as Player
	Input.action_press(&"glance")
	await wait_physics_frames(60)
	var glanced := RideRecorder.sample(lab)
	Input.action_release(&"glance")
	await wait_physics_frames(60)
	assert_true(glanced["glance"])
	player.teleport(player.global_position, Vector3.BACK)
	await wait_physics_frames(3)
	var turned := RideRecorder.sample(lab)
	assert_false(turned["glance"])
	assert_almost_eq(absf(turned["view_yaw_deg"]), absf(glanced["view_yaw_deg"]), 1.0)


## Mouse up by `radians` of view, through the player's own input, then a tick to turn the head.
func _look(up: float, right := 0.0) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = Vector2(right, -up) / Player.MOUSE_SENS
	get_tree().root.push_input(event)
	await wait_physics_frames(20)


func test_a_row_says_how_far_up_or_down_the_view_is() -> void:
	await _start("gate-lab")
	var lab := get_tree().current_scene
	await wait_physics_frames(3)
	assert_almost_eq(float(RideRecorder.sample(lab)["view_pitch_deg"]), 0.0, 0.01, "level")
	await _look(0.5)
	assert_almost_eq(float(RideRecorder.sample(lab)["view_pitch_deg"]), rad_to_deg(0.5), 0.01, "up")
	await _look(-1.3)
	assert_almost_eq(float(RideRecorder.sample(lab)["view_pitch_deg"]), rad_to_deg(-0.8), 0.01, "down")


## The void's posture goes by the whole view vector: the two angles must give it back.
func test_the_view_can_be_rebuilt_from_yaw_and_pitch() -> void:
	await _start("gate-lab")
	var lab := get_tree().current_scene
	var player := lab.get_node("Player") as Player
	await _look(-1.0, 2.2)
	var sample := RideRecorder.sample(lab)
	var yaw := deg_to_rad(float(sample["view_yaw_deg"]))
	var pitch := deg_to_rad(float(sample["view_pitch_deg"]))
	var rebuilt := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	assert_almost_eq(rebuilt, player.camera_forward(), Vector3.ONE * 0.001)
	assert_lt(rebuilt.y, -0.8, "steeply down")
	assert_gt(absf(rebuilt.x), 0.3, "and turned")


func test_a_lab_ride_records_its_station_and_leaves_the_lap_empty() -> void:
	await _start("gate-lab")
	await wait_physics_frames(10)
	var sample := RideRecorder.sample(get_tree().current_scene)
	assert_eq(sample["station"], "RETRACT-15")
	for column in ["progress_m", "loop", "void_gap_m"]:
		assert_false(sample.has(column), column)


func test_the_pursuit_lab_records_its_void() -> void:
	await _start("pursuit-lab")
	await wait_physics_frames(10)
	var lab: Node = get_tree().current_scene
	var sample := RideRecorder.sample(lab)
	assert_almost_eq(
		float(sample["void_gap_m"]), lab.player_progress() - lab.void_logic.progress, 0.001
	)
	assert_eq(sample["loop"], 0)


## `riding` is the player's own rule read from outside: against a wall, in the air, moving on.
func test_a_sample_tells_a_wall_ride_from_a_fall() -> void:
	await _start("gate-lab")
	var player := get_tree().current_scene.get_node("Player") as Player
	player.teleport(Vector3(7.6, 6.0, 0.0), Vector3.FORWARD)
	player.velocity = Vector3(1.0, 0.0, -15.0)
	await wait_physics_frames(6)
	var ridden := RideRecorder.sample(get_tree().current_scene)
	assert_true(ridden["riding"])
	assert_false(ridden["on_floor"])
	assert_almost_eq(float(ridden["view_yaw_deg"]), 0.0, 0.01)
	player.teleport(Vector3(0.0, 6.0, 0.0), Vector3.RIGHT)
	player.velocity = Vector3(15.0, 0.0, 0.0)
	await wait_physics_frames(3)
	var falling := RideRecorder.sample(get_tree().current_scene)
	assert_false(falling["riding"])
	assert_almost_eq(float(falling["view_yaw_deg"]), -90.0, 0.01)


## However few ticks a slow machine gets through, a killed program loses about a second.
func test_a_second_of_ride_is_on_disk_before_it_closes() -> void:
	var lab: Node = add_child_autofree(load("res://scenes/obstacle_lab.tscn").instantiate())
	var recorder := RideRecorder.new()
	recorder.open("slow-machine")
	_files.append(recorder.path)
	recorder.record(lab)
	OS.delay_msec(1100)
	recorder.record(lab)
	var lines := FileAccess.get_file_as_string(recorder.path).strip_edges().split("\n")
	recorder.close()
	assert_eq(lines.size(), 3, "header and both rows")


## A big ride takes seconds to open, and the list stands still meanwhile.
func test_the_list_says_a_ride_is_opening() -> void:
	_menu().start(4)
	assert_string_contains((_menu().get_node("%Note") as Label).text, "Opening Obstacle lab")
	await wait_until(func() -> bool: return _session() != null and _session().is_riding(), WAIT)
	_files.append(_session().recorder.path)
	await _go_back()


func test_the_hint_goes_away_and_nothing_else_is_drawn() -> void:
	await _start("gate-lab")
	assert_eq(_session().find_children("*", "Label", true, false).size(), 1)
	_session().end_hint()
	await wait_process_frames(2)
	assert_eq(_session().find_children("*", "CanvasItem", true, false).size(), 0)


## A ride starts from the shipped place each time: the loop and the fog of the last one are gone.
func test_nothing_carries_over_to_the_next_ride() -> void:
	var children := get_tree().root.get_child_count()
	await _start("kitchen")
	var course := get_tree().current_scene as Kitchen
	for i in 5:
		course.loop_logic.advance_loop()
	course.apply_erosion()
	await _go_back()
	assert_eq(get_tree().root.get_child_count(), children)
	assert_eq(Input.mouse_mode, Input.MOUSE_MODE_VISIBLE)
	await _start("kitchen")
	course = get_tree().current_scene as Kitchen
	assert_eq(course.loop_logic.loop_count, 0)
	assert_false((course.get_node("WorldEnvironment") as WorldEnvironment).environment.fog_enabled)


## No scene, and no action of the game, listens to the key that leaves a ride.
func test_the_back_key_belongs_to_no_scene() -> void:
	var event := InputEventKey.new()
	event.keycode = RideSession.BACK_KEY
	event.physical_keycode = RideSession.BACK_KEY
	event.pressed = true
	var actions: Array[StringName] = [&"ui_cancel"]
	for action in InputMap.get_actions():
		if not str(action).begins_with("ui_"):
			actions.append(action)
	assert_gt(actions.size(), 6)
	for action in actions:
		assert_false(InputMap.event_is_action(event, action), action)
	var name_in_code := "KEY_" + OS.get_keycode_string(RideSession.BACK_KEY).to_upper()
	var read := 0
	for dir in ["res://scripts", "res://scripts/logic"]:
		for file in DirAccess.get_files_at(dir):
			if file.ends_with(".gd"):
				read += 1
				var code := FileAccess.get_file_as_string(dir.path_join(file))
				assert_false(name_in_code in code, "%s uses %s" % [file, name_in_code])
	assert_gt(read, 30, "the scripts were read")


func _hint() -> String:
	var shown := ""
	for label: Label in _session().find_children("*", "Label", true, false):
		if not label.get_parent().is_queued_for_deletion():
			shown += label.text
	return shown


## No more rows get in: the file is open for reading.
func _fill_disk(file: RideFile) -> void:
	file._file = FileAccess.open(file.path, FileAccess.READ)


func test_the_hint_says_when_the_disk_stops_taking_the_ride() -> void:
	await _start("gate-lab")
	assert_false("recorded" in _hint())
	_session().end_hint()
	_fill_disk(_session().recorder)
	await wait_physics_frames(3)
	assert_string_contains(_hint(), "This ride is NOT recorded")
	assert_push_error("the disk")
	assert_true(_session().frames.is_open(), "the frames are still worth having")
	_session().end_hint()
	await wait_physics_frames(10)
	assert_eq(_hint(), "", "said once")


func test_the_hint_says_when_only_the_frame_times_are_lost() -> void:
	await _start("gate-lab")
	_fill_disk(_session().frames)
	await wait_process_frames(5)
	assert_string_contains(_hint(), "frame times are not recorded")
	assert_false("NOT" in _hint())
	assert_push_error("the disk")
	assert_true(_session().recorder.is_open())


## Back, or the window's cross, with the last rows still on their way.
func test_a_disk_that_fills_as_the_ride_ends_only_logs_it() -> void:
	await _start("gate-lab")
	_fill_disk(_session().recorder)
	_session().recorder._file.store_line("refused")
	_session().free()
	assert_push_error("the disk")


func test_the_hint_names_the_frame_times_when_only_they_do_not_open() -> void:
	var session := RideSession.new(RideEntries.all()[2])
	session.frames = RefusedFrames.new()
	get_tree().root.add_child(session)
	session.begin()
	await wait_until(session.is_riding, WAIT)
	_files.append(session.recorder.path)
	assert_string_contains(_hint(), "frame times are not recorded")
	assert_false("NOT" in _hint())


## The graphics card's name counts; the program's own words, which could be anyone's name, don't.
func test_the_privacy_check_reads_what_the_computer_said() -> void:
	var rows: Array[PackedStringArray] = [
		["time_s", "card", "driver", "station", "vsync"],
		["1.250", "GeForce, Ada's", "%s 1.4 %s" % [
			RenderingServer.get_current_rendering_driver_name(),
			RenderingServer.get_current_rendering_method(),
		], "BLOCKS-3", "enabled"],
		["2.500", "unknown", "", "BLOCKS-3", ""],
	]
	var said := RidesCheck.values(rows)
	assert_eq(RidesCheck.found_in(said, PackedStringArray(["Ada"])), "Ada")
	for harmless in ["Tim", "Card", "blocks", "Able", "known", "250", "gl_comp", "forward"]:
		assert_eq(RidesCheck.found_in(said, PackedStringArray([harmless])), "", harmless)
	assert_eq(RidesCheck.found_in(said, PackedStringArray(["G", "or"])), "", "too short to tell")


func test_the_check_wants_the_cards_time_and_the_windows_size() -> void:
	var rows: Array[PackedStringArray] = [
		PackedStringArray(FrameLog.COLUMNS),
		["0.1", "9", "", "", "A, B", "vulkan", "640x480", "60", "enabled"],
		["0.2", "9", "4.5", "", "A, B", "vulkan", "1280x720", "60", "enabled"],
		["0.3", "9", "4.5", "", "", "", "", "", ""],
	]
	assert_eq(RidesCheck.drawn_problems(rows, Vector2i(1280, 720)), [] as Array[String])
	assert_eq(RidesCheck.drawn_problems(rows, Vector2i(1, 1)).size(), 1, "another window")
	rows[2][2] = ""
	rows[3][2] = "0.000"
	assert_eq(RidesCheck.drawn_problems(rows, Vector2i(1280, 720)).size(), 1, "nothing measured")


## One real ride. The user's name is one the recording's own words hold; the computer's is a value.
func test_the_ride_check_fails_on_a_personal_word_only() -> void:
	var named := {
		"USER": "Tim", "USERNAME": "Card", "LOGNAME": "retract",
		"COMPUTERNAME": "%dx%d" % [get_tree().root.size.x, get_tree().root.size.y],
	}
	var before := {}
	for variable: String in named:
		if OS.has_environment(variable):
			before[variable] = OS.get_environment(variable)
		OS.set_environment(variable, named[variable])
	var check := OneRide.new()
	get_tree().root.add_child(check)
	var problems: Array[String] = []
	var report: String = await check._ride(
		2, RideEntries.all()[2], get_tree().root.get_child_count(), problems
	)
	check.free()
	for variable: String in named:
		if variable in before:
			OS.set_environment(variable, before[variable])
		else:
			OS.unset_environment(variable)
	_files.append(RideLog.DIR.path_join(report.get_slice("recording=", 1).get_slice(" ", 0)))
	assert_eq(problems, ["the recording says \"%s\"" % named["COMPUTERNAME"]] as Array[String])


## Cut short, a frames file is one problem named, not a crash of the check.
func test_the_ride_check_names_a_frames_file_that_is_too_short() -> void:
	var recorder := RideRecorder.new()
	recorder.open("short")
	_files.append(recorder.path)
	var frames := FrameRecorder.new()
	frames.open(recorder.path, recorder.started_usec)
	frames.record(null, Vector2i.ONE)
	recorder.close()
	frames.close()
	var check := OneRide.new()
	var problems: Array[String] = []
	check._read_frames(recorder, frames, "", problems)
	check.free()
	assert_eq(problems, ["the frames file has 1 rows of 1"] as Array[String])
