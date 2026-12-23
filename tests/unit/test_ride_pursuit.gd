extends GutTest
## What the pursuit lab's recording says came before each catch (issue #26), on made-up rides.
## `test_ride_pursuit_gate_live.gd` rides the real lab.

const Maker := preload("res://tests/fixtures/ride_maker.gd")
const TICK := 1.0 / 120.0
const BACK := 180.0  ## degrees of view: straight at the dark

var _lab: RideLab
var _ride: Maker
var _label := ""
var _cells := {}  ## what every row holds besides


func before_all() -> void:
	_lab = LabSurvey.of("pursuit-lab")


func before_each() -> void:
	_cells = {}
	_ride = Maker.new(_lab.place, Vector3.ZERO)


func _reset(loop: int, station := "STRAIGHT") -> void:
	_label = "%s / loop %d" % [station, loop]
	_ride.loop = loop
	_ride.at = _lab.stations[station]
	_ride.gap = 200.0
	_ride.stay(TICK, Vector3.ZERO, _cells.merged({"station": _label}))


## `seconds` at `speed` down the lane (negative: back toward the dark), the gap ending at `gap`.
func _move(seconds: float, speed: float, gap: float, view := 0.0) -> void:
	var count := roundi(seconds / TICK)
	var from: float = _ride.gap
	for i in count:
		_ride.at.z -= speed * TICK
		_ride.gap = lerpf(from, gap, float(i + 1) / count)
		_ride.stay(TICK, Vector3(0, 0, -speed),
			_cells.merged({"station": _label, "view_yaw_deg": view, "on_floor": 1}))


func _catches() -> Array[Dictionary]:
	return RidePursuit.catches(_ride.trail(), _lab)


func _lines() -> String:
	return "\n".join(RidePursuit.lines(_ride.trail(), _lab))


func test_a_catch_while_standing() -> void:
	_reset(2)
	_move(10.0, 11.0, 27.0)
	_move(3.0, 0.0, 0.05)
	_reset(2)
	var found := _catches()
	assert_eq(found.size(), 1)
	assert_eq(found[0]["loop"], 2)
	assert_almost_eq(float(found[0]["seconds"]), 13.0, 0.01)
	assert_almost_eq(float(found[0]["speed"]), 0.0, 0.001)
	assert_almost_eq(float(found[0]["stalled"]), 3.0, 0.01)
	assert_almost_eq(float(found[0]["gap"]), 27.0, 0.05)
	assert_almost_eq(float(found[0]["closing"]), 27.0 / 3.0, 0.05)
	assert_almost_eq(float(found[0]["own"]), 0.0, 0.01)
	assert_eq(found[0]["looked"], -1.0)
	assert_eq(_lines(), "\n".join([
		"1 catch, 0 falls. Whether it felt fair a recording can't tell; what came before:",
		"Catch 1 (STRAIGHT, loop 2, 13.0 s after the reset): at 0.0 m/s, under 2 m/s forward for the"
			+ " last 3.0 s. The dark was 27.0 m behind and closed at 9.0 m/s. Never looked back.",
	]))


## Only the last stall counts, and a step forward too short to matter does not end it.
func test_the_last_stall_begins_after_the_last_real_headway() -> void:
	_reset(5)
	_move(4.0, 11.0, 30.0)
	_move(1.0, 0.0, 21.0)
	_move(1.0, 11.0, 25.0)
	_move(1.0, 1.5, 16.0)
	_move(0.1, 11.0, 15.5)
	_move(1.9, 1.5, 0.05)
	_reset(5)
	var found := _catches()
	assert_almost_eq(float(found[0]["stalled"]), 3.0, 0.02)
	assert_almost_eq(float(found[0]["gap"]), 25.0, 0.1)
	assert_almost_eq(float(found[0]["speed"]), 1.5, 0.001)


## Riding back at 11 m/s against the dark's 9.
func test_riding_back_toward_the_dark_is_told_from_the_dark_s_own_speed() -> void:
	_reset(2)
	_move(4.0, 11.0, 40.0)
	_move(2.0, -11.0, 0.05)
	_reset(2)
	var found := _catches()
	assert_almost_eq(float(found[0]["closing"]), 20.0, 0.1)
	assert_almost_eq(float(found[0]["own"]), 11.0, 0.05)
	assert_string_contains(_lines(), "closed at 20.0 m/s, 11.0 of it their own way back")


func test_when_they_last_looked_back() -> void:
	_reset(2)
	_move(2.0, 11.0, 27.0, BACK - 50.0)
	_move(1.0, 11.0, 27.0, BACK - 70.0)
	_move(3.0, 0.0, 0.05)
	_reset(2)
	_move(2.0, 11.0, 27.0)
	_move(3.0, 0.0, 0.05, -BACK + 50.0)
	_reset(2)
	_move(1.0, 0.0, 199.0)
	var found := _catches()
	assert_eq(found.size(), 2)
	assert_almost_eq(float(found[0]["looked"]), 4.0, 0.02)
	assert_eq(found[1]["looked"], 0.0)
	assert_string_contains(_lines(), "Last turned toward it 4.0 s before.")
	assert_string_contains(_lines(), "Turned toward it.")
	assert_string_contains(_lines(), "How far up or down they looked isn't recorded:"
		+ " far enough and the dark counts them as turned away.")


## A catch 3 s after the rider turned by `view` degrees, `pitch` up or down, `x` metres off the middle.
func _pitched_catch(view: float, pitch: float, x := 0.0, glance := 0) -> void:
	_ride = Maker.new(_lab.place, Vector3.ZERO)
	_ride.with_new_columns().columns.append("view_pitch_deg")
	_cells = {"view_pitch_deg": 0.0}
	_reset(2)
	_ride.at.x = x
	_cells = {"view_pitch_deg": pitch, "glance": glance}
	_move(2.0, 11.0, 8.0, view)
	_cells = {"view_pitch_deg": 0.0}
	_move(3.0, 0.0, 0.05)
	_reset(2)


## With the pitch recorded the dark's own rule decides: 60 degrees off it in all, sideways and up or
## down together, or the look-behind key.
func test_with_the_pitch_recorded_the_dark_s_own_rule_decides() -> void:
	for one: Array in [
		[BACK, 0.0, true], [BACK, 59.0, true], [BACK, -59.0, true], [BACK, 61.0, false],
		[BACK, -61.0, false], [BACK - 50.0, 0.0, true], [BACK - 50.0, 45.0, false],
		[-BACK + 50.0, -45.0, false], [0.0, 0.0, false],
	]:
		_pitched_catch(one[0], one[1])
		assert_almost_eq(float(_catches()[0]["looked"]), 3.0 if one[2] else -1.0, 0.02, str(one))
		assert_string_contains(_lines(), "The dark last counted them as looking back 3.0 s before."
			if one[2] else "The dark never counted them as looking back.")
		assert_false("isn't recorded" in _lines(), str(one))
	_pitched_catch(BACK, 65.0, 0.0, 1)
	assert_almost_eq(float(_catches()[0]["looked"]), 3.0, 0.02, "the key alone is enough")


## Beside the lane's middle the dark, close by, stands to the side: a view that faces it straight back
## there no longer counts.
func test_with_the_pitch_recorded_the_dark_stands_where_it_is() -> void:
	_pitched_catch(BACK - 50.0, 0.0, 6.0)
	assert_almost_eq(float(_catches()[0]["looked"]), 3.0, 0.02, "the middle lies on that side")
	_pitched_catch(-BACK + 50.0, 0.0, 6.0)
	assert_gt(float(_catches()[0]["looked"]), 3.2, "and not on this one")


func test_with_the_pitch_recorded_a_look_at_the_catch_itself() -> void:
	_pitched_catch(0.0, 0.0)
	_cells = {"view_pitch_deg": 30.0}
	_move(2.0, 0.0, 0.05, BACK)
	_reset(2)
	assert_eq(_catches()[1]["looked"], 0.0)
	assert_string_contains(_lines(), "closed at 100.0 m/s. The dark counted them as looking back.")


## The last row before a catch can have the dark past a rider who runs into it: it is ahead of them
## then, and that is no look back.
func test_the_dark_passing_over_them_is_no_look_back() -> void:
	for gap: float in [-0.064, 0.0]:
		_pitched_catch(0.0, 0.0)
		_move(2.0, -11.0, gap)
		_reset(2)
		assert_eq(_catches()[1]["looked"], -1.0, str(gap))


## Looking back in an earlier run is not looking back in this one, and nor is that run's stall.
func test_a_run_keeps_to_itself() -> void:
	_reset(2)
	_move(2.0, 0.0, 180.0, BACK)
	_reset(2)
	_move(3.0, 0.0, 0.05)
	_reset(2)
	var found := _catches()
	assert_eq(found.size(), 1)
	assert_almost_eq(float(found[0]["seconds"]), 3.0, 0.01)
	assert_eq(found[0]["looked"], -1.0)
	assert_almost_eq(float(found[0]["stalled"]), 3.0, 0.02)
	assert_almost_eq(float(found[0]["gap"]), 200.0, 0.1)


func test_a_catch_on_the_way_down_says_so() -> void:
	_reset(2)
	_move(2.0, 11.0, 8.0)
	for i in 40:
		_ride.at += Vector3(6, -9, 0) * TICK
		_ride.gap = lerpf(8.0, 0.05, (i + 1) / 40.0)
		_ride.stay(TICK, Vector3(6, -9, 0), {"station": _label, "on_floor": 0})
	_reset(2)
	assert_string_contains(_lines(), "1 catch, 0 falls.")
	assert_string_contains(_lines(), "at 6.0 m/s, already falling off the lane, under 2 m/s forward")


## Steps forward between stops: the last stop alone would tell a story of 0.3 s.
func test_stop_and_go_says_how_much_headway_it_made() -> void:
	_reset(2)
	_move(5.0, 11.0, 40.0)
	for i in 10:
		_move(0.7, 0.0, 38.0 - i * 4.0)
		_move(0.3, 11.0, 37.0 - i * 4.0)
	_move(0.5, 0.0, 0.05)
	_reset(2)
	assert_string_contains(_lines(), "under 2 m/s forward for the last 0.5 s.")
	assert_string_contains(_lines(), "Over their last 10 s they made 3.3 m/s forward.")
	_ride = Maker.new(_lab.place, Vector3.ZERO)
	_reset(2)
	_move(5.0, 11.0, 40.0)
	_move(4.0, 0.0, 0.05)
	_reset(2)
	assert_false("Over their last" in _lines(), "one long stop tells it all")
	_ride = Maker.new(_lab.place, Vector3.ZERO)
	_reset(2)
	_move(4.0, 6.0, 10.0)
	_move(1.0, 1.0, 0.05)
	_reset(2)
	assert_string_contains(_lines(), "Over their last 5 s they made 5.0 m/s forward.")


## The lane's progress starts under the feeder's end: riding down it moves the rider, not the count.
func test_the_feeder_s_headway_does_not_count_for_the_dark() -> void:
	_reset(2, "FEEDER")
	_move(1.5, 11.0, 0.05)
	_reset(2)
	assert_lt(_ride.trail().table.numbers("progress_m")[60], 0.001)
	assert_string_contains(_lines(),
		"at 11.0 m/s, on the feeder, where the dark counts no headway, for the last 1.5 s.")
	assert_false("under 2 m/s" in _lines())
	assert_false("Over their last" in _lines())
	assert_almost_eq(float(_catches()[0]["gap"]), 200.0, 1.0)


## Back past the start of the straight: only the time there goes uncounted.
func test_back_onto_the_feeder_counts_from_there() -> void:
	_reset(2)
	_move(1.0, -160.0, 27.0)
	_move(3.0, -11.0, 0.05)
	_reset(2)
	assert_almost_eq(float(_catches()[0]["stalled"]), 3.0, 0.02)


## Off the feeder and stopped on the straight: only the stop is a stall.
func test_riding_down_the_feeder_is_no_stall() -> void:
	_reset(2, "FEEDER")
	_move(8.0, 11.0, 27.0)
	_move(3.0, 0.0, 0.05)
	_reset(2)
	assert_almost_eq(float(_catches()[0]["stalled"]), 3.0, 0.02)


func test_a_key_on_the_way_down_is_still_a_fall() -> void:
	_reset(2)
	_move(2.0, 11.0, 60.0)
	for i in 40:
		_ride.at += Vector3(6, -9, 0) * TICK
		_ride.stay(TICK, Vector3(6, -9, 0), {"station": _label, "on_floor": 0})
	_ride.at = Vector3(0, 0, -900)
	_move(1.0, 11.0, 50.0)
	assert_eq(_lines().get_slice(".", 0), "0 catches, 1 fall")
	assert_false("Unclear" in _lines(), "told already")


func test_no_catch_says_how_close_the_dark_came() -> void:
	_reset(2)
	_move(4.0, 11.0, 31.0)
	_move(1.0, 11.0, 46.0)
	assert_eq(_lines(), "0 catches, 0 falls. The dark came no closer than 31.0 m.")


func test_falls_count_and_an_unclear_end_is_said() -> void:
	_reset(2)
	_move(2.0, 11.0, 60.0)
	_ride.go(Vector3(_ride.at.x, _lab.place.fall_y - 0.1, _ride.at.z), 30.0, {"station": _label})
	_reset(2)
	_move(1.0, 11.0, 150.0)
	_ride.at.z -= 30.0
	_move(1.0, 11.0, 100.0)
	assert_string_contains(_lines(), "0 catches, 1 fall.")
	assert_string_contains(_lines(),
		"Unclear: 1 run ended with a jump to no start of this lab, or at missing rows.")


func test_the_report_answers_for_the_lab() -> void:
	_reset(2)
	_move(1.0, 11.0, 150.0)
	var said := RideReport.lines("pursuit-lab_x.csv", _ride.text(), null, LabSurvey.of)
	assert_string_contains(said[1], "The dark came no closer than 150.0 m.")
	said = RideReport.lines("pursuit-lab_x.csv", "time_s,tick\n1,2\n", null, LabSurvey.of)
	assert_string_contains(said[1], "void_gap_m")
