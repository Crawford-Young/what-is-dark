extends GutTest


func test_player_scene_instantiates_and_readies() -> void:
	var player: Player = load("res://scenes/player.tscn").instantiate()
	add_child_autofree(player)
	assert_not_null(player)
	assert_false(player.frozen)
	assert_true(player.camera_forward().is_normalized())


# Issue #20/#40: no stale floor state after teleport or shift_to. Ticks are
# stepped one at a time (physics process off, _physics_process called by hand)
# so "tick 1" is exactly one player tick, not the 2 that wait_physics_frames(1) spans.
const SPAWN_SPEED := 18.0
const SCENE := "res://scenes/player.tscn"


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


func _landed_player() -> Player:
	add_child_autofree(_floor())
	var player: Player = load(SCENE).instantiate()
	add_child_autofree(player)
	player.global_position = Vector3(0, 1, 0)
	for i in 240:
		await wait_physics_frames(1)
		if player.is_on_floor():
			break
	assert_true(player.is_on_floor(), "precondition: the player landed")
	player.set_physics_process(false)
	return player


func _tick(player: Player) -> void:
	player._physics_process(1.0 / Engine.physics_ticks_per_second)


func _speed(player: Player) -> float:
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


func test_shift_to_floor_rest_keeps_carried_speed_on_tick_1_then_friction_on_tick_2() -> void:
	var player := await _landed_player()
	var rest := player.global_position
	player.velocity = Vector3(0, 0, -SPAWN_SPEED)
	player.shift_to(rest)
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


func test_shift_to_airborne_with_jump_held_does_not_jump_on_tick_1() -> void:
	var player := await _landed_player()
	Input.action_press(&"jump")
	player.shift_to(Vector3(0, 3, 0))
	_tick(player)
	assert_lte(player.velocity.y, 0.0, "no mid-air jump (JUMP_SPEED=%s)" % SourceMove.JUMP_SPEED)


## is_grounded() is the floor state outsiders read (the obstacle lab's station advance, #43's
## rule); it honours the post-teleport stale flag until the next real tick refreshes it.
func test_is_grounded_is_false_until_the_first_tick_after_a_teleport() -> void:
	var player := await _landed_player()
	assert_true(player.is_grounded(), "landed body is grounded")
	player.teleport(player.global_position, Vector3(0, 0, -1))
	assert_true(player.is_on_floor(), "raw flag still reports the pre-teleport floor")
	assert_false(player.is_grounded(), "stale floor state is not grounded")
	_tick(player)
	assert_true(player.is_grounded(), "a real tick at floor rest refreshes it")


## A wall the rider's left ray reaches (face 0.5 m off, ray 0.7 m), optionally a no-ride lip.
func _wall_at(player: Player, x: float, no_ride: bool) -> StaticBody3D:
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.2, 4, 4)
	col.shape = shape
	body.add_child(col)
	body.position = Vector3(x, 1.2, 0)
	if no_ride:
		body.add_to_group(Player.NO_RIDE_GROUP)
	player.add_sibling(body)
	return body


func _frozen_player() -> Player:
	var player: Player = load("res://scenes/player.tscn").instantiate()
	add_child_autofree(player)
	player.frozen = true
	return player


func test_a_wall_in_ray_reach_gives_a_ride_normal() -> void:
	var player := _frozen_player()
	autofree(_wall_at(player, -0.6, false))
	await wait_physics_frames(2)
	assert_almost_eq(player._wall_normal(), Vector3(1, 0, 0), Vector3.ONE * 0.001)


## `no_ride` lips (#26): a chasm or barrier lip's side face never carries a wall ride.
func test_a_no_ride_lip_gives_no_ride_normal() -> void:
	var player := _frozen_player()
	autofree(_wall_at(player, -0.6, true))
	await wait_physics_frames(2)
	assert_eq(player._wall_normal(), Vector3.ZERO)


## A lip on the left does not hide a rideable wall on the right.
func test_a_no_ride_lip_on_the_left_leaves_the_right_wall_rideable() -> void:
	var player := _frozen_player()
	autofree(_wall_at(player, -0.6, true))
	autofree(_wall_at(player, 0.6, false))
	await wait_physics_frames(2)
	assert_almost_eq(player._wall_normal(), Vector3(-1, 0, 0), Vector3.ONE * 0.001)


func _click(button: MouseButton, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	return event


func test_escape_frees_the_cursor_and_a_left_click_takes_it_back() -> void:
	# The headless display server has no mouse, so the rule is checked as a function.
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	var free := Input.MOUSE_MODE_VISIBLE
	var held := Input.MOUSE_MODE_CAPTURED
	assert_eq(Player.mouse_mode_after(escape, held), free)
	assert_eq(Player.mouse_mode_after(_click(MOUSE_BUTTON_LEFT, true), free), held)
	assert_eq(Player.mouse_mode_after(_click(MOUSE_BUTTON_LEFT, false), free), free, "a release is no click")
	assert_eq(Player.mouse_mode_after(_click(MOUSE_BUTTON_RIGHT, true), free), free)
	assert_eq(Player.mouse_mode_after(_click(MOUSE_BUTTON_WHEEL_UP, true), free), free)
	assert_eq(Player.mouse_mode_after(InputEventMouseMotion.new(), free), free)
	assert_eq(Player.mouse_mode_after(InputEventMouseMotion.new(), held), held)
