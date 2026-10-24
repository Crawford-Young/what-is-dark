extends GutTest


func test_player_scene_instantiates_and_readies() -> void:
	var player: Player = load("res://scenes/player.tscn").instantiate()
	add_child_autofree(player)
	assert_not_null(player)
	assert_false(player.frozen)
	assert_true(player.camera_forward().is_normalized())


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
