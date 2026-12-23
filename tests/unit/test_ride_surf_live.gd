extends GutTest
## The surf lab's answer against rides on the real lab (issue #26): scripted steering, the real
## recorder, and what happened taken from the live scene (the player's own collisions and speed, the
## lab's own kill plane), never from the recording. Longer rides are probes, not kept here.

const Live := preload("res://tests/unit/test_ride_obstacle_live.gd")
const WAIT_TICKS := 1500
const ACROSS := 3.0  ## metres beside the spine the rider keeps to
const KEYS: Array[StringName] = [&"move_forward", &"move_left", &"move_right"]

var _lab: Node
var _player: Player
var _watch: SurfWatch


## Also notes each tick of the run: where, how fast, and whether anything was touched.
class SurfWatch:
	extends Live.Watch
	var rows: Array[Dictionary] = []

	func _physics_process(delta: float) -> void:
		super(delta)
		rows.append({
			"run": _run, "z": player.global_position.z, "speed": player.velocity.length(),
			"touching": player.get_slide_collision_count() > 0,
		})


func before_each() -> void:
	Engine.max_physics_steps_per_frame *= Live.HURRY
	Engine.physics_ticks_per_second *= Live.HURRY
	Engine.time_scale = Live.HURRY
	_lab = (load("res://scenes/surf_lab.tscn") as PackedScene).instantiate()
	add_child(_lab)
	_player = _lab.get_node("Player") as Player
	_watch = SurfWatch.new()
	_watch.lab = _lab
	_watch.player = _player
	_watch.recorder.open("live-test-%d" % OS.get_process_id())
	add_child(_watch)


func after_each() -> void:
	_calm()
	for key in KEYS:
		Input.action_release(key)
	_watch.recorder.close()
	DirAccess.remove_absolute(_watch.recorder.path)
	_watch.free()
	_lab.free()


## Back to the clock's own pace: the report counts seconds by the engine's tick rate.
func _calm() -> void:
	if Engine.time_scale > 1.0:
		Engine.time_scale = 1.0
		Engine.physics_ticks_per_second /= Live.HURRY
		Engine.max_physics_steps_per_frame /= Live.HURRY


func _label() -> String:
	return _lab.get("STATIONS")[_lab.get("_station")]["label"]


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	_lab._unhandled_input(event)


func _hold(key: StringName, held: bool) -> void:
	if held:
		Input.action_press(key)
	else:
		Input.action_release(key)


## Down the lane of `label` on its right face, steering back to it, until past `off_at`, where they
## steer away; to the kill plane either way.
func _ride(label: String, off_at := -INF) -> void:
	while _label() != label:
		_press(KEY_N)
	_watch.next_run()
	_player.velocity = Vector3(2, 0, -10)
	var x: float = _lab.get("STATIONS")[_lab.get("_station")]["spawn"].x
	var falls := _watch.falls
	for i in WAIT_TICKS:
		var at := _player.global_position
		var slips := at.z < off_at
		_hold(&"move_forward", at.z > -1.0)
		_hold(&"move_left", at.x - x > ACROSS and not slips)
		_hold(&"move_right", slips or at.x - x < 0.8)
		await get_tree().physics_frame
		if _watch.falls > falls:
			return
	fail_test("the ride never got there: %s at %s" % [label, _player.global_position])


func test_runs_finished_and_fallen_off_with_their_speeds_and_time_off() -> void:
	await _ride("A-10°")
	await _ride("A-10°", -46.0)
	await _ride("A-10°", -20.0)
	await _ride("AR-10°")
	_calm()
	_watch.recorder._file.flush()
	var table := RideTable.parse(FileAccess.get_file_as_string(_watch.recorder.path))
	assert_eq(table.problems.size(), 0, "a clean recording: %s" % [table.problems])
	assert_eq(table.size, _watch.ticks)
	var lab := LabSurvey.of("surf-lab")
	var tries := RideSurf.tries(RideTrail.new(table, lab.place), lab)
	assert_eq(tries.map(func(one: Dictionary) -> String: return one["how"]),
		[RideSurf.FINISHED, RideSurf.FELL, RideSurf.SHORT, RideSurf.FINISHED])
	for i: int in [0, 3]:
		_check(tries[i], i + 1)


## Thrown off a sharp 30° join: after the third ramp the live rider touches nothing but its edge.
func test_a_run_thrown_over_the_last_ramp() -> void:
	await _ride("A-30°")
	_calm()
	_watch.recorder._file.flush()
	var table := RideTable.parse(FileAccess.get_file_as_string(_watch.recorder.path))
	var lab := LabSurvey.of("surf-lab")
	var one := RideSurf.tries(RideTrail.new(table, lab.place), lab)[0]
	var joins: Array = one["lane"]["joins"]
	var touched := func(from: float, to: float) -> int:
		return _watch.rows.filter(func(row: Dictionary) -> bool:
			return row["touching"] and row["z"] < from - 1.0 and row["z"] > to).size()
	assert_eq(touched.call(joins[2]["to"], one["lane"]["spine"][-1].z), 0, "never on the last ramp")
	assert_eq(touched.call(joins[0]["to"], joins[1]["from"]), 0, "nor on the second")
	assert_gt(touched.call(joins[1]["to"], joins[2]["from"]), 10, "but on the third")
	assert_eq([one["how"], one["ramp"], one["over"]], [RideSurf.FLOWN, 3, 2])


## A finished run's numbers against the live ones: touching the ramp until its end, its speeds
## there, and the ticks without a touch in between.
func _check(one: Dictionary, run: int) -> void:
	var joins: Array = one["lane"]["joins"]
	var end: float = one["lane"]["spine"][-1].z
	var rows := _watch.rows.filter(func(row: Dictionary) -> bool: return row["run"] == run and row["z"] > end)
	var at_join := rows.filter(
		func(row: Dictionary) -> bool: return row["z"] > (joins[0]["from"] + joins[0]["to"]) / 2.0)
	var between := rows.filter(func(row: Dictionary) -> bool: return row["z"] < joins[0]["from"])
	var airborne := between.filter(func(row: Dictionary) -> bool: return not row["touching"])
	assert_almost_eq(float(one["in"]), float(at_join[-1]["speed"]), 0.01)
	assert_almost_eq(float(one["out"]), float(rows[-1]["speed"]), 0.01)
	assert_almost_eq(float(one["off"]) * 120.0, float(airborne.size()), 2.0)
	assert_between(airborne.size(), 10, between.size() - 10, "both on and off the ramp")
