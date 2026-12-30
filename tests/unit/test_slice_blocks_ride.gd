extends GutTest
## Rides of the real player on `SliceBlocks` (#17), driven by the game's input actions. z is
## PROGRESS. The rider is stood on the Handoff at a speed, clicks, holds W and jumps either at each
## far edge or all the way.

const NEAR_LIP := 614.0
const SPEED := 15.0  ## inside the owner's natural 15-19 m/s
const ENTRY := 604.0
## [label, edge gap, block count, block depth] - stated by hand.
const SPACINGS := [["BLOCKS-3", 3.0, 4, 5.0], ["BLOCKS-5", 5.0, 3, 4.5], ["BLOCKS-6", 6.0, 2, 6.837]]
const LEAD := 0.8  ## how far short of an edge the rider takes off

var _course: SliceBlocks
var _player: Player


func before_each() -> void:
	_course = load("res://scenes/slice_blocks.tscn").instantiate() as SliceBlocks
	add_child_autofree(_course)
	_player = _course.get_node("Player") as Player
	await wait_physics_frames(2)


func after_each() -> void:
	for action in [&"move_forward", &"jump", &"activate"]:
		Input.action_release(action)


func _pick(label: String) -> void:
	for i in SPACINGS.size():
		if (_course.get_node("HUD/StationLabel") as Label).text == label:
			return
		var key := InputEventKey.new()
		key.physical_keycode = KEY_B
		key.pressed = true
		_course._unhandled_input(key)


func _progress() -> float:
	return -_player.global_position.z


## Stands the rider on the Handoff and clicks the Target by looking up at it.
func _enter_and_click() -> void:
	_player.teleport(Vector3(0.0, 0.05, -ENTRY), Vector3.FORWARD)
	_course.reseed_progress(ENTRY)
	await wait_physics_frames(10)
	var camera := _player.get_node("Head/Camera") as Camera3D
	var to := _course.current_gate().global_position + _course.current_gate().target_offset \
		- camera.global_position
	var look := InputEventMouseMotion.new()
	look.relative = Vector2(0.0, -atan2(to.y, -to.z) / Player.MOUSE_SENS)
	_player._unhandled_input(look)
	await wait_physics_frames(2)
	Input.action_press(&"activate")
	await wait_physics_frames(1)
	Input.action_release(&"activate")
	await wait_physics_frames(int(GateLogic.ANIM_DURATION * 120) + 5)
	assert_eq(_course.current_gate().logic.state, GateLogic.State.OPEN, "the click opened it")


## Rides W from the Handoff, one jump per platform, each timed to come down on the middle of the
## next one at the speed held then (never later than LEAD short of the edge); returns how far the
## rider got.
func _ride(spacing: Array) -> float:
	var gap: float = spacing[1]
	var count: int = spacing[2]
	var depth: float = spacing[3]
	var far := NEAR_LIP + count * depth + (count + 1) * gap
	var edges: Array[float] = [NEAR_LIP]
	var aims: Array[float] = []
	for i in count:
		edges.append(NEAR_LIP + (i + 1) * (gap + depth))
		aims.append(edges[i] + gap + depth / 2.0)
	aims.append(far + 3.0)
	_player.velocity = Vector3(0.0, 0.0, -SPEED)
	Input.action_press(&"move_forward")
	var next := 0
	for tick in 600:
		var takeoff := INF
		if next < edges.size():
			var reach := -_player.velocity.z * CourseLaw.AIRTIME
			takeoff = minf(aims[next] - reach, edges[next] - LEAD)
		if _progress() >= takeoff and _player.is_grounded():
			Input.action_press(&"jump")
			next += 1
		elif not _player.is_grounded():
			Input.action_release(&"jump")
		await get_tree().physics_frame
		if _player.frozen or (_progress() > far + 0.5 and _player.is_grounded()):
			break
	return _progress()


## One course per spacing: standing a rider back up the line would put them behind the void.
func _cross(spacing: Array) -> void:
	_pick(spacing[0])
	await _enter_and_click()
	var far: float = NEAR_LIP + spacing[2] * spacing[3] + (spacing[2] + 1) * spacing[1]
	var got := await _ride(spacing)
	assert_false(_player.frozen, "%s: fell at %.1f" % [spacing[0], got])
	assert_gt(got, far, spacing[0])
	assert_almost_eq(_player.global_position.y, 0.0, 0.1, spacing[0])


func test_blocks_3_is_crossed_jumping_from_block_to_block() -> void:
	await _cross(SPACINGS[0])


func test_blocks_5_is_crossed_jumping_from_block_to_block() -> void:
	await _cross(SPACINGS[1])


func test_blocks_6_is_crossed_jumping_from_block_to_block() -> void:
	await _cross(SPACINGS[2])


func test_a_miss_falls_back_to_marker_600_on_the_same_loop() -> void:
	await _enter_and_click()
	_player.velocity = Vector3(0.0, 0.0, -SPEED)
	Input.action_press(&"move_forward")
	await wait_until(func() -> bool: return _player.frozen, 4.0)
	assert_true(_player.frozen, "walked off the lip and fell")
	Input.action_release(&"move_forward")
	await wait_until(func() -> bool: return not _player.frozen, 2.0)
	assert_almost_eq(_progress(), 600.0, 0.5)
	assert_eq(_course.loop_logic.loop_count, 0)
	assert_eq(_course.current_gate().logic.state, GateLogic.State.SHUT)


func test_a_lap_counts_once_and_leaves_the_gate_shut() -> void:
	await _enter_and_click()
	var at := _course.door_progress - 5.0
	_player.teleport(Vector3(0.0, 0.05, -at), Vector3.FORWARD)
	# Not a reseed, which would shut the gate here and now: the door has to do that itself.
	_course._line_track().reseed(at)
	_player.velocity = Vector3(0.0, 0.0, -11.0)
	Input.action_press(&"move_forward")
	assert_eq(_course.current_gate().logic.state, GateLogic.State.OPEN, "open before the door")
	await wait_until(func() -> bool: return _course.loop_logic.loop_count > 0, 4.0)
	Input.action_release(&"move_forward")
	await wait_seconds(1.0)
	assert_eq(_course.loop_logic.loop_count, 1)
	assert_eq(_course.current_gate().logic.state, GateLogic.State.SHUT)
