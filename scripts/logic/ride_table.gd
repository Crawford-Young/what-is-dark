class_name RideTable
extends RefCounted
## A recording read back by its header (issue #26): `RideLog`'s ride file or the frames file beside
## it. Columns are found by NAME, so a file from an older download, with fewer of them, still reads.
## A damaged or cut-off row is left out and said so in `problems`, never half-read, and so is a
## stretch of the ride that is missing.

## Cells that stay text; every other column is a number, NAN where the cell is empty.
const TEXT_COLUMNS: Array[String] = ["station", "card", "driver", "window", "refresh_hz", "vsync"]

var size := 0
var problems: Array[String] = []
var in_order := true  ## false when the rows' own clock runs back: no answer can be read off them

var _numbers: Dictionary[String, PackedFloat64Array] = {}
var _texts: Dictionary[String, PackedStringArray] = {}


static func parse(source: String) -> RideTable:
	var table := RideTable.new()
	var lines := source.replace("\r\n", "\n").split("\n")
	# Every whole row ends its line, so what follows the last line end is a row cut off part way.
	var cut_off := lines[-1]
	lines.remove_at(lines.size() - 1)
	if lines.is_empty() or lines[0].is_empty():
		table.problems.append("The file is empty: nothing was recorded in it.")
		return table
	if ";" in lines[0] and "," not in lines[0]:
		table.problems.append(
			"It has semicolons between its cells, as a spreadsheet saves it: this tool reads the file only "
			+ "as the ride wrote it."
		)
		return table
	table._read(_cells(lines[0]), lines)
	if not cut_off.is_empty():
		table.problems.append(
			"The last row was cut off when the program stopped: that one row is left out, nothing else."
		)
	if table.size == 0 and table.problems.is_empty():
		table.problems.append(
			"The file has only its header: the ride stopped before a row reached the disk."
		)
	return table


func has(column: String) -> bool:
	return _numbers.has(column) or _texts.has(column)


## The columns of `names` this file lacks.
func missing(names: Array) -> Array[String]:
	var lacking: Array[String] = []
	for column: String in names:
		if not has(column):
			lacking.append(column)
	return lacking


## NAN where the cell is empty or the file has no such column.
func number(column: String, row: int) -> float:
	return _numbers[column][row] if _numbers.has(column) else NAN


## A whole number column, all NAN when the file lacks it.
func numbers(column: String) -> PackedFloat64Array:
	if _numbers.has(column):
		return _numbers[column]
	var none := PackedFloat64Array()
	none.resize(size)
	none.fill(NAN)
	return none


func text(column: String, row: int) -> String:
	return _texts[column][row] if _texts.has(column) else ""


func _read(names: PackedStringArray, lines: PackedStringArray) -> void:
	var is_text: Array[bool] = []
	var numeric: Array[PackedFloat64Array] = []
	var textual: Array[PackedStringArray] = []
	for column in names:
		is_text.append(column in TEXT_COLUMNS)
		numeric.append(PackedFloat64Array())
		textual.append(PackedStringArray())
	var damaged := 0
	for i in range(1, lines.size()):
		var cells := _cells(lines[i])
		if not _is_whole(cells, is_text):
			damaged += 1
			continue
		for c in cells.size():
			if is_text[c]:
				textual[c].append(cells[c])
			else:
				numeric[c].append(NAN if cells[c].is_empty() else cells[c].to_float())
		size += 1
	for c in names.size():
		if is_text[c]:
			_texts[names[c]] = textual[c]
		else:
			_numbers[names[c]] = numeric[c]
	if damaged > 0:
		problems.append("%d damaged row%s left out." % [damaged, "" if damaged == 1 else "s"])
	_check_clock(damaged)


## The recorder writes a row every physics tick, so each `tick` is one more than the last. A frames
## file has only `time_s`, which two very fast frames can share. A damaged row is one tick, already
## said.
func _check_clock(damaged: int) -> void:
	var counts_ticks := has("tick")
	var clock := numbers("tick" if counts_ticks else "time_s")
	var least := 1.0 if counts_ticks else 0.0
	var lost := 0
	var first := 0
	for row in range(1, size if counts_ticks or has("time_s") else 0):
		var step := clock[row] - clock[row - 1]
		if not step >= least:  # an empty cell is NAN, and no order either
			in_order = false
			problems.append("Its rows are out of order, as when two programs write into one file.")
			return
		if counts_ticks and step > 1.0:
			first = row - 1 if lost == 0 else first
			lost += int(step) - 1
	if lost > damaged:
		problems.append(
			"%.2f s of the ride are missing from the file, the first from %.1f s on: what happened in " % [
				float(lost - damaged) / Engine.physics_ticks_per_second, number("time_s", first)
			] + "them is in no answer."
		)


static func _is_whole(cells: PackedStringArray, is_text: Array[bool]) -> bool:
	if cells.size() != is_text.size():
		return false
	for c in cells.size():
		if not is_text[c] and not cells[c].is_empty() and not cells[c].is_valid_float():
			return false
	return true


## One line's cells, with the usual CSV quoting (`RideLog._cell` writes it).
static func _cells(line: String) -> PackedStringArray:
	if "\"" not in line:
		return line.split(",")
	var cells := PackedStringArray()
	var cell := ""
	var quoted := false
	var i := 0
	while i < line.length():
		var c := line[i]
		if c == "\"":
			if quoted and i + 1 < line.length() and line[i + 1] == "\"":
				cell += c
				i += 1
			else:
				quoted = not quoted
		elif c == "," and not quoted:
			cells.append(cell)
			cell = ""
		else:
			cell += c
		i += 1
	cells.append(cell)
	return cells
