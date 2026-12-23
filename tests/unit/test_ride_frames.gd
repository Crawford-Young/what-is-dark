extends GutTest
## The frames file beside a ride (issue #26): does it keep up with the screen.

const HEADER := "time_s,frame_ms,gpu_ms,loop,card,driver,window,refresh_hz,vsync"
const CARD := ",\"Card, X\",vulkan 1,1920x1080,60.0,enabled"
const SAME := ",,,,,"


## Rows from [frame ms, how many, loop]; the settings on the first row only.
func _file(runs: Array, first := CARD, gpu := "4.0") -> String:
	var lines := PackedStringArray([HEADER])
	var time := 0.0
	for run: Array in runs:
		for i in run[1]:
			time += run[0] / 1000.0
			var loop := str(run[2]) if run.size() > 2 else ""
			lines.append("%.3f,%.3f,%s,%s%s" % [time, run[0], gpu, loop, first if lines.size() == 1 else SAME])
	return "\n".join(lines) + "\n"


func _frames(runs: Array, first := CARD, gpu := "4.0") -> RideFrames:
	return RideFrames.new(RideTable.parse(_file(runs, first, gpu)))


## 2 s of start-up with a long compile in it, then 400 frames of which 8 are late.
const RIDE := [[800.0, 1, 0], [16.0, 75, 0], [16.0, 192, 0], [40.0, 7, 0], [16.0, 200, 1], [120.0, 1, 1]]


func test_the_start_up_is_kept_apart() -> void:
	var frames := _frames(RIDE)
	assert_eq(frames.start_up().size(), 76, "800 ms and 75 of 16 ms begin in the first 2 s")
	var settled := frames.stats(frames.settled())
	assert_eq(settled["frames"], 400)
	assert_almost_eq(float(settled["worst_ms"]), 120.0, 0.001, "not the 800 ms of the start")


## A first frame longer than the whole start-up ends after it, and is no stall of the ride.
func test_a_first_frame_of_8_s_is_start_up() -> void:
	var frames := _frames([[8000.0, 1], [16.0, 10]])
	assert_eq(frames.start_up(), [0] as Array[int])


func test_the_numbers_of_a_known_ride() -> void:
	var frames := _frames(RIDE)
	var got := frames.stats(frames.settled())
	# 392 × 16 + 7 × 40 + 120 = 6672 ms for 400 frames.
	assert_almost_eq(float(got["per_second"]), 400.0 / 6.672, 0.01)
	assert_almost_eq(float(got["late"]), 8.0 / 400.0, 0.0001)
	# The slowest 1 % of 400 is 4 frames: 120 and three of 40.
	assert_almost_eq(float(got["slow_ms"]), (120.0 + 3 * 40.0) / 4.0, 0.001)


func test_frames_are_late_against_their_own_screen() -> void:
	assert_eq(_frames([[16.6, 400]]).stats(range(130, 400))["late"], 0.0)
	assert_eq(_frames([[16.6, 400]], ",c,d,w,144.0,enabled").stats(range(130, 400))["late"], 1.0)
	assert_eq(_frames([[20.8, 400]]).stats(range(130, 400))["late"], 0.0, "within a quarter: jitter")
	assert_eq(_frames([[20.9, 400]]).stats(range(130, 400))["late"], 1.0, "over a quarter: late")


func test_the_lines_say_the_verdict_first() -> void:
	var lines := _frames(RIDE).lines()
	assert_eq(
		lines[0],
		"Frames: does NOT keep up with the 60 Hz screen: 2.0 % of frames came late (the bar: under 1 %)."
	)
	var words := "\n".join(lines)
	assert_string_contains(words, "60.0 a second on average; the slowest 1 % took 60.0 ms (17 a second).")
	assert_string_contains(words, "Longest stall 120.0 ms (8 a second), 8.7 s into the ride (loop 1).")
	assert_string_contains(words, "Loop 0: 59.")
	assert_string_contains(words, "Loop 1: 60.")
	assert_string_contains(words, "Not counted above: the first frame, with the loading in it, 800.0 ms; the rest of the first 2 s, 75 "
		+ "frames, longest 16.0 ms.")
	assert_string_contains(words, "Card, X; driver vulkan 1; window 1920x1080; 60.0 Hz; vsync enabled.")
	assert_string_contains(words, "The card itself needed 4.0 ms a frame on average, 4.0 ms in the slowest 1 %.")


## The card's time comes two rows late: the start-up's last frames report among the ride's first
## rows, and the ride's last two frames never do.
func test_the_card_s_time_is_counted_with_its_own_frame() -> void:
	var rows := _file([[15.0, 300]]).split("\n")
	for i in range(1, 301):
		var frame := i - 3  # the one two rows up; frame 134 is the first to begin after 2 s
		rows[i] = rows[i].replace(",4.0,", ",90.0," if frame < 134 else (",50.0," if frame == 134 else ",5.0,"))
	var words := "\n".join(RideFrames.new(RideTable.parse("\n".join(rows))).lines())
	assert_string_contains(words, "The card itself needed 5.3 ms a frame on average, 27.5 ms in the slowest")


func test_a_smooth_ride_passes() -> void:
	assert_string_starts_with(
		_frames([[16.7, 500]]).lines()[0], "Frames: keeps up with the 60 Hz screen: 0.0 %"
	)


func test_an_unknown_screen_is_held_to_60_and_said() -> void:
	var lines := _frames([[16.7, 500]], ",unknown,,1280x720,unknown,enabled", "").lines()
	assert_string_contains(lines[0], "keeps up with 60 a second (the screen's refresh rate is unknown)")
	var words := "\n".join(lines)
	assert_string_contains(words, "Card unknown; driver not given; window 1280x720;")
	assert_string_contains(words, "The card's own time was not measured.")
	assert_false("Loop" in words, "a lab has no loops")


func test_a_setting_that_changes_shows_when() -> void:
	var text := _file([[16.0, 300]])
	text += "4.816,16.0,4.0,,,,1280x720,,\n4.832,16.0,4.0,,,,,144.0,\n"
	var frames := RideFrames.new(RideTable.parse(text))
	var words := "\n".join(frames.lines())
	assert_string_contains(words, "At 4.8 s: window 1280x720.")
	assert_string_contains(words, "At 4.8 s: 144.0 Hz.")
	assert_eq(frames.stats([300] as Array[int])["late"], 0.0)
	assert_eq(frames.stats([301] as Array[int])["late"], 1.0, "16 ms is late at 144 Hz")


## A changed row may repeat the settings that stayed: only the change is news.
func test_a_repeated_setting_is_no_change() -> void:
	var text := _file([[16.0, 300]]) + "4.816,16.0,4.0,,\"Card, X\",vulkan 1,800x600,60.0,enabled\n"
	var words := "\n".join(RideFrames.new(RideTable.parse(text)).lines())
	assert_string_contains(words, "At 4.8 s: window 800x600.")


func test_a_ride_shorter_than_its_start_up_has_no_verdict() -> void:
	var lines := _frames([[16.0, 60]]).lines()
	assert_string_contains(lines[0], "no verdict")
	assert_string_contains("\n".join(lines), "Not counted")


func test_damage_in_the_frames_file_is_said_first() -> void:
	var lines := RideFrames.new(RideTable.parse(_file(RIDE) + "7.5,abc,,,,,,,\n")).lines()
	assert_eq(lines[0], "The frames file: 1 damaged row left out.")
	assert_string_starts_with(lines[1], "Frames: ")


func test_an_empty_or_foreign_file_says_so() -> void:
	assert_string_contains("\n".join(RideFrames.new(RideTable.parse("")).lines()), "empty")
	assert_string_contains(
		"\n".join(RideFrames.new(RideTable.parse("a,b\n1,2\n")).lines()), "no time_s, frame_ms column"
	)


func _verdict(runs: Array, hertz: String) -> String:
	return _frames(runs, ",c,vulkan,w,%s,enabled" % hertz).lines()[0]


## A screen that waits for the card (G-Sync, FreeSync) shows 116 a second as evenly as 144, so no
## single frame is late.
func test_a_steady_rate_below_the_screen_s_does_not_keep_up() -> void:
	assert_eq(
		_verdict([[8.62, 1000]], "144.0"),
		"Frames: does NOT keep up with the 144 Hz screen: 116 a second, below the screen's 144."
	)
	assert_eq(
		_verdict([[17.5, 500]], "unknown"),
		"Frames: does NOT keep up with 60 a second (the screen's refresh rate is unknown): 57 a second, "
		+ "below 60."
	)
	assert_eq(
		_verdict([[50.0, 200]], "60.0"),
		"Frames: does NOT keep up with the 60 Hz screen: 100.0 % of frames came late (the bar: under 1 %), "
		+ "20 a second, below the screen's 60."
	)


## 97 % of 60 is 58.2 a second, 17.18 ms a frame.
func test_the_rate_may_miss_the_screen_s_by_3_in_100() -> void:
	assert_string_starts_with(_verdict([[17.1, 500]], "60.0"), "Frames: keeps up")
	assert_string_starts_with(_verdict([[17.3, 500]], "60.0"), "Frames: does NOT keep up")
	assert_string_starts_with(_verdict([[1000.0 / 143.86, 900]], "144.0"), "Frames: keeps up")


func test_faster_than_the_screen_keeps_up() -> void:
	assert_string_starts_with(_verdict([[3.0, 2000]], "144.0"), "Frames: keeps up")


## 1 in 100 late is one too many, 1 in 200 is not.
func test_the_bar_for_late_frames_is_under_1_in_100() -> void:
	var one_late: Array = [[16.6, 99], [21.0, 1]]
	var runs: Array = [[16.6, 121]]
	for i in 4:
		runs.append_array(one_late)
	assert_string_starts_with(_verdict(runs, "60.0"), "Frames: does NOT keep up")
	assert_string_starts_with(
		_verdict([[16.6, 121], [16.6, 199], [21.0, 1], [16.6, 200]], "60.0"), "Frames: keeps up"
	)


## The screen can change on the way: each one is judged by the frames it showed, never both at once.
func test_a_ride_on_two_screens_gets_a_verdict_for_each() -> void:
	var text := _file([[16.6, 400]]) + _more(6.64, 8.62, 500, "144.0") + _more(10.95, 16.6, 300, "60.0")
	var lines := RideFrames.new(RideTable.parse(text)).lines()
	var verdicts := lines.filter(func(line: String) -> bool: return line.begins_with("Frames"))
	assert_eq(verdicts.size(), 2, "back on the first screen is the first screen again")
	assert_string_starts_with(verdicts[0], "Frames in window 1920x1080, 60.0 Hz, vsync enabled: keeps up with the 60")
	assert_string_starts_with(verdicts[1], "Frames in window 1920x1080, 144.0 Hz, vsync enabled: does NOT keep up")
	assert_string_contains(verdicts[1], "116 a second, below the screen's 144")
	var averages := lines.filter(func(line: String) -> bool: return "on average; the slowest" in line)
	assert_eq(averages.map(func(line: String) -> String: return line.get_slice(" ", 0)), ["60.2", "116.0"])


## The recorder asks for the window and the screen once a second, so the last second before a change
## may belong to either.
func test_the_second_before_a_change_counts_for_neither() -> void:
	for late_ms: float in [900.0, 1100.0]:
		var frames := roundi(late_ms / 16.6)
		var text := _file([[16.6, 400 - frames], [40.0, 1], [16.6, frames]])
		text += _more(6.68, 6.9, 500, "144.0")
		var first := RideFrames.new(RideTable.parse(text)).lines()[2]
		assert_string_contains(first, "Longest stall %s ms" % ("16.6" if late_ms < 1000.0 else "40.0"))


## With 100 frames or fewer, one late one would be the whole answer.
func test_too_few_frames_have_no_verdict() -> void:
	for count: int in [100, 102]:
		var line := _frames([[16.6, 121], [16.6, count - 1], [40.0, 1]]).lines()[0]
		assert_eq("no verdict" in line, count <= 100, "%d: %s" % [count, line])
	assert_string_contains(_frames([[16.6, 125]]).lines()[0], "no verdict, too few frames after its start-up")


## One long stall is told as the longest stall; the rate is that of the frames in time.
func test_one_long_stall_does_not_decide_the_rate() -> void:
	var lines := _frames([[16.6, 320], [900.0, 1], [16.6, 400]]).lines()
	assert_string_starts_with(lines[0], "Frames: keeps up with the 60 Hz screen: 0.2 % of frames came late")
	assert_string_contains(lines[2], "Longest stall 900.0 ms")


## A minimised window draws nothing and writes no row: only the time between two rows shows it.
func test_a_hole_in_the_frames_is_said() -> void:
	for gap: float in [0.09, 4.0]:
		var text := _file([[16.6, 400]]) + _more(6.64 + gap, 16.6, 300, "60.0")
		var words := "\n".join(RideFrames.new(RideTable.parse(text)).lines())
		assert_eq("At 10.7 s: no frames for 4.0 s before it (window minimised, or rows missing)." in words, gap > 1.0)
		assert_eq("no frames for" in words, gap > 1.0)


func _more(time: float, ms: float, count: int, hertz: String) -> String:
	var rows := ""
	for i in count:
		time += ms / 1000.0
		rows += "%.4f,%.3f,,,,,,%s,\n" % [time, ms, hertz if i == 0 else ""]
	return rows


func test_the_card_s_time_is_read_as_far_down_as_the_recorder_puts_it() -> void:
	assert_false("GPU_ROWS_LATE" in RideFrames, "one number, `FrameLog`'s")


## Only Vulkan and Direct3D 12 run Godot's frame queue, which sets how late the times come.
func test_another_driver_s_card_time_is_not_matched() -> void:
	for driver: String in ["opengl3 4.6 NVIDIA", "metal", "", "unknown"]:
		var words := "\n".join(_frames([[16.0, 300]], ",c,%s,w,60.0,enabled" % driver).lines())
		assert_string_contains(words, "The card's own time can't be matched to its frames with this driver.")
		assert_false("The card itself" in words, driver)
	for driver: String in ["vulkan 1.3", "d3d12 12_0"]:
		var words := "\n".join(_frames([[16.0, 300]], ",c,%s,w,60.0,enabled" % driver).lines())
		assert_string_contains(words, "The card itself needed 4.0 ms", driver)


## The timers run on between rides: the first two rows still carry the ride's before.
func test_the_card_s_time_on_the_first_two_rows_is_not_this_ride_s() -> void:
	var rows := _file([[2500.0, 1], [16.0, 150]], CARD, "").split("\n")
	rows[1] = rows[1].replace("2500.000,,", "2500.000,900.0,")
	rows[2] = rows[2].replace("16.000,,", "16.000,900.0,")
	assert_string_contains(rows[2], "900.0")
	assert_string_contains(
		"\n".join(RideFrames.new(RideTable.parse("\n".join(rows))).lines()), "was not measured"
	)


func test_a_ride_of_one_frame_has_only_its_loading() -> void:
	assert_eq(
		_frames([[900.0, 1]]).lines()[1],
		"Not counted above: the first frame, with the loading in it, 900.0 ms."
	)
