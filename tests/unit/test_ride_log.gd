extends GutTest
## The ride recording's file format (issue #26): one CSV row per physics tick.

const WHEN := {"year": 2026, "month": 3, "day": 7, "hour": 9, "minute": 5, "second": 2}
const STEM := "user://rides/same-second_2026-03-07_09-05-02"


func after_each() -> void:
	for left in DirAccess.get_files_at(RideLog.DIR) + DirAccess.get_directories_at(RideLog.DIR):
		if left.begins_with("same-second_"):
			DirAccess.remove_absolute(RideLog.DIR.path_join(left))


func _touch(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(RideLog.DIR)
	FileAccess.open(path, FileAccess.WRITE).store_string("another ride")


func _opened() -> RideRecorder:
	var recorder := RideRecorder.new()
	assert_true(recorder.open("same-second", WHEN))
	return recorder


func test_the_header_names_every_column_once() -> void:
	assert_eq(
		RideLog.header(),
		"time_s,tick,x,y,z,vx,vy,vz,on_floor,riding,view_yaw_deg,progress_m,loop,void_gap_m,station,held,glance,view_pitch_deg"
	)


## Recordings are compared across builds: a new column goes at the end, none before it moves.
func test_the_view_pitch_is_the_last_column_after_the_older_ones() -> void:
	assert_eq(RideLog.COLUMNS.find("view_pitch_deg"), RideLog.COLUMNS.size() - 1)
	assert_eq(
		RideLog.COLUMNS.slice(0, -1),
		[
			"time_s", "tick", "x", "y", "z", "vx", "vy", "vz", "on_floor", "riding", "view_yaw_deg",
			"progress_m", "loop", "void_gap_m", "station", "held", "glance",
		] as Array[String]
	)


func test_a_row_puts_each_value_in_its_column() -> void:
	var row := RideLog.row({
		"station": "BLOCKS-3", "loop": 2, "progress_m": 151.25, "void_gap_m": -0.5,
		"time_s": 1.5, "tick": 180, "x": 1.0, "y": 2.0, "z": -3.12345,
		"vx": 0.0, "vy": -4.0, "vz": 11.0, "on_floor": true, "riding": false, "view_yaw_deg": 90.0,
		"held": false, "glance": true, "view_pitch_deg": -12.5,
	})
	assert_eq(row, "1.500,180,1.000,2.000,-3.123,0.000,-4.000,11.000,1,0,90.000,151.250,2,-0.500,BLOCKS-3,0,1,-12.500")


## A lab has no lap: what it lacks stays an empty cell, so every row has the same columns.
func test_what_a_scene_lacks_stays_empty() -> void:
	var row := RideLog.row({"time_s": 0.0, "tick": 0})
	assert_eq(row, "0.000,0,,,,,,,,,,,,,,,,")
	assert_eq(row.count(","), RideLog.header().count(","))


func test_text_with_a_comma_or_a_quote_stays_one_cell() -> void:
	assert_true(RideLog.row({"station": "A, \"B\""}).ends_with(",\"A, \"\"B\"\"\",,,"))


func test_a_file_is_named_by_ride_and_time() -> void:
	assert_eq(RideLog.file_name("surf-lab", WHEN), "surf-lab_2026-03-07_09-05-02.csv")


## Windows forbids a colon in a file name, which is how Godot writes a time.
func test_a_file_name_is_valid_on_windows() -> void:
	var file_name := RideLog.file_name("surf-lab", WHEN)
	assert_eq(file_name.validate_filename(), file_name)


func test_rides_of_the_same_second_each_get_their_own_file() -> void:
	var recorders := [_opened(), _opened(), _opened()]
	var paths := recorders.map(func(recorder: RideRecorder) -> String: return recorder.path)
	assert_eq(paths, [STEM + ".csv", STEM + "-2.csv", STEM + "-3.csv"])
	assert_eq(FrameLog.path_beside(paths[1]), STEM + "-2_frames.csv")
	for recorder: RideRecorder in recorders:
		recorder.close()
	for path: String in paths:
		assert_false(DirAccess.dir_exists_absolute(path + RideRecorder.CLAIM), "no claim is left")


func test_a_name_is_taken_when_only_its_frames_file_is_there() -> void:
	_touch(STEM + "_frames.csv")
	assert_eq(_opened().path, STEM + "-2.csv")
	assert_eq(FileAccess.get_file_as_string(STEM + "_frames.csv"), "another ride")


## The moment between another program's look and its new file: the name is claimed, no file yet.
func test_a_name_another_program_is_taking_is_left_to_it() -> void:
	DirAccess.make_dir_recursive_absolute(STEM + ".csv" + RideRecorder.CLAIM)
	assert_eq(_opened().path, STEM + "-2.csv")
	assert_true(DirAccess.dir_exists_absolute(STEM + ".csv" + RideRecorder.CLAIM), "not ours to drop")
	assert_false(FileAccess.file_exists(STEM + ".csv"))


func test_a_second_with_no_free_name_is_an_error() -> void:
	for number in range(1, RideRecorder.MOST_IN_A_SECOND + 1):
		_touch(RideLog.numbered(STEM + ".csv", number))
	var recorder := RideRecorder.new()
	assert_false(recorder.open("same-second", WHEN))
	assert_false(recorder.is_open())
	assert_push_error("no free name")


## A file open for reading refuses rows, and the engine says so. A full disk refuses them in silence
## (`RideFile._flush`), which only a really full one shows.
func test_a_disk_that_takes_no_more_is_one_error_and_one_word_of_it() -> void:
	var recorder := _opened()
	watch_signals(recorder)
	recorder.add({"tick": 1}, 0)
	recorder._file.flush()
	recorder._file = FileAccess.open(recorder.path, FileAccess.READ)
	recorder.add({"tick": 2}, 0)
	assert_false(recorder.is_open(), "nothing more is written")
	recorder.close()
	assert_signal_emit_count(recorder, "lost", 1)
	assert_push_error("the disk")
	assert_eq(RidesCheck.rows_of(recorder.path).size(), 2, "the row before it is there")


## The last rows are still on their way when a ride ends.
func test_rows_the_disk_refuses_at_the_end_are_an_error_too() -> void:
	var recorder := _opened()
	recorder._file = FileAccess.open(recorder.path, FileAccess.READ)
	recorder._file.store_line("refused")
	recorder.close()
	assert_push_error("the disk")
