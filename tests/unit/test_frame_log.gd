extends GutTest
## The frames file beside a ride's recording (issue #26): one CSV row per drawn frame.

const SETTINGS := {
	"card": "GeForce RTX 3060", "driver": "vulkan 1.4.312 forward_plus", "window": "1920x1080",
	"refresh_hz": 143.98, "vsync": "enabled",
}

var _path := ""


func after_each() -> void:
	if _path:
		DirAccess.remove_absolute(_path)
	_path = ""


func _open() -> FrameRecorder:
	DirAccess.make_dir_recursive_absolute(RideLog.DIR)
	var recorder := FrameRecorder.new()
	assert_true(recorder.open(RideLog.DIR.path_join("frame-log-test.csv"), Time.get_ticks_usec()))
	_path = recorder.path
	return recorder


func _rows() -> Array[PackedStringArray]:
	var rows: Array[PackedStringArray] = []
	var file := FileAccess.open(_path, FileAccess.READ)
	while file.get_position() < file.get_length():
		rows.append(file.get_csv_line())
	return rows


func test_the_layout() -> void:
	assert_eq(
		RideLog.header(FrameLog.COLUMNS),
		"time_s,frame_ms,gpu_ms,loop,card,driver,window,refresh_hz,vsync"
	)
	assert_eq(FrameLog.path_beside("user://rides/kitchen_1.csv"), "user://rides/kitchen_1_frames.csv")


func test_a_row_is_the_frame_and_the_settings_only_when_given() -> void:
	var frame := FrameLog.frame(2500000, 16667, 8.25, 3)
	assert_eq(RideLog.row(frame, FrameLog.COLUMNS), "2.500,16.667,8.250,3,,,,,")
	frame.merge(SETTINGS)
	assert_eq(
		RideLog.row(frame, FrameLog.COLUMNS),
		"2.500,16.667,8.250,3,GeForce RTX 3060,vulkan 1.4.312 forward_plus,1920x1080,143.980,enabled"
	)


## The engine says 0 for a time it has not measured, and a lab has no loop.
func test_what_was_not_measured_stays_empty() -> void:
	assert_eq(RideLog.row(FrameLog.frame(0, 1000, 0.0, null), FrameLog.COLUMNS), "0.000,1.000,,,,,,,")


func test_what_the_system_does_not_say_is_unknown() -> void:
	assert_eq(FrameLog.known(""), "unknown")
	assert_eq(FrameLog.known("GeForce"), "GeForce")
	for missing: float in [-1.0, 0.0, NAN]:
		assert_eq(FrameLog.refresh(missing), "unknown", str(missing))
	assert_eq(FrameLog.refresh(59.94), 59.94)


func test_the_settings_stand_on_the_first_row_and_where_one_changed() -> void:
	var recorder := _open()
	recorder.record(0, Vector2i(1280, 720))
	recorder.record(0, Vector2i(1280, 720))
	recorder.record(1, Vector2i(1920, 1080))
	recorder.record(1, Vector2i(1920, 1080))
	recorder.close()
	var rows := _rows()
	assert_eq(rows.size(), 5)
	assert_eq(recorder.rows, 4)
	var windows: Array[String] = []
	for row in rows.slice(1):
		assert_eq(row.size(), FrameLog.COLUMNS.size())
		windows.append(row[6])
		for column in [4, 5, 7, 8]:
			assert_eq(row[column] == "", row[6] == "", "the five cells are filled together")
	assert_eq(windows, ["1280x720", "", "1920x1080", ""] as Array[String])
	assert_eq([rows[1][3], rows[4][3]], ["0", "1"])


## Real time, whatever the engine's own clock is told.
func test_a_frame_is_the_wall_clock_since_the_one_before() -> void:
	var recorder := _open()
	recorder.record(null, Vector2i.ONE)
	Engine.time_scale = 0.1
	OS.delay_msec(300)
	recorder.record(null, Vector2i.ONE)
	Engine.time_scale = 1.0
	recorder.record(null, Vector2i.ONE)
	recorder.close()
	var slow := _rows()[2]
	assert_between(float(slow[1]), 300.0, 400.0)
	assert_lt(float(_rows()[3][1]), 100.0, "the slow frame is over")
	assert_almost_eq(float(slow[0]) - float(_rows()[1][0]), float(slow[1]) / 1000.0, 0.002)


## Minimised, the program draws nothing: that is no slow frame. The gap shows in `time_s`.
func test_time_with_nothing_drawn_is_no_frame() -> void:
	var recorder := _open()
	recorder.record(null, Vector2i.ONE)
	OS.delay_msec(300)
	recorder.skip()
	recorder.record(null, Vector2i.ONE)
	recorder.close()
	var after := _rows()[2]
	assert_lt(float(after[1]), 100.0)
	assert_gt(float(after[0]), 0.25)


func test_a_second_of_frames_is_on_disk_before_it_closes() -> void:
	var recorder := _open()
	recorder.record(null, Vector2i.ONE)
	OS.delay_msec(1100)
	recorder.record(null, Vector2i.ONE)
	var on_disk := _rows()
	recorder.close()
	assert_eq(on_disk.size(), 3, "header and both rows")
	assert_eq(on_disk[2][4], "", "asked again after a second, and nothing had changed")
