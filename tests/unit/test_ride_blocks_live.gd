extends GutTest
## `RideBlocks` on real rides: the real player on the real course, recorded by the real
## `RideRecorder`. What happened is read off the live scene as it happens (the block under the
## feet, the speed off it) and the report has to say the same (#17).

const SCENE := preload("res://scenes/slice_blocks.tscn")
const SPEED := 15.0

var _course: Node3D
var _player: Node
var _watch: Watch


class Watch:
	extends Node
	var recorder := RideRecorder.new()
	var course: Node3D
	var under: Array[String] = []  ## every block stood on, in order, once per visit
	var last := ""

	func _init() -> void:
		process_physics_priority = 1000

	func _physics_process(_delta: float) -> void:
		recorder.record(course)
		var player: CharacterBody3D = course.get_node("Player")
		var now := ""
		if player.is_on_floor():
			var ray := PhysicsRayQueryParameters3D.create(
				player.global_position, player.global_position + Vector3.DOWN * 2.0)
			ray.exclude = [player.get_rid()]
			var hit := player.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit and str(hit["collider"].name).begins_with("Block"):
				now = str(hit["collider"].name)
		if now and now != last:
			under.append(now)
		last = now


func before_each() -> void:
	_course = SCENE.instantiate()
	add_child(_course)
	_player = _course.get_node("Player")
	_watch = Watch.new()
	_watch.course = _course
	_watch.recorder.open("first-course-blocks-live-%d" % OS.get_process_id())
	add_child(_watch)


func after_each() -> void:
	Input.action_release("move_forward")
	Input.action_release("jump")
	Input.action_release("activate")
	_watch.recorder.close()
	var path := _watch.recorder.path
	_watch.free()
	_course.free()
	DirAccess.remove_absolute(path)


func _table() -> RideTable:
	_watch.recorder._file.flush()
	return RideTable.parse(FileAccess.get_file_as_string(_watch.recorder.path))


func _press_b() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_B
	key.pressed = true
	Input.parse_input_event(key)
	await wait_physics_frames(2)


## Puts the rider on the hand-off facing the Target and clicks it.
func _open_the_gate() -> void:
	_player.global_position = Vector3(0, 1.0, -604)
	_player.velocity = Vector3.ZERO
	_course.reseed_progress(604.0)
	await wait_physics_frames(30)
	var camera := _player.get_node("Head/Camera") as Camera3D
	var gate: Node3D = _course.current_gate()
	var to: Vector3 = gate.global_position + gate.target_offset - camera.global_position
	var look := InputEventMouseMotion.new()
	look.relative = Vector2(0.0, -atan2(to.y, -to.z) / _player.MOUSE_SENS)
	_player._unhandled_input(look)
	await wait_physics_frames(2)
	Input.action_press("activate")
	await wait_physics_frames(2)
	Input.action_release("activate")
	look = InputEventMouseMotion.new()
	look.relative = Vector2(0.0, atan2(to.y, -to.z) / _player.MOUSE_SENS)
	_player._unhandled_input(look)
	await wait_seconds(GateLogic.ANIM_DURATION + 0.2)


## Runs off the lip, jumping so as to come down in the middle of each next platform. With `hold`
## the jump key stays down, so every landing is a hop.
func _ride(spacing: Array, jumps: bool, hold: bool) -> void:
	var seq := BlockSeq.new(spacing[2], spacing[1], 0.0, Vector3(3, 1, spacing[3]))
	var reach: float = SPEED * 2.0 * SourceMove.JUMP_SPEED / SourceMove.GRAVITY
	var targets: Array[float] = []
	for centre: Vector3 in seq.centres():
		targets.append(614.0 - centre.z)
	targets.append(614.0 + seq.void_length() + 3.0)
	Input.action_press("move_forward")
	var next := 0
	var speed := SPEED
	var best := 0.0
	for frame in 600:
		var progress: float = -_player.global_position.z
		if progress < best - 20.0:
			break  # The fall reset put them back.
		best = maxf(best, progress)
		_player.velocity = Vector3(0, _player.velocity.y, -speed)
		if jumps and next < targets.size() and _player.is_on_floor() \
				and progress >= targets[next] - reach - 0.1:
			# Each jump is paced to come down in the middle of what is next.
			speed = (targets[next] - progress) * SPEED / reach
			_player.velocity = Vector3(0, _player.velocity.y, -speed)
			Input.action_press("jump")
			next += 1
		elif not hold and not _player.is_on_floor():
			Input.action_release("jump")
		await get_tree().physics_frame
		if _player.global_position.y < -7.0 or progress > 660.0:
			break
	Input.action_release("move_forward")
	Input.action_release("jump")
	await wait_physics_frames(30)


func _cross(picks: int) -> void:
	for i in picks:
		await _press_b()
	await _open_the_gate()
	var spacing: Array = _course.SPACINGS.filter(func(s: Array) -> bool:
		return s[0] == _course.get_node("HUD/StationLabel").text)[0]
	await _ride(spacing, true, false)
	var found: Array = RideBlocks.tries(_table())["tries"]
	assert_eq(found.size(), 1)
	if found.size() != 1:
		return
	var one: Dictionary = found[0]
	assert_eq(one["spacing"], spacing[0])
	assert_eq(one["how"], RideGate.CROSSED)
	var seen: Array = _watch.under
	var said: Array = one["stops"].filter(func(stop: Dictionary) -> bool:
		return stop["at"] > 0 and stop["at"] <= spacing[2]).map(
		func(stop: Dictionary) -> String: return "Block%d" % (stop["at"] - 1))
	assert_eq(said, seen, "the blocks the live scene saw under the feet")
	assert_eq(seen.size(), spacing[2], "every block was landed on")
	assert_almost_eq(float(one["stops"][0]["off"]), SPEED, 0.5)
	for line in RideBlocks.lines(RideTrail.new(_table(), RidePlace.for_ride("first-course-blocks"))):
		gut.p(line)


func test_a_crossing_of_the_spacing_the_course_starts_on() -> void:
	await _cross(0)


func test_a_crossing_of_the_next_spacing() -> void:
	await _cross(1)


func test_a_crossing_of_the_one_after() -> void:
	await _cross(2)


func test_a_miss_off_the_lip() -> void:
	await _open_the_gate()
	await _ride(_course.SPACINGS[2], false, false)
	await wait_seconds(1.5)
	var found: Array = RideBlocks.tries(_table())["tries"]
	assert_eq(found.size(), 1)
	if found.size() == 1:
		assert_eq(found[0]["how"], RideLab.FELL)
		assert_eq(found[0]["stops"].size(), 1)
	assert_eq(_watch.under, [] as Array[String])
