extends GutTest


func test_momentum_player_instantiates_and_readies() -> void:
	var player: MomentumPlayer = load("res://scenes/momentum_player.tscn").instantiate()
	add_child_autofree(player)
	assert_not_null(player)
	assert_eq(player.floor_snap_length, 0.0, "bhop must never floor-snap on landing frame")
	assert_eq(player.wall_min_slide_angle, 0.0, "surf ramps must slide at any wall angle")


func test_teleport_zeroes_velocity_and_faces_dir() -> void:
	var player: MomentumPlayer = load("res://scenes/momentum_player.tscn").instantiate()
	add_child_autofree(player)
	player.velocity = Vector3(5, 1, 5)
	player.teleport(Vector3(1, 2, 3), Vector3(0, 0, -1))
	assert_true(player.velocity.is_equal_approx(Vector3.ZERO))
	assert_almost_eq(player.rotation.y, 0.0, 0.0001)


# Issue #20/#40: is_on_floor() describes the last move_and_slide, so right after
# a teleport it still says "grounded" and the first tick used to apply ground
# friction to the spawn velocity (18 -> 17.4 m/s at 120 Hz). Ticks are stepped
# one at a time (physics process off, _physics_process called by hand) so
# "tick 1" is exactly one player tick, not the 2 wait_physics_frames(1) spans.
const SPAWN_SPEED := 18.0


func after_each() -> void:
	Input.action_release(&"jump")


func _floor() -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 1, 400)
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(0, -0.5, 0)
	return body


func _landed_player() -> MomentumPlayer:
	add_child_autofree(_floor())
	var player: MomentumPlayer = load("res://scenes/momentum_player.tscn").instantiate()
	add_child_autofree(player)
	player.global_position = Vector3(0, 1, 0)
	for i in 240:
		await wait_physics_frames(1)
		if player.is_on_floor():
			break
	assert_true(player.is_on_floor(), "precondition: the player landed")
	player.set_physics_process(false)
	return player


func _tick(player: MomentumPlayer) -> void:
	player._physics_process(1.0 / Engine.physics_ticks_per_second)


func _speed(player: MomentumPlayer) -> float:
	return Vector2(player.velocity.x, player.velocity.z).length()


func test_teleport_to_floor_rest_keeps_spawn_speed_on_tick_1_then_friction_on_tick_2() -> void:
	var player := await _landed_player()
	var rest := player.global_position
	player.teleport(rest, Vector3(0, 0, -1))
	player.velocity = Vector3(0, 0, -SPAWN_SPEED)
	_tick(player)
	assert_almost_eq(_speed(player), SPAWN_SPEED, 0.0001, "no ground friction on tick 1")
	_tick(player)
	assert_lt(_speed(player), SPAWN_SPEED - 0.1, "friction resumes on tick 2")


func test_teleport_airborne_with_jump_held_does_not_jump_on_tick_1() -> void:
	var player := await _landed_player()
	Input.action_press(&"jump")
	player.teleport(Vector3(0, 3, 0), Vector3(0, 0, -1))
	_tick(player)
	assert_lte(player.velocity.y, 0.0, "no mid-air jump (JUMP_SPEED=%s)" % SourceMove.JUMP_SPEED)


## #43: is_grounded() is the floor state outsiders read; it honours the post-teleport stale flag
## until the next real tick refreshes it.
func test_is_grounded_is_false_until_the_first_tick_after_a_teleport() -> void:
	var player := await _landed_player()
	assert_true(player.is_grounded(), "landed body is grounded")
	player.teleport(player.global_position, Vector3(0, 0, -1))
	assert_true(player.is_on_floor(), "raw flag still reports the pre-teleport floor")
	assert_false(player.is_grounded(), "stale floor state is not grounded")
	_tick(player)
	assert_true(player.is_grounded(), "a real tick at floor rest refreshes it")
