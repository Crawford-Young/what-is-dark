extends GutTest
## The ride report against rides on the real kitchen (issue #26): scripted input, the real recorder,
## and what happened taken from the live scene (its signals, its colliders, the player's own rays),
## never from the recording. The clock runs `FASTER` than life, with the game's own 1/120 s ticks.

const WAIT_TICKS := 3600
const FASTER := 8
const TICKS := 120  ## a second, the game's own
const KEYS: Array[StringName] = [&"move_forward", &"move_left", &"jump"]

var _course: Course
var _player: Player
var _watch: Watch


## Records each tick after the game has moved, as `RideSession` does, and notes the truth.
class Watch:
	extends Node
	var course: Course
	var player: Player
	var recorder: RideRecorder
	var caught := 0
	var held := 0  ## times the course took hold of the rider: falls and catches
	var stood_on: Array[String] = []  ## every collider landed on, by a ray straight down
	var last_on := ""  ## the collider under the rider's feet when there last was one
	var door_ticks := 0  ## in the air over the gap with a cupboard door at the right hand
	var _was_frozen := false
	var _was_down := false

	func _init() -> void:
		process_physics_priority = 1000

	func _physics_process(_delta: float) -> void:
		if recorder == null:
			return
		recorder.record(course)
		if player.frozen and not _was_frozen:
			held += 1
		_was_frozen = player.frozen
		var down := player.is_on_floor() and not player.frozen
		if down and not _was_down:
			stood_on.append(_below())
		_was_down = down
		if down and _below() != "":
			last_on = _below()
		var ray := player.get_node("RayWallRight") as RayCast3D
		var over_the_gap := player.global_position.z < -150.0 and player.global_position.z > -226.0
		if not down and over_the_gap and ray.is_colliding() and _is_door(ray.get_collider()):
			door_ticks += 1

	static func _is_door(body: Node) -> bool:
		return body.name.begins_with("Doors")

	func _below() -> String:
		var from := player.global_position + Vector3.UP * 0.5
		var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 1.0)
		query.exclude = [player.get_rid()]
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		if hit:
			return (hit["collider"] as Node).name
		# On an edge the middle is past the floor: what would stop the whole capsule.
		var stop := player.move_and_collide(Vector3.DOWN * 0.1, true)
		return (stop.get_collider() as Node).name if stop else ""


func before_each() -> void:
	_open(Kitchen.SCENE_PATH)


## The place the next ride is on; one at a time, since two would share the same space.
func _open(scene: String) -> void:
	if _course and _course.scene_file_path == scene:
		return
	after_all()
	_course = (load(scene) as PackedScene).instantiate() as Course
	add_child(_course)
	_player = _course.get_node("Player") as Player
	_watch = Watch.new()
	_watch.course = _course
	_watch.player = _player
	add_child(_watch)
	_course.player_caught.connect(func() -> void: _watch.caught += 1)


func after_all() -> void:
	if _course:
		_watch.free()
		_course.free()


## `faster` times life: more ticks a second, each still 1/120 s of the game. Few ticks to a drawn
## frame, so that a busy machine slows the ride down and doesn't stretch the fades, which run by frame.
func _run_at(faster: int) -> void:
	Engine.time_scale = faster
	Engine.physics_ticks_per_second = TICKS * faster
	Engine.max_physics_steps_per_frame = maxi(8, 2 * faster)


func after_each() -> void:
	_run_at(1)
	for key in KEYS:
		Input.action_release(key)
	if _watch.recorder:
		_watch.recorder.close()
		DirAccess.remove_absolute(_watch.recorder.path)
	_watch.recorder = null


## Puts the rider down with a run already in them, the dark `dark` metres behind, and starts
## recording.
func _start(at: Vector3, facing: Vector3, velocity: Vector3, dark := 60.0, loop := 0) -> void:
	if _course.loop_logic.loop_count != loop:
		_course.loop_logic.loop_count = loop
		_course.apply_erosion()
	_player.teleport(at, facing)
	_player.velocity = velocity
	_course.reseed_progress(_course._line_track().nearest(at))
	_course.void_logic.progress = _course.player_progress() - dark
	_watch.caught = 0
	_watch.held = 0
	_watch.door_ticks = 0
	_watch.stood_on.clear()
	_watch.last_on = ""
	_watch.recorder = RideRecorder.new()
	# Recordings are named by the second, in a folder that every checkout's tests and programs share.
	_watch.recorder.open("live-test-%d" % OS.get_process_id())
	_run_at(FASTER)


func _until(done: Callable) -> void:
	for i in WAIT_TICKS:
		if done.call():
			return
		await get_tree().physics_frame
	fail_test("the ride never got there")


func _trail(id := "kitchen") -> RideTrail:
	_run_at(1)
	_watch.recorder._file.flush()
	var text := FileAccess.get_file_as_string(_watch.recorder.path)
	var table := RideTable.parse(text)
	assert_eq(table.problems.size(), 0, "a clean recording: %s" % [table.problems])
	return RideTrail.new(table, RidePlace.for_ride(id))


func _on(box: String) -> bool:
	return box in _watch.stood_on


func test_the_gap_crossed_on_the_wall_and_without_it() -> void:
	Input.action_press(&"move_forward")
	_start(Vector3(19.5, 0.5, -146), Vector3.FORWARD, Vector3(0.5, 9, -36))
	await _until(func() -> bool: return _on("FloorB_0"))
	assert_gt(_watch.door_ticks, 30, "the ride did use the wall")
	var tries := RideKitchen.tries(_trail())
	assert_eq(tries.map(func(t: Dictionary) -> String: return t["how"]), [RideKitchen.BY_WALL])
	assert_almost_eq(float(tries[0]["wall"]), _watch.door_ticks / 120.0, 0.15)
	after_each()

	_start(Vector3(0, 0.5, -148), Vector3.FORWARD, Vector3(0, 12, -100))
	await _until(func() -> bool: return _on("FloorB_0"))
	assert_eq(_watch.door_ticks, 0)
	tries = RideKitchen.tries(_trail())
	assert_eq(tries.map(func(t: Dictionary) -> String: return t["how"]), [RideKitchen.NO_WALL])
	assert_almost_eq(float(tries[0]["speed"]), 100.0, 0.5)


func test_a_fall_into_the_gap() -> void:
	_start(Vector3(0, 0.5, -148), Vector3.FORWARD, Vector3(0, 5, -20))
	await _until(func() -> bool: return _watch.held > 0)
	var from := Engine.get_physics_frames()
	Input.action_press(&"move_forward")
	await _until(func() -> bool: return not _player.frozen and _player.velocity.z < -2.0)
	var waited := (Engine.get_physics_frames() - from) / 120.0
	await wait_physics_frames(5)
	assert_eq([_watch.held, _watch.caught], [1, 0], "held by a fall, not the dark")
	var trail := _trail()
	assert_eq(RideKitchen.tries(trail)[0]["how"], RideTrail.FALL)
	assert_eq(trail.resets.size(), 1)
	assert_almost_eq(trail.seconds_to_moving(trail.resets[0]), waited, 0.05)


## L, then standing still at the start until the dark arrives: caught on the marker it sends the
## rider back to, so nothing in the recording jumps.
func test_l_and_then_a_catch_at_the_start() -> void:
	_start(Vector3(0, 0.5, -30), Vector3.FORWARD, Vector3.ZERO)
	(_course.get_node("SwallowDirector") as SwallowDirector).begin_loop(_course, _player)
	await _until(func() -> bool: return _course.loop_logic.loop_count == 1)
	_course.void_logic.progress = -3.0
	await _until(func() -> bool: return _watch.held > 0)
	await _until(func() -> bool: return not _player.frozen)
	assert_eq([_watch.held, _watch.caught], [1, 1])
	var trail := _trail()
	var kinds := trail.resets.map(func(r: Dictionary) -> String: return r["kind"])
	assert_eq(kinds, [RideTrail.SKIP, RideTrail.CATCH])
	assert_eq(RideLaps.laps(trail).size(), 2)


func test_circling_on_the_rug() -> void:
	var turn := InputEventMouseMotion.new()
	turn.relative = Vector2(-TAU / Player.MOUSE_SENS / 360.0, 0)  # a turn to the left in 3 s
	Input.action_press(&"jump")
	Input.action_press(&"move_left")
	_start(Vector3(4, 0.5, -112), Vector3.FORWARD, Vector3(0, 0, -11))
	for i in 480:
		_player._unhandled_input(turn)
		await get_tree().physics_frame
	assert_eq(_watch.held, 0, "they stayed on the rug")
	var circling := RideKitchen.circling(_trail())
	assert_almost_eq(float(circling["turns"]), 4.0 / 3.0, 0.1)
	assert_almost_eq(float(circling["seconds"]), 4.0, 0.55)
	assert_almost_eq(float(circling["speed"]), Vector2(_player.velocity.x, _player.velocity.z).length(), 1.0)


func test_hops_up_the_stairs() -> void:
	Input.action_press(&"jump")
	Input.action_press(&"move_forward")
	_start(Vector3(-107, -3.5, -300), Vector3.LEFT, Vector3(-10, 0, 0))
	await _until(func() -> bool: return _watch.stood_on.size() >= 6)
	var steps: Array[int] = []
	for box in _watch.stood_on:
		if box.begins_with("StairA_"):
			steps.append(int(box.get_slice("_", 1)) + 1)
	var climb := RideKitchen.climbs(_trail())[0]
	assert_eq([climb["first"], climb["highest"]], [steps[0], steps.max()])
	var most := 1
	var run := 1
	for i in range(1, steps.size()):
		run = run + 1 if steps[i] == steps[i - 1] + 1 else 1
		most = maxi(most, run)
	assert_eq(climb["in_a_row"], most, "landed on %s" % [steps])
	assert_eq(climb["how"], RideLaps.UNFINISHED)


func test_a_lap_through_the_door() -> void:
	var at := _course.door_progress - 6.0
	var from := _course._path.to_global(_course._path.curve.sample_baked(at)) + Vector3.UP * 0.3
	var loop := _course.loop_logic.loop_count
	_start(from, _course.course_direction_at(at), _course.course_direction_at(at) * 11.0)
	Input.action_press(&"move_forward")
	await _until(func() -> bool: return _course.loop_logic.loop_count == loop + 1)
	await wait_physics_frames(5)
	assert_eq(_watch.held, 0)
	var trail := _trail()
	assert_eq(trail.resets.map(func(r: Dictionary) -> String: return r["kind"]), [RideTrail.DOOR])


func _press(keys: Array[StringName]) -> void:
	for key in KEYS:
		if key in keys:
			Input.action_press(key)
		else:
			Input.action_release(key)


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame


## Until the course has let the rider go again after taking hold of them.
func _until_reset() -> void:
	await _until(func() -> bool: return _watch.held > 0)
	await _until(func() -> bool: return not _player.frozen)
	await _ticks(5)


func _press_l() -> void:
	(_course.get_node("SwallowDirector") as SwallowDirector).begin_loop(_course, _player)


## L, and on until its flash is over: a second one before that does nothing.
func _l_and_over() -> void:
	_press_l()
	await _until_flash_over()


func _until_flash_over() -> void:
	var director := _course.get_node("SwallowDirector") as SwallowDirector
	await _until(func() -> bool: return director._loop_active)
	await _until(func() -> bool: return not director._loop_active)
	await _ticks(5)


func _kinds(trail: RideTrail) -> Array:
	return trail.resets.map(func(r: Dictionary) -> String: return r["kind"])


func _hows(found: Array[Dictionary]) -> Array:
	return found.map(func(one: Dictionary) -> String: return one["how"])


## The report's line on its only reset names the box the live scene says the rider was last on.
func _assert_last_on(trail: RideTrail, stood: String) -> void:
	var said := "\n".join(RideLaps._reset_lines(trail))
	assert_string_contains(said, stood)


## Hops up the last steps of the second stair and stops hopping on the top one.
func _up_the_second_stair(dark := 60.0) -> void:
	_press([&"move_forward", &"jump"])
	_start(Vector3(-277, 63.3, -409), Vector3.FORWARD, Vector3(0, 0, -11), dark)
	await _until(func() -> bool: return _on("StairB_14"))
	_press([&"move_forward"])


func test_up_the_second_stair_and_on_to_the_door() -> void:
	await _up_the_second_stair()
	await _until(func() -> bool: return _course.loop_logic.loop_count == 1)
	await _ticks(5)
	assert_eq(_watch.held, 0)
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.DOOR])
	assert_eq(_hows(RideKitchen.climbs(trail)), [RideKitchen.CLIMBED])


func test_over_the_second_stair_and_off_the_table_s_side() -> void:
	await _up_the_second_stair(300.0)
	await _until(func() -> bool: return _watch.last_on == "Table_0")
	_player._yaw -= PI / 2.0
	await _until_reset()
	assert_eq([_watch.held, _watch.caught, _watch.last_on], [1, 0, "Table_0"])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.FALL])
	_assert_last_on(trail, "Table_0")
	assert_eq(_hows(RideKitchen.climbs(trail)), [RideKitchen.CLIMBED], "the fall came after the stair")


func test_up_the_first_stair_and_caught_on_the_chair() -> void:
	_press([&"move_forward", &"jump"])
	_start(Vector3(-226, 33.2, -300), Vector3.LEFT, Vector3(-11, 0, 0))
	await _until(func() -> bool: return _on("StairA_21"))
	_press([&"move_forward"])
	await _until(func() -> bool: return _watch.last_on == "ChairSeat_0")
	_press([])
	_course.void_logic.progress = _course.player_progress() - 5.0
	await _until_reset()
	assert_eq([_watch.held, _watch.caught, _watch.last_on], [1, 1, "ChairSeat_0"])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.CATCH])
	_assert_last_on(trail, "ChairSeat_0")
	assert_eq(_hows(RideKitchen.climbs(trail)), [RideKitchen.CLIMBED])


func test_down_the_first_stair_is_no_climb() -> void:
	_press([&"move_forward"])
	_start(Vector3(-250, 41.1, -300), Vector3.RIGHT, Vector3(8, 0, 0), 300.0)
	await _until(func() -> bool: return _watch.last_on == "StairA_17")
	assert_eq(_watch.held, 0)
	assert_eq(RideKitchen.climbs(_trail()), [] as Array[Dictionary])


func test_from_the_spawn_into_the_first_crack() -> void:
	_press([&"move_forward"])
	_start(_course.respawn_position(0), Vector3.FORWARD, Vector3.ZERO, 200.0)
	await _until_reset()
	assert_eq([_watch.held, _watch.caught, _watch.last_on], [1, 0, "Rug1_0"])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.FALL])
	_assert_last_on(trail, "Rug1_0")
	assert_eq(RideKitchen.tries(trail), [] as Array[Dictionary])


## Standing on the edge, the rider's middle is already past it: still no try at the gap.
func test_waiting_at_the_lip_for_the_dark() -> void:
	_start(Vector3(0, 0.1, -150.2), Vector3.FORWARD, Vector3.ZERO, 5.0, 1)
	await _until_reset()
	assert_eq([_watch.held, _watch.caught, _watch.last_on], [1, 1, "RugEnd_1"])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.CATCH])
	_assert_last_on(trail, "RugEnd_1")
	assert_eq(RideKitchen.tries(trail), [] as Array[Dictionary])


func test_l_at_the_lip() -> void:
	_start(Vector3(0, 0.1, -150.2), Vector3.FORWARD, Vector3.ZERO, 60.0, 1)
	await _ticks(60)
	await _l_and_over()
	assert_eq([_watch.held, _course.loop_logic.loop_count], [0, 2])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.SKIP])
	assert_eq(RideKitchen.tries(trail), [] as Array[Dictionary])


func test_l_in_the_air_over_the_gap_ends_that_try() -> void:
	_start(Vector3(0, 0.5, -148), Vector3.FORWARD, Vector3(0, 12, -60))
	await _until(func() -> bool: return _player.global_position.z < -165.0)
	await _l_and_over()
	assert_eq([_watch.held, _course.loop_logic.loop_count], [0, 1])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.SKIP])
	assert_eq(_hows(RideKitchen.tries(trail)), [RideTrail.SKIP])


func test_across_the_gap_then_back_into_it() -> void:
	_start(Vector3(0, 0.5, -148), Vector3.FORWARD, Vector3(0, 12, -100))
	await _until(func() -> bool: return _on("FloorB_0"))
	_player._yaw += PI
	_player.velocity = Vector3(0, 0, 11)
	_press([&"move_forward"])
	await _until_reset()
	assert_eq([_watch.held, _watch.caught, _watch.last_on], [1, 0, "FloorB_0"])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.FALL])
	_assert_last_on(trail, "FloorB_0")
	assert_eq(_hows(RideKitchen.tries(trail)), [RideKitchen.NO_WALL], "one try, and it got across")


func test_caught_in_the_air_over_the_gap() -> void:
	_start(Vector3(0, 0.5, -148), Vector3.FORWARD, Vector3(0, 12, -60))
	await _until(func() -> bool: return _player.global_position.z < -165.0)
	_course.void_logic.progress = _course.player_progress() + 5.0
	await _until_reset()
	assert_eq([_watch.held, _watch.caught], [1, 1])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.CATCH])
	assert_eq(_hows(RideKitchen.tries(trail)), [RideTrail.CATCH])


func _start_before_the_door() -> void:
	var at := _course.door_progress - 4.0
	var along := _course.course_direction_at(at)
	var from := _course._path.to_global(_course._path.curve.sample_baked(at)) + Vector3.UP * 0.3
	_start(from, along, along * 11.0)
	_press([&"move_forward"])


func test_l_right_after_the_door() -> void:
	_start_before_the_door()
	await _until_flash_over()
	_press([])
	await _l_and_over()
	assert_eq([_watch.held, _course.loop_logic.loop_count], [0, 2])
	var trail := _trail()
	assert_eq(_kinds(trail), [RideTrail.DOOR, RideTrail.SKIP])
	assert_eq(RideLaps.laps(trail).size(), 3)


func test_a_fall_in_the_dressed_kitchen() -> void:
	_open(KitchenLook.SCENE_PATH)
	_press([&"move_forward"])
	_start(_course.respawn_position(0), Vector3.FORWARD, Vector3.ZERO, 200.0)
	await _until_reset()
	assert_eq([_watch.held, _watch.caught], [1, 0])
	assert_ne(_watch.last_on, "")
	var trail := _trail("kitchen-dressed")
	assert_eq(_kinds(trail), [RideTrail.FALL])
	_assert_last_on(trail, _watch.last_on)


func test_the_first_course_through_its_door() -> void:
	_open(Slice.SCENE_PATH)
	_start_before_the_door()
	await _until_flash_over()
	assert_eq([_watch.held, _course.loop_logic.loop_count], [0, 1])
	var trail := _trail("first-course")
	assert_eq(_kinds(trail), [RideTrail.DOOR])
	assert_eq(RideLaps.laps(trail).size(), 2)
