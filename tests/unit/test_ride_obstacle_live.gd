extends GutTest
## The obstacle lab's answer against rides on the real lab (issue #26): scripted input,
## the real recorder, and what happened taken from the live scene (the player's own collisions, the
## lab's own kill plane), never from the recording. Longer rides are probes, not kept here.

const WAIT_TICKS := 1500
## Ticks run this much faster than the clock, each still 1/120 s to the game.
const HURRY := 8
const KEYS: Array[StringName] = [&"move_forward", &"move_left", &"move_right", &"jump"]

var _lab: Node
var _player: Player
var _watch: Watch


## Records each tick after the game has moved, as `RideSession` does, and notes the truth.
class Watch:
	extends Node
	var lab: Node
	var player: Player
	var recorder := RideRecorder.new()
	var falls := 0
	var screens: Array[Dictionary] = []  ## every first touch of a row's screen in a run
	var ticks := 0
	var _speed := 0.0
	var _run := 0
	var _was_low := false

	func _init() -> void:
		process_physics_priority = 1000

	func _physics_process(_delta: float) -> void:
		recorder.record(lab)
		var low: bool = player.global_position.y < float(lab.get("_kill_y"))
		falls += 1 if low and not _was_low else 0
		_was_low = low
		for i in player.get_slide_collision_count():
			_note(str((player.get_slide_collision(i).get_collider() as Node).name))
		_speed = Vector2(player.velocity.x, player.velocity.z).length()
		ticks += 1

	func next_run() -> void:
		_run += 1

	func _note(body: String) -> void:
		if not body.begins_with("Obs"):
			return
		var row := body.substr(3, 3)
		for known in screens:
			if known["row"] == row and known["run"] == _run:
				return
		screens.append({"row": row, "run": _run, "before": _speed})


func before_each() -> void:
	Engine.max_physics_steps_per_frame *= HURRY
	Engine.physics_ticks_per_second *= HURRY
	Engine.time_scale = HURRY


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
		Engine.physics_ticks_per_second /= HURRY
		Engine.max_physics_steps_per_frame /= HURRY


func _open(id: String) -> void:
	var entry: Dictionary = RideEntries.all().filter(
		func(e: Dictionary) -> bool: return e["id"] == id)[0]
	_lab = (load(entry["scene"]) as PackedScene).instantiate()
	add_child(_lab)
	_player = _lab.get_node("Player") as Player
	_watch = Watch.new()
	_watch.lab = _lab
	_watch.player = _player
	_watch.recorder.open("live-test-%d" % OS.get_process_id())
	add_child(_watch)


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	_lab._unhandled_input(event)
	_watch.next_run()


func _until(done: Callable) -> void:
	for i in WAIT_TICKS:
		if done.call():
			return
		await get_tree().physics_frame
	fail_test("the ride never got there: at %s, screens %s" % [_player.global_position, _watch.screens])


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


func _trail(lab: RideLab) -> RideTrail:
	_calm()
	_watch.recorder._file.flush()
	var table := RideTable.parse(FileAccess.get_file_as_string(_watch.recorder.path))
	assert_eq(table.problems.size(), 0, "a clean recording: %s" % [table.problems])
	assert_eq(table.size, _watch.ticks)
	return RideTrail.new(table, lab.place)


## Held jump keeps the way over the ground as it is, so a run goes where it is aimed: `x` across
## the lane at the first row.
func _aim(x: float) -> void:
	_player.velocity.x = x / 40.0 * 18.0


func test_screens_passed_clipped_and_fallen_at() -> void:
	_open("obstacle-lab")
	Input.action_press(&"jump")
	Input.action_press(&"move_forward")
	var z := func() -> float: return _player.global_position.z
	# The straight: through the slot, a shoulder on its edge, and flat on the screen.
	for x: float in [2.25, 1.5, 0.0]:
		_press(KEY_R)
		_aim(x)
		if x > 0.0:
			await _until(func() -> bool: return z.call() < -46.0)
		else:
			await _until(func() -> bool: return _watch.screens.size() >= 2)
			await _ticks(20)
	# Over the void: flat on the screen and down, then through the slot to the far floor.
	_press(KEY_N)
	_aim(0.0)
	await _until(func() -> bool: return _watch.falls == 1 and z.call() > -10.0)
	_press(KEY_R)
	_aim(2.25)
	await _until(func() -> bool: return _player.is_on_floor() and z.call() < -43.0)
	await _ticks(5)
	var lab := LabSurvey.of("obstacle-lab")
	var tries := RideObstacle.tries(_trail(lab), lab)
	assert_eq(tries.map(func(one: Dictionary) -> String: return one["how"]), [
		RideObstacle.CLEAN, RideObstacle.CLIPPED, RideObstacle.CLIPPED, RideObstacle.FELL, RideObstacle.CLEAN,
	])
	assert_eq(tries.map(func(one: Dictionary) -> bool: return one["touched"]),
		[false, true, true, true, false])
	assert_eq(_watch.screens.map(func(s: Dictionary) -> String: return s["row"]), ["SC1", "SC1", "HS1"])
	var touched := tries.filter(func(one: Dictionary) -> bool: return one["touched"])
	for i in touched.size():
		assert_almost_eq(float(touched[i]["before"]), float(_watch.screens[i]["before"]), 0.01)
