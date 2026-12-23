extends GutTest
## Reading a recording back (issue #26): by column name, whole rows only.


func test_columns_are_found_by_name_not_by_place() -> void:
	var table := RideTable.parse("z,tick,x\n-3.5,7,1.25\n-4.0,8,1.5\n")
	assert_eq(table.size, 2)
	assert_almost_eq(table.number("x", 0), 1.25, 0.0001)
	assert_almost_eq(table.number("z", 1), -4.0, 0.0001)
	assert_eq(table.problems, [] as Array[String])


func test_an_empty_cell_and_a_missing_column_are_no_number() -> void:
	var table := RideTable.parse("tick,loop\n7,\n")
	assert_true(is_nan(table.number("loop", 0)))
	assert_true(is_nan(table.number("held", 0)))
	assert_true(table.has("loop"))
	assert_false(table.has("held"))


func test_text_cells_keep_their_commas_and_quotes() -> void:
	var table := RideTable.parse("frame_ms,card,vsync\n5.0,\"Card, \"\"X\"\"\",on\n6.0,,\n")
	assert_eq(table.text("card", 0), "Card, \"X\"")
	assert_eq(table.text("vsync", 0), "on")
	assert_eq(table.text("card", 1), "")
	assert_eq(table.text("driver", 1), "", "a missing column is an empty cell")


func test_the_recorder_s_own_rows_read_back() -> void:
	var row := RideLog.row({"time_s": 1.5, "tick": 180, "x": 1.0, "on_floor": true, "station": "A, \"B\""})
	var table := RideTable.parse(RideLog.header() + "\n" + row + "\n")
	assert_eq(table.number("tick", 0), 180.0)
	assert_eq(table.number("on_floor", 0), 1.0)
	assert_eq(table.text("station", 0), "A, \"B\"")
	assert_true(is_nan(table.number("loop", 0)))


## A killed program can stop in the middle of a number: "-12" of "-12.500" would read as a jump.
func test_a_cut_off_last_row_is_left_out_and_said() -> void:
	var table := RideTable.parse("tick,x,z\n1,0.0,-1.000\n2,0.0,-1.1")
	assert_eq(table.size, 1)
	assert_eq(table.problems.size(), 1)
	assert_eq(
		table.problems[0],
		"The last row was cut off when the program stopped: that one row is left out, nothing else."
	)


func test_a_row_of_the_wrong_shape_is_left_out_and_counted() -> void:
	var table := RideTable.parse("tick,x\n1,0.0\n2\n3,abc\n4,2.0\n")
	assert_eq(table.size, 2)
	assert_eq(table.number("tick", 1), 4.0)
	assert_eq(table.problems.size(), 1)
	assert_string_contains(table.problems[0], "2 damaged rows")


## The recorder writes every tick, so a tick that is not there was lost, whatever took it.
func test_missing_ticks_are_counted_and_said() -> void:
	var table := RideTable.parse("time_s,tick\n1.0,120\n1.1,121\n5.0,361\n5.1,362\n5.2,364\n")
	assert_true(table.in_order)
	assert_eq(table.problems, [
		"2.00 s of the ride are missing from the file, the first from 1.1 s on: what happened in them "
		+ "is in no answer.",
	] as Array[String])


## Two programs in one file, or rows sorted by hand: what follows from their order is made up.
func test_rows_out_of_order_are_said() -> void:
	for source: String in [
		"tick,x\n7,0\n8,0\n3,0\n9,0\n", "tick,x\n7,0\n7,0\n", "tick,x\n7,0\n,0\n",
		"time_s,frame_ms\n1.0,16\n0.9,16\n",
	]:
		var table := RideTable.parse(source)
		assert_false(table.in_order, source)
		assert_eq(table.problems.size(), 1, source)
		assert_string_contains(table.problems[0], "out of order")
	assert_true(RideTable.parse("time_s,frame_ms\n1.0,0.1\n1.0,0.1\n").in_order, "very fast frames")


func test_an_empty_file_and_a_bare_header_say_so() -> void:
	for empty: String in ["", "\n"]:
		assert_eq(RideTable.parse(empty).size, 0)
		assert_string_contains(RideTable.parse(empty).problems[0], "empty")
	var bare := RideTable.parse(RideLog.header() + "\n")
	assert_eq(bare.size, 0)
	assert_string_contains(bare.problems[0], "only its header")


func test_windows_line_ends_read_the_same() -> void:
	var table := RideTable.parse("tick,vsync\r\n1,on\r\n")
	assert_eq(table.size, 1)
	assert_eq(table.text("vsync", 0), "on")


func test_the_missing_columns_are_named() -> void:
	var table := RideTable.parse("tick,x\n1,0.0\n")
	assert_eq(table.missing(["x", "loop", "tick", "z"]), ["loop", "z"] as Array[String])


## Excel in a country that writes 1,5 saves a CSV with semicolons, and its numbers changed with it.
func test_a_file_with_semicolons_says_why_it_cannot_be_read() -> void:
	for source: String in ["tick;x\n1;0,5\n2;0,6\n", "tick;x\r\n1;0,5\r\n2;0"]:
		var table := RideTable.parse(source)
		assert_eq(table.size, 0)
		assert_eq(table.problems, [
			"It has semicolons between its cells, as a spreadsheet saves it: this tool reads the file only "
			+ "as the ride wrote it.",
		] as Array[String])
