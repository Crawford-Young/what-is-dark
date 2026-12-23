class_name RideLab
extends RefCounted
## What a lab's recording is read against (issue #26): its starts, its kill plane and its lanes,
## all read off the built scene by `LabSurvey`. A lab ride is a string of runs, each from one start
## to the reset that ends it.

const FELL := RideTrail.FALL
const CAUGHT := RideTrail.CATCH
const AGAIN := "started over"  ## the same start again: the R key, or 0 / 2 / 5 for the same loop
const LEFT := "left for another start"
const UNFINISHED := RideLaps.UNFINISHED
const UNCLEAR := RideTrail.UNCLEAR
## What every lab's answer reads. The pursuit lab's needs progress, loop and gap as well.
const NEEDED: Array[String] = [
	"time_s", "tick", "x", "y", "z", "vx", "vy", "vz", "on_floor", "view_yaw_deg", "station",
]

const _AT_START := 1.0  ## metres from the spawn on the first tick after a reset: 0.3 at 35 m/s
const _UNDER := 0.1  ## metres: standing on an edge, the capsule sinks 0.08
const _LEAP := 2.0  ## metres in a tick the dark falls back only by starting over
## The lab's dark takes its step and catches in one tick, before the row is written, so the last row
## of a catch still shows a gap: up to one step of a stall's closing speed, plus the rounding.
## Rows lost before the reset may hold more of its steps.
const _ROUNDING := 0.001

var stations: Dictionary[String, Vector3] = {}  ## label → spawn
var place := RidePlace.new()  ## the kill plane as `fall_y`, and the boxes landings are named by
var lanes: Array[Dictionary] = []  ## each lab's own keys, see `LabSurvey`
var radius := 0.0  ## the rider's capsule
var height := 0.0


## The start a row belongs to: the lab's own label, without the pursuit lab's loop.
func start_at(table: RideTable, row: int) -> String:
	return table.text("station", row).get_slice(" / ", 0)


## The runs in order: rows `from` and `to`, the `start` it set out from and `how` it ended. Missing
## rows alone end none, unlike in `RideTrail.resets`: `RideTable` has said that they are missing.
func runs(trail: RideTrail) -> Array[Dictionary]:
	var gap := trail.table.numbers("void_gap_m")
	var loop := trail.table.numbers("loop")
	var rows: Array[int] = []
	for i in range(1, trail.table.size):
		# A catch where the rider already stands at the start moves nobody: only the dark leaps back.
		if trail.is_moved(i) or gap[i] - gap[i - 1] > _LEAP or loop[i] > loop[i - 1]:
			rows.append(i)
	rows.append(trail.table.size)
	var found: Array[Dictionary] = []
	var from := 0
	for next in rows:
		found.append({
			"from": from, "to": next - 1, "start": start_at(trail.table, from),
			"how": _ending(trail, next),
		})
		from = next
	return found


func _ending(trail: RideTrail, next: int) -> String:
	var last := next - 1
	var table := trail.table
	var tick := 1.0 / Engine.physics_ticks_per_second
	if place.is_fallen(table.number("y", last), 0.0):
		return FELL
	if next == table.size:
		return UNFINISHED
	var gap := table.number("void_gap_m", last)
	if gap <= VoidLogic.CATCH_RATE * tick + _ROUNDING:
		return CAUGHT
	var start := start_at(table, next)
	if not stations.has(start) or trail.at(next).distance_to(stations[start]) > _AT_START:
		return UNCLEAR
	if table.text("station", next) != table.text("station", last):
		return LEFT
	var lost := trail.seconds(last, next) - tick
	var low := table.number("y", last) + table.number("vy", last) * lost \
		- SourceMove.GRAVITY * lost * lost / 2.0
	var may_fall: bool = table.number("on_floor", last) == 0.0 and place.is_fallen(low, 0.0)
	if may_fall or gap <= VoidLogic.CATCH_RATE * lost:
		return UNCLEAR
	return AGAIN


## The row on which a run's rider last went under the floors for good, or −1: a fall is one also
## when they started over on the way down. For a lab whose floors are at 0.
func went_down(trail: RideTrail, run: Dictionary) -> int:
	var row: int = run["to"]
	if trail.at(row).y >= -_UNDER:
		return -1
	while row > run["from"] and trail.at(row - 1).y < -_UNDER:
		row -= 1
	return row
