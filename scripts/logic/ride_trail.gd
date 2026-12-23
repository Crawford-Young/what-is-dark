class_name RideTrail
extends RefCounted
## What happened on a recorded course ride (issue #26). A recording has no events, only a row per
## tick, so the resets are derived from it, each from the trace `SwallowDirector` leaves:
##
## - **caught:** the dark's gap is 0 or less on the last row before the rider is moved back.
## - **fell:** that row is under the course's fall rule (`Course`'s own, `RidePlace.is_fallen`).
## - **door / skipped:** the loop number rises. The door when the rider had just reached it, else
##   the L key.
## - **unclear:** the rider moved further than their speed explains and none of the above holds, or
##   a stretch of the recording is missing, which can hide any of them.
##
## What the rider stands on is worked out on every row on the floor, from where their feet are and
## the course's boxes at that loop, never from the last landing: most floors are run onto.
##
## Durations count ticks, not `time_s`: slow frames bunch the rows, but a tick is always a tick.

const FALL := "fell"
const CATCH := "caught"
const DOOR := "door"
const SKIP := "skipped"
const UNCLEAR := "unclear"

## Metres the feet must rise off a box before coming down on it again is a landing: half of what
## the weaker of the two ways up gives, the wall jump's 1.06 m (the jump gives 2.5). Over a floor's
## edge the feet sink 0.07 m and come back up; nothing between the two lifts a rider.
const HOP := WallrunLogic.WALL_JUMP_VY * WallrunLogic.WALL_JUMP_VY / (4.0 * SourceMove.GRAVITY)
const MOVING := VoidLogic.STALL_EPS  ## m/s over the ground: slower counts as standing
const _JUMP_SLACK := 1.0  ## metres in a tick that speed need not explain (a kick, a step)
## Seconds held in the dark: half a catch's, many times a fall's.
const _HOLD_SPLIT := (SwallowDirector.FADE_OUT + SwallowDirector.HOLD) / 2.0
## Seconds from the door to the loop's jump: the flash, and room for slow frames.
const _FLASH := SwallowDirector.LOOP_FLASH_OUT + 0.35
const _HOLE := 0.1  ## seconds of missing rows that can hide a fall: it holds 0.12
const _GAP_ZERO := 0.001  ## the recording rounds to a millimetre
const _ROUNDING := 0.0005  ## metres a recorded number can lie above the real one

var table: RideTable
var place: RidePlace

## In order. `row`: the last row ridden before it (where they fell or were caught). `at`: the first
## row after the rider was moved, `table.size` when the recording stops first. `kind`, `why` when
## the kind is unclear, and for the door `crossed`, the first row past it.
var resets: Array[Dictionary] = []
## Every landing, in order: its first `row` and the `box` it is on. Coming down on the box they
## stood on last is one only after a `HOP`. Empty for a course without boxes, like `footings`.
var landings: Array[Dictionary] = []
## Every box the rider came to stand on, in order, whether they landed on it or ran onto it: the
## first `row` and the `box`.
var footings: Array[Dictionary] = []

var _x: PackedFloat64Array
var _y: PackedFloat64Array
var _z: PackedFloat64Array
var _vx: PackedFloat64Array
var _vz: PackedFloat64Array
var _tick: PackedFloat64Array
var _feet := PackedStringArray()  ## the box under the feet, row by row
var _last := PackedStringArray()  ## the box last stood on, row by row


func _init(from: RideTable, on: RidePlace) -> void:
	table = from
	place = on
	_x = table.numbers("x")
	_y = table.numbers("y")
	_z = table.numbers("z")
	_vx = table.numbers("vx")
	_vz = table.numbers("vz")
	_tick = table.numbers("tick")
	_find_resets()
	_feet.resize(table.size)
	_last.resize(table.size)
	if not place.boxes.is_empty():
		_find_footings()


func seconds(from: int, to: int) -> float:
	return (_tick[to] - _tick[from]) / Engine.physics_ticks_per_second


func at(row: int) -> Vector3:
	return Vector3(_x[row], _y[row], _z[row])


## Speed over the ground, m/s.
func speed(row: int) -> float:
	return Vector2(_vx[row], _vz[row]).length()


## The first row from `from` up to `end` (not included) on which the rider moves, or −1.
func first_moving(from: int, end: int) -> int:
	for i in range(from, end):
		if speed(i) >= MOVING:
			return i
	return -1


## From the fall or catch to the rider moving again: the hold and their own start. −1 when they
## never did before the next reset or the recording's end.
func seconds_to_moving(reset: Dictionary) -> float:
	var next := resets.find(reset) + 1
	var end: int = resets[next]["row"] if next < resets.size() else table.size
	var moving := first_moving(reset["at"], end)
	return seconds(reset["row"], moving) if moving >= 0 else -1.0


## The box under the rider's feet, "" in the air.
func feet_on(row: int) -> String:
	return _feet[row]


## The box the rider stood on last, at `row` or before it. "" when they have not stood on any since
## the last reset.
func box_before(row: int) -> String:
	return _last[row]


func _find_resets() -> void:
	for i in range(1, table.size):
		var looped := table.number("loop", i) > table.number("loop", i - 1)
		if seconds(i - 1, i) > _HOLE:
			resets.append({
				"kind": UNCLEAR, "row": i - 1, "at": i,
				"why": "%.1f s of the recording are missing" % seconds(i - 1, i),
			})
		elif looped:
			resets.append(_loop_end(i))
		elif is_moved(i) or _is_let_go(i):
			resets.append(_ending(i))
	var last := table.size - 1
	if last < 0:
		return
	if _is_caught(last) or _is_fallen(last):
		resets.append(_ending(table.size))
	elif _loop_end(table.size)["kind"] == DOOR:
		resets.append(_loop_end(table.size))


## Is row `i` further from the row before it than their speed explains?
func is_moved(i: int) -> bool:
	var fastest := maxf(_velocity(i).length(), _velocity(i - 1).length())
	return at(i).distance_to(at(i - 1)) > fastest * seconds(i - 1, i) + _JUMP_SLACK


## A catch on the marker it sends the rider back to barely moves them, but the dark drops back.
func _is_let_go(i: int) -> bool:
	return _is_caught(i - 1) and table.number("void_gap_m", i) >= VoidLogic.RESET_GAP - _JUMP_SLACK


func _ending(i: int) -> Dictionary:
	var before := i - 1
	var caught := _is_caught(before)
	var fallen := _is_fallen(before)
	if not caught and not fallen:
		return {
			"kind": UNCLEAR, "row": before, "at": i,
			"why": "moved %.0f m in one tick, with the dark %.1f m behind and above the fall line" % [
				at(i).distance_to(at(before)), table.number("void_gap_m", before)
			],
		}
	var held := _held_since(before, caught)
	if caught and fallen:
		caught = seconds(held, before) >= _HOLD_SPLIT
	return {"kind": CATCH if caught else FALL, "row": held, "at": i, "why": ""}


## The first row of the hold that ends on `before`: by the `held` column, or in an older file by
## the position standing still (for a catch, no earlier than the dark's arrival). The course sees a
## fall a tick after the rider got there and stops them on the spot, so that fall's place stands
## there twice, and the second row is the hold's first.
func _held_since(before: int, caught: bool) -> int:
	var has_held := table.has("held") and table.number("held", before) > 0.0
	var first := before
	while first > 0:
		if has_held and table.number("held", first - 1) == 0.0:
			break
		if not has_held and at(first - 1) != at(first):
			break
		if caught and not _is_caught(first - 1):
			break
		first -= 1
	return first if has_held or caught else mini(first + 1, before)


func _is_caught(row: int) -> bool:
	return table.number("void_gap_m", row) <= _GAP_ZERO


func _is_fallen(row: int) -> bool:
	return place.is_fallen(_y[row], table.number("progress_m", row))


## The door when the rider reached it within the flash before the loop's jump at `i`, or before the
## recording's end. A reset before that ends the look back: a flash never outlives one.
## Only a row that is past the door however it was rounded counts: outside a corner of the line the
## progress stands still, and the dressed kitchen's door is on one, so a rider can stay a hair short
## of it for many rows that all read as at the door.
func _loop_end(i: int) -> Dictionary:
	var ended := {"kind": SKIP, "row": i - 1, "at": i, "why": ""}
	var since: int = resets[-1]["at"] if not resets.is_empty() else 0
	for row in range(i - 1, since - 1, -1):
		if seconds(row, i - 1) > _FLASH:
			break
		if LoopLogic.has_crossed_door(table.number("progress_m", row) - _ROUNDING, place.door_progress):
			ended["kind"] = DOOR
			ended["crossed"] = row
	return ended


func _velocity(row: int) -> Vector3:
	return Vector3(_vx[row], table.number("vy", row), _vz[row])


func _find_footings() -> void:
	var on_floor := table.numbers("on_floor")
	var loops := table.numbers("loop")
	var starts := {}
	for reset in resets:
		starts[reset["at"]] = true
	var last := ""
	var stood := 0.0  # the height they stood at last, and the most since
	var most := 0.0
	var flew := true
	for i in table.size:
		if starts.has(i):
			last = ""
		if on_floor[i] > 0.0:
			_feet[i] = place.box_under(at(i), 0 if is_nan(loops[i]) else int(loops[i]))
		var box := _feet[i]
		if box.is_empty():
			flew = flew or on_floor[i] == 0.0
			most = maxf(most, _y[i])
		else:
			var landed := flew and (box != last or most - stood >= HOP)
			if landed:
				landings.append({"row": i, "box": box})
			if landed or box != last:
				footings.append({"row": i, "box": box})
			last = box
			stood = _y[i]
			most = stood
			flew = false
		_last[i] = last
