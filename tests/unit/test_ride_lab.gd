extends GutTest
## The labs as the ride report reads them (issue #26): starts and lanes off the built scene, and a
## recording cut into runs, each with how it ended.

const Maker := preload("res://tests/fixtures/ride_maker.gd")

var _gate: RideLab
var _pursuit: RideLab


func before_all() -> void:
	_gate = LabSurvey.of("gate-lab")
	_pursuit = LabSurvey.of("pursuit-lab")


func _ride(lab: RideLab) -> Maker:
	return Maker.new(lab.place, Vector3.ZERO)


## A run from `start` with `cells`, `metres` down the lane at 20 m/s.
func _run(ride: Maker, lab: RideLab, start: String, metres: float, label := start) -> void:
	ride.at = lab.stations[start]
	ride.go(ride.at + Vector3(0, 0, -metres), 20.0, {"station": label})


func _hows(ride: Maker, lab: RideLab) -> Array:
	return lab.runs(ride.trail()).map(func(run: Dictionary) -> String: return run["how"])


func test_the_starts_and_kill_plane_are_the_scene_s() -> void:
	for id: String in ["gate-lab", "pursuit-lab", "obstacle-lab", "surf-lab"]:
		var scene: String = RideEntries.all().filter(
			func(entry: Dictionary) -> bool: return entry["id"] == id)[0]["scene"]
		var live := (load(scene) as PackedScene).instantiate()
		add_child(live)
		var lab := LabSurvey.of(id)
		assert_eq(lab.stations.size(), (live.get("STATIONS") as Array).size(), id)
		for station: Dictionary in live.get("STATIONS"):
			assert_eq(lab.stations.get(station["label"]), station["spawn"], station["label"])
		assert_almost_eq(lab.place.fall_y, float(live.get("_kill_y")), 0.0001)
		assert_almost_eq(lab.radius, 0.35, 0.0001)
		live.free()


func test_a_block_lane_has_its_blocks_and_far_floor() -> void:
	var lane: Dictionary = _gate.lanes.filter(
		func(l: Dictionary) -> bool: return l["label"] == "BLOCKS-5")[0]
	assert_eq(lane["kind"], "blocks")
	assert_eq((lane["blocks"] as Array).size(), 3)
	assert_almost_eq(float(lane["line"]), -60.0, 0.001)
	assert_almost_eq(float(lane["lip"]), -90.0, 0.001)
	assert_almost_eq(float(lane["far"]), -90.0 - 33.5, 0.001)
	# Gap 5 then a block 4.5 deep, so the second starts 14.5 m past the lip.
	var second: Dictionary = _gate.place.box_named(lane["blocks"][1])
	assert_almost_eq((second["center"] as Vector3).z, -90.0 - 14.5 - 2.25, 0.001)
	assert_eq(_gate.place.box_under(Vector3(lane["x"], 0.0, -124.0)), lane["floor"])


func test_how_each_run_ended() -> void:
	var ride := _ride(_gate)
	_run(ride, _gate, "BLOCKS-3", 30.0)
	_run(ride, _gate, "BLOCKS-3", 80.0)
	ride.go(Vector3(ride.at.x, _gate.place.fall_y - 0.1, ride.at.z), 30.0, {"station": "BLOCKS-3"})
	_run(ride, _gate, "BLOCKS-3", 50.0)
	_run(ride, _gate, "BLOCKS-5", 50.0)
	var runs := _gate.runs(ride.trail())
	assert_eq(_hows(ride, _gate), [RideLab.AGAIN, RideLab.FELL, RideLab.LEFT, RideLab.UNFINISHED])
	assert_eq(runs.map(func(run: Dictionary) -> String: return run["start"]),
		["BLOCKS-3", "BLOCKS-3", "BLOCKS-3", "BLOCKS-5"])
	assert_eq(runs[0]["from"], 0)
	assert_eq(runs[1]["from"], int(runs[0]["to"]) + 1)
	assert_eq(runs[3]["to"], ride.rows - 1)


func test_a_recording_that_stops_under_the_kill_plane_ends_in_a_fall() -> void:
	var ride := _ride(_gate)
	_run(ride, _gate, "BLOCKS-3", 80.0)
	ride.go(Vector3(ride.at.x, _gate.place.fall_y - 0.1, ride.at.z), 30.0, {"station": "BLOCKS-3"})
	assert_eq(_hows(ride, _gate), [RideLab.FELL])


func test_a_jump_to_no_start_is_unclear() -> void:
	var ride := _ride(_gate)
	_run(ride, _gate, "BLOCKS-3", 30.0)
	ride.at += Vector3(0, 0, -20)
	ride.stay(0.1, Vector3.ZERO, {"station": "BLOCKS-3"})
	assert_eq(_hows(ride, _gate), [RideLab.UNCLEAR, RideLab.UNFINISHED])


## The dark has caught them once its next step covers the gap; the file never shows a gap of 0.
func test_a_catch_is_told_from_a_restart_by_the_gap() -> void:
	var ride := _ride(_pursuit)
	for gap: float in [0.07, 3.0]:
		ride.gap = 30.0
		_run(ride, _pursuit, "STRAIGHT", 60.0, "STRAIGHT / loop 2")
		ride.gap = gap
		ride.stay(1.0 / 120.0, Vector3.ZERO, {"station": "STRAIGHT / loop 2"})
	ride.gap = 200.0
	_run(ride, _pursuit, "STRAIGHT", 5.0, "STRAIGHT / loop 2")
	assert_eq(_hows(ride, _pursuit), [RideLab.CAUGHT, RideLab.AGAIN, RideLab.UNFINISHED])


## Standing at the start until the dark comes: the reset moves nobody, only the dark leaps back.
func test_a_catch_at_the_start_shows_in_the_gap_alone() -> void:
	var ride := _ride(_pursuit)
	ride.at = _pursuit.stations["STRAIGHT"]
	for gap: float in [200.0, 100.0, 0.05, 200.0]:
		ride.gap = gap
		ride.stay(0.1, Vector3.ZERO, {"station": "STRAIGHT / loop 0"})
	assert_eq(_hows(ride, _pursuit), [RideLab.CAUGHT, RideLab.UNFINISHED])


func test_another_loop_is_another_start() -> void:
	var ride := _ride(_pursuit)
	_run(ride, _pursuit, "STRAIGHT", 60.0, "STRAIGHT / loop 0")
	ride.loop = 2
	_run(ride, _pursuit, "STRAIGHT", 60.0, "STRAIGHT / loop 2")
	assert_eq(_hows(ride, _pursuit), [RideLab.LEFT, RideLab.UNFINISHED])


## Every join turns by the lane's own angle; a sharp one has no length, a rounded one has.
func test_a_seam_lane_has_its_three_joins() -> void:
	var lab := LabSurvey.of("surf-lab")
	assert_eq(lab.lanes.size(), 24)
	for lane in lab.lanes:
		var rounded: bool = (lane["label"] as String).contains("R-")
		assert_eq((lane["joins"] as Array).size(), 3, lane["label"])
		for join: Dictionary in lane["joins"]:
			var length: float = join["from"] - join["to"]
			assert_true(length > 0.4 if rounded else length == 0.0, "%s: %f" % [lane["label"], length])
		assert_almost_eq((lane["side"] as Vector3).length(), 12.0, 0.01)
		assert_eq(float(lane["x"]), lab.stations[lane["label"]].x)


func test_a_row_has_its_openings_and_the_void_under_it() -> void:
	var lab := LabSurvey.of("obstacle-lab")
	assert_eq(lab.lanes.size(), 12)
	for lane in lab.lanes:
		assert_between((lane["openings"] as Array).size(), 2, 3, lane["label"])
		assert_almost_eq(float(lane["near"]) - float(lane["far"]), 6.0 if lane["void"] else 0.0, 0.001)
		assert_eq(is_inf(lane["wall"]), lane["void"])


## The engine's own tick rate, not a number written down twice.
func test_the_dark_s_last_step_follows_the_tick_rate() -> void:
	var rate := Engine.physics_ticks_per_second
	var hows := []
	for ticks: int in [120, 60]:
		Engine.physics_ticks_per_second = ticks
		var ride := _ride(_pursuit)
		_run(ride, _pursuit, "STRAIGHT", 10.0)
		ride.gap = 0.14
		ride.stay(1.0 / 120.0, Vector3.ZERO, {"station": "STRAIGHT"})
		ride.gap = 200.0
		_run(ride, _pursuit, "STRAIGHT", 5.0)
		hows.append(_hows(ride, _pursuit)[0])
	Engine.physics_ticks_per_second = rate
	assert_eq(hows, [RideLab.AGAIN, RideLab.CAUGHT])


## With the rows before a reset lost, a catch or a fall may lie in them.
func test_rows_missing_before_a_reset_leave_its_kind_open() -> void:
	for lost: Array in [[60, 200.0, 0.0], [60, 3.0, 0.0], [60, 200.0, -45.0], [3, 200.0, 0.0]]:
		var ride := _ride(_pursuit)
		ride.gap = lost[1]
		_run(ride, _pursuit, "STRAIGHT", 30.0)
		ride.stay(1.0 / 120.0, Vector3(0, lost[2], 0), {"station": "STRAIGHT"})
		ride.tick += lost[0]
		ride.gap = 200.0
		_run(ride, _pursuit, "STRAIGHT", 5.0)
		assert_eq(_hows(ride, _pursuit)[0],
			RideLab.UNCLEAR if lost[1] < 200.0 or lost[2] < 0.0 else RideLab.AGAIN, str(lost))


## The reader takes every hole in a recording for a reset. A lab ride goes on through one, unless the
## rider comes out of it further off than they could ride.
func test_missing_rows_alone_end_no_run() -> void:
	for metres: float in [10.0, 60.0]:
		var ride := _ride(_gate)
		_run(ride, _gate, "BLOCKS-3", 30.0)
		ride.tick += 60
		ride.at.z -= metres
		ride.go(ride.at + Vector3(0, 0, -5), 20.0, {"station": "BLOCKS-3"})
		assert_eq(_hows(ride, _gate),
			[RideLab.UNFINISHED] if metres < 20.0 else [RideLab.UNCLEAR, RideLab.UNFINISHED])
