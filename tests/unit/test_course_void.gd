extends GutTest
## `Course` drives the pace-leash void for EVERY course, so each wiring case runs on the slice and
## on a zone (the kitchen). `Course._physics_process` is ticked by hand: nothing awaits in between,
## so the player's own physics never moves the rider and each progress step is exactly the test's.
##
## This guards the MEANING of the `advance()` call, not its argument count: GDScript 4 narrows
## float -> int silently, so a mis-ordered call compiles, runs and freezes the void with every other
## gate green (#13).

const DT := 1.0 / 120.0
const COURSES: Array[String] = [Slice.SCENE_PATH, Kitchen.SCENE_PATH]


func _course(scene_path: String) -> Course:
	var course := load(scene_path).instantiate() as Course
	add_child_autofree(course)
	await wait_physics_frames(2)  # @onready nodes resolved, the spawn teleport done
	return course


func _director(course: Course) -> SwallowDirector:
	return course.get_node("SwallowDirector") as SwallowDirector


func _player(course: Course) -> Player:
	return course.get_node("Player") as Player


## Puts the rider on the line at `offset`, facing along the course: the void is at their back.
func _place(course: Course, offset: float) -> void:
	var path := course.get_node("CoursePath") as Path3D
	_player(course).teleport(
		path.to_global(path.curve.sample_baked(offset)), course.course_direction_at(offset)
	)


## Rides `ticks` at `speed` from `offset`; returns the final player-to-void gap. The jump to `offset`
## reseeds the progress window, as every teleport in the game does (`Course.reseed_progress`).
func _ride(course: Course, offset: float, speed: float, ticks: int) -> float:
	course.reseed_progress(offset)
	for i in range(ticks):
		_place(course, offset + speed * DT * i)
		course._physics_process(DT)
	return course.player_progress() - course.void_logic.progress


## Void motion over 1 s with the rider parked 5 m in. Parked inside loop 0's opening stretch, only a
## loop count that reaches `advance()` can move the void. 1 s stays ~1.7 s short of a catch.
func _parked_motion(scene_path: String, loop: int) -> float:
	var course: Course = await _course(scene_path)
	course.loop_logic.loop_count = loop
	_place(course, 5.0)
	course._physics_process(DT)  # settles the rate sample: the placing itself is a 5 m jump
	var before := course.void_logic.progress
	for i in range(120):
		course._physics_process(DT)
	return course.void_logic.progress - before


func test_the_void_closes_on_a_parked_rider_on_every_course() -> void:
	for scene_path in COURSES:
		assert_almost_eq(
			await _parked_motion(scene_path, 1), VoidLogic.CATCH_RATE, 0.001,
			"%s: loop 1, the stall catch" % scene_path
		)
		assert_eq(
			await _parked_motion(scene_path, 0), 0.0,
			"%s: negative control, loop 0 holds inside the opening stretch" % scene_path
		)


## Posture reaches the void from the live rider: the glance key, and where the camera looks. Parked
## on loop 1 for 1 s, each posture closes at its own share of the stall catch.
func test_the_void_slows_for_a_rider_who_looks_back() -> void:
	for scene_path in COURSES:
		for posture in [Posture.AWAY, Posture.GLANCING, Posture.FACING]:
			var course: Course = await _course(scene_path)
			course.loop_logic.loop_count = 1
			_place(course, 5.0)
			var player := _player(course)
			player.glancing = posture == Posture.GLANCING
			if posture == Posture.FACING:
				player.teleport(player.global_position, -course.course_direction_at(5.0))
			course._physics_process(DT)  # settles the rate sample
			var before := course.void_logic.progress
			for i in range(120):
				course._physics_process(DT)
			assert_almost_eq(
				course.void_logic.progress - before,
				VoidLogic.CATCH_RATE * VoidLogic.CATCH_MULT[posture], 0.001,
				"%s: posture %d" % [scene_path, posture]
			)


## The exact loop count, not just "not loop 0": at each loop's own trail target the leash is in
## balance and holds the gap, so any other loop's target would drift it by metres within 2 s.
func test_the_void_paces_a_moving_rider_at_the_loops_own_trail_target() -> void:
	for scene_path in COURSES:
		for loop in [1, 3, ErosionLogic.PLATEAU_LOOP]:
			var course: Course = await _course(scene_path)
			course.loop_logic.loop_count = loop
			var target := VoidLogic.trail_target(loop)
			course.void_logic.progress = 5.0 - target
			assert_almost_eq(
				_ride(course, 5.0, 10.0, 240), target, 0.5, "%s: loop %d" % [scene_path, loop]
			)


## A respawn moves the rider tens to hundreds of metres in one tick. Read as pace, that jump would
## drive the leash branch at 0 or PACE_CAP; the first tick after each reset must be one stall tick.
func test_a_respawn_is_never_read_as_rider_pace() -> void:
	for scene_path in COURSES:
		var course: Course = await _course(scene_path)
		var player := _player(course)
		var director := _director(course)
		var last_marker: float = course.marker_progresses[-1]
		var resets := {
			"fall": func() -> float:
				director._fall_respawn(course, player)
				return last_marker - SwallowDirector.FALL_VOID_GAP,
			"swallow": func() -> float:
				director._respawn(course, player)
				return course.marker_progresses[-2] - VoidLogic.RESET_GAP,
			"loop": func() -> float:
				director._loop_respawn(course, player)
				return course.void_start,
		}
		course.loop_logic.loop_count = 2
		for reset in resets:
			# 2 s at 10 m/s past the last marker with the void close behind, past the fall cap.
			course.void_logic.progress = last_marker - 1.0
			_ride(course, last_marker + 2.0, 10.0, 240)
			var expected: float = (resets[reset] as Callable).call()
			var label := "%s after a %s reset" % [scene_path, reset]
			assert_almost_eq(course.void_logic.progress, expected, 0.001, "%s: opening gap" % label)
			course._physics_process(DT)
			assert_almost_eq(
				course.void_logic.progress - expected, VoidLogic.CATCH_RATE * DT, 0.0001,
				"%s: first tick" % label
			)
		assert_eq(course.loop_logic.loop_count, 3, "%s: the loop reset advanced the loop" % scene_path)


## Crossing the door ends the lap: a fall or a catch in the flash that follows takes nothing back.
func test_a_lap_counts_though_the_rider_falls_or_is_caught_in_the_flash() -> void:
	for trouble: String in ["fall", "catch"]:
		var course: Course = await _course(Slice.SCENE_PATH)
		_place(course, course.door_progress + 1.0)
		course.reseed_progress(course.door_progress + 1.0)
		await wait_physics_frames(2)
		if trouble == "fall":
			_player(course).global_position.y = course.fall_y - 1.0
		else:
			course.void_logic.progress = course.player_progress() + 1.0
		await wait_seconds(SwallowDirector.LOOP_FLASH_OUT + 0.1)
		assert_eq(course.loop_logic.loop_count, 1, trouble)
		assert_false(_player(course).frozen, trouble)
		assert_true(course.catch_armed, trouble)
		assert_lt(course.player_progress(), 20.0, trouble)
