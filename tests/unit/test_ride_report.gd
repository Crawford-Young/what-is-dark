extends GutTest
## Which answers a recording gets, which files belong together, and what a damaged or foreign file
## says (issue #26). The rides' own answers: `test_ride_laps.gd`, `test_ride_kitchen.gd`.

const Maker := preload("res://tests/fixtures/ride_maker.gd")
const Cli := preload("res://scripts/dev/ride_report_cli.gd")
const FRAMES := "time_s,frame_ms,gpu_ms,loop,card,driver,window,refresh_hz,vsync\n"


func _kitchen_ride() -> String:
	var ride: Maker = Maker.new(RidePlace.for_ride("kitchen"), Vector3.ZERO)
	return ride.go(Vector3(0, 0, -140), 30.0).text()


func test_the_ride_is_read_off_the_file_s_name() -> void:
	assert_eq(RideReport.ride_id("kitchen_2026-03-07_09-05-02.csv"), "kitchen")
	assert_eq(RideReport.ride_id("kitchen-dressed_2026-03-07_09-05-02.csv"), "kitchen-dressed")
	assert_eq(RideReport.ride_id("surf-lab_2026-03-07_09-05-02 (1).csv"), "surf-lab")
	assert_eq(RideReport.ride_id("kitchen-dressed_2026-03-07_09-05-02-2.csv"), "kitchen-dressed")
	assert_eq(RideReport.ride_id("holiday.csv"), "")


## One id starts the other: the longer one that fits is the ride's.
func test_the_two_first_courses_are_told_apart() -> void:
	assert_eq(RideReport.ride_id("first-course_2026-03-07_09-05-02.csv"), "first-course")
	assert_eq(
		RideReport.ride_id("first-course-blocks_2026-03-07_09-05-02.csv"), "first-course-blocks"
	)


func test_a_ride_and_its_frames_belong_together() -> void:
	var pairs := RideReport.pair_up(PackedStringArray([
		"b_2_frames.csv", "notes.txt", "b_2.csv", "a_1.csv", "c_3_frames.csv", "READ ME.txt",
		"b_2-2_frames.csv", "b_2-2.csv",
	]))
	assert_eq(pairs, [
		{"ride": "a_1.csv", "frames": ""},
		{"ride": "b_2.csv", "frames": "b_2_frames.csv"},
		{"ride": "b_2-2.csv", "frames": "b_2-2_frames.csv"},
		{"ride": "", "frames": "c_3_frames.csv"},
	] as Array[Dictionary])


func test_a_kitchen_ride_gets_the_kitchen_s_answers() -> void:
	var lines := RideReport.lines("kitchen_2026-03-07_09-05-02.csv", _kitchen_ride(), null)
	assert_eq(lines[0], "The kitchen, kitchen_2026-03-07_09-05-02.csv, 4.7 s:")
	assert_eq(lines[1], "The 76 m gap: no tries.")
	assert_has(lines, "No frames file beside this ride, so nothing on how smoothly it ran.")


func test_a_course_gets_laps() -> void:
	var lines := RideReport.lines("kitchen-dressed_x.csv", _kitchen_ride(), null)
	assert_string_ends_with(lines[1], "Loops ridden: 0.")


func test_every_ride_of_the_list_has_an_answer() -> void:
	var listed := RideEntries.all().map(func(entry: Dictionary) -> String: return entry["id"])
	var answered := RideReport.answers().keys()
	listed.sort()
	answered.sort()
	assert_eq(answered, listed)


## The caller builds the lab, and only for a recording that can be read.
func test_a_lab_is_read_against_the_survey_it_is_given() -> void:
	var asked: Array[String] = []
	var survey := func(id: String) -> RideLab:
		asked.append(id)
		var lab := RideLab.new()
		lab.stations["BLOCKS-3"] = Vector3.ZERO
		return lab
	var said := RideReport.lines("gate-lab_x.csv", "a,b\n1,2\n", null, survey)
	assert_string_contains(said[1], "Not a ride recording this tool can read: it has no time_s, tick, x")
	assert_eq(asked, [] as Array[String])
	said = RideReport.lines("gate-lab_x.csv", _kitchen_ride(), null, survey)
	assert_eq(said[1], "No answer: this lab has no start called \"\".")
	var ride: Maker = Maker.new(RidePlace.new(), Vector3.ZERO)
	ride.go(Vector3(0, 0, -5), 20.0, {"station": "BLOCKS-3"})
	said = RideReport.lines("gate-lab_x.csv", ride.text(), null, survey)
	assert_string_starts_with(said[1], "No try at the stepping blocks")
	assert_eq(asked, ["gate-lab", "gate-lab"] as Array[String])


func test_the_frames_are_answered_for_any_ride() -> void:
	var frames := FRAMES + "0.016,16.0,,,unknown,,1x1,unknown,on\n"
	var words := "\n".join(RideReport.lines("surf-lab_x.csv", _kitchen_ride(), frames, LabSurvey.of))
	assert_string_contains(words, "Frames: ")
	words = "\n".join(RideReport.lines("surf-lab_x_frames.csv", null, frames))
	assert_string_contains(words, "The ride's own file is missing")
	assert_string_contains(words, "Frames: ")


func test_bad_files_say_what_is_wrong_and_nothing_else() -> void:
	var whole := _kitchen_ride()
	assert_string_contains("\n".join(RideReport.lines("kitchen_x.csv", "", null)), "empty")
	var bare := RideReport.lines("kitchen_x.csv", RideLog.header() + "\n", null)
	assert_string_contains("\n".join(bare), "only its header")
	var cut := "\n".join(RideReport.lines("kitchen_x.csv", whole.left(whole.length() - 9), null))
	assert_string_contains(cut, "cut off")
	assert_string_contains(cut, "The 76 m gap: no tries.")
	var foreign := "\n".join(RideReport.lines("kitchen_x.csv", "a,b\n1,2\n", null))
	assert_string_contains(foreign, "Not a ride recording this tool can read: it has no time_s, tick, x,")
	var nothing := "\n".join(RideReport.lines("kitchen_x.csv", whole, ""))
	assert_string_contains(nothing, "Frames: no answer. The file is empty")
	assert_string_contains("\n".join(RideReport.lines("x.csv", whole, null)), "does not say which ride")


## Damage comes before the answers: "no tries" can only be said of the rows that are left.
func test_damage_is_said_before_any_answer() -> void:
	var rows := _kitchen_ride().split("\n")
	rows[50] = "0.4,49,\u0000"
	for i in 60:
		rows.remove_at(100)
	var said := RideReport.lines("kitchen_x.csv", "\n".join(rows), null)
	assert_eq(said[1], "1 damaged row left out.")
	assert_string_contains(said[2], "0.50 s of the ride are missing")
	assert_string_contains(said[3], "The 76 m gap")


func test_a_file_two_programs_wrote_gets_no_answers() -> void:
	var rows := _kitchen_ride().split("\n")
	rows.append_array(rows.slice(1))
	rows.remove_at(rows.find(""))
	var said := RideReport.lines("kitchen_x.csv", "\n".join(rows), null)
	assert_eq(said.size(), 3, "%s" % [said])
	assert_string_contains(said[1], "out of order")
	var frames := FRAMES + "0.2,16.0,,,,,,,\n0.1,16.0,,,,,,,\n"
	said = RideReport.lines("surf-lab_x_frames.csv", null, frames)
	assert_string_contains(said[-1], "Frames: no answer. Its rows are out of order")


func test_a_path_is_taken_from_the_caller_s_folder() -> void:
	assert_eq(Cli.resolve(PackedStringArray(["/home/me", "rides/a.csv"]))["path"], "/home/me/rides/a.csv")
	assert_eq(Cli.resolve(PackedStringArray(["/home/me", "/tmp/a b.csv"]))["path"], "/tmp/a b.csv")
	assert_eq(Cli.resolve(PackedStringArray(["/home/me", ""]))["path"], "")
	assert_string_contains(Cli.resolve(PackedStringArray(["/home/me"]))["error"], "just ride-report")


## A power cut can leave zeros in the middle of a file, and a string would end at the first.
func test_zeros_in_a_file_damage_a_row_and_hide_nothing_after_it() -> void:
	var path := "user://zeros_%d.csv" % OS.get_process_id()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("tick,x\n1,0\n")
	file.store_buffer(PackedByteArray([0, 0, 0, 10]))
	file.store_string("3,2.5\n")
	file.close()
	var table := RideTable.parse(Cli.text_of(path))
	DirAccess.remove_absolute(path)
	assert_eq(table.number("x", table.size - 1), 2.5)
	assert_eq(table.problems, ["1 damaged row left out."] as Array[String])


## `just ride-report` ends with 2 when nothing it was given was a recording.
func test_a_recording_is_known_by_its_header() -> void:
	assert_true(RideReport.is_recording(_kitchen_ride()))
	for empty: String in [RideLog.header(), RideLog.header() + "\n", FRAMES]:
		assert_false(RideReport.is_recording(empty), "it stopped before its first row: nothing to answer")
	assert_true(RideReport.is_recording(FRAMES + "0.016,16.0,,,unknown,,1x1,unknown,on\n"))
	for other: String in ["", "a,b\n1,2\n", "time_s,y\n1,2\n", RideLog.header().replace(",", ";") + "\n"]:
		assert_false(RideReport.is_recording(other), other)
	assert_false(RideReport.is_recording(null))


## The program itself, on a folder of its own: 0 with a recording among its files, 2 with none.
func test_the_program_ends_with_2_when_nothing_was_a_recording() -> void:
	var folder := OS.get_user_data_dir().path_join("report_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	_store(folder.path_join("notes.csv"), "a,b\n1,2\n")
	_store(folder.path_join("kitchen_semi.csv"), "tick;x\n1;2\n")
	assert_eq(_report_on(folder), 2, "no recording among the files")
	_store(folder.path_join("kitchen_x.csv"), _kitchen_ride())
	_store(folder.path_join("surf-lab_x.csv"), _kitchen_ride())
	var printed := []
	assert_eq(_report_on(folder, printed), 0, "one of them is")
	assert_string_contains(printed[0], "No answer: this lab has no start called", "the lab was built")
	for file_name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file_name))
	DirAccess.remove_absolute(folder)


func _store(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _report_on(folder: String, printed := []) -> int:
	return OS.execute(OS.get_executable_path(), [
		"--headless", "--path", ProjectSettings.globalize_path("res://"), "-s",
		"scripts/dev/ride_report_cli.gd", "--", folder, folder,
	], printed)


## A browser that has the file already saves a second one as "name (1).csv".
func test_a_browser_s_copies_are_paired_too() -> void:
	var cases := {
		["a (1).csv", "a_frames (1).csv", "a.csv", "a_frames.csv"]: [
			["a.csv", "a_frames.csv"], ["a (1).csv", "a_frames (1).csv"],
		],
		["a (1).csv", "a_frames.csv"]: [["a (1).csv", "a_frames.csv"]],
		["a.csv", "a_frames(2).csv"]: [["a.csv", "a_frames(2).csv"]],
		["a.csv", "a (1).csv", "a_frames.csv"]: [["a.csv", "a_frames.csv"], ["a (1).csv", "a_frames.csv"]],
		# Which of two is this one's nobody can say.
		["a (3).csv", "a_frames.csv", "a_frames (1).csv"]: [
			["a (3).csv", ""], ["", "a_frames.csv"], ["", "a_frames (1).csv"],
		],
		["a-2.csv", "a_frames.csv"]: [["a-2.csv", ""], ["", "a_frames.csv"]],  # another ride's
	}
	for names: Array in cases:
		var pairs := RideReport.pair_up(PackedStringArray(names)).map(
			func(pair: Dictionary) -> Array: return [pair["ride"], pair["frames"]]
		)
		pairs.sort()
		var wanted: Array = cases[names]
		wanted.sort()
		assert_eq(pairs, wanted, "%s" % [names])


## Asked for one file, the program finds the other beside it.
func test_one_file_brings_the_one_beside_it() -> void:
	var folder := OS.get_user_data_dir().path_join("pair_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	for file_name: String in ["a (1).csv", "a_frames.csv", "b.csv"]:
		_store(folder.path_join(file_name), "x")
	var pair := {"ride": "a (1).csv", "frames": "a_frames.csv"}
	assert_eq(Cli.pairs_of(folder.path_join("a (1).csv")), [pair] as Array[Dictionary])
	assert_eq(Cli.pairs_of(folder.path_join("a_frames.csv")), [pair] as Array[Dictionary])
	assert_eq(Cli.pairs_of(folder).size(), 2)
	for file_name in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file_name))
	DirAccess.remove_absolute(folder)
