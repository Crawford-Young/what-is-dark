extends GutTest


func test_lab_scene_instantiates_with_player_and_stations() -> void:
	var lab: Node3D = load("res://scenes/momentum_lab.tscn").instantiate()
	add_child_autofree(lab)
	assert_not_null(lab.get_node_or_null("Player"))
	assert_gt(lab.get_node("Geometry").get_child_count(), 10, "stations built in _ready")
	assert_not_null(lab.get_node_or_null("HUD/SpeedLabel"))


## #43: a station reset is not a takeoff. The lab's floor edge must not fire on the teleport
## itself, even when the restart carries a spawn velocity into the first ticks.
func test_station_reset_from_the_ground_records_no_takeoff() -> void:
	var lab: Node3D = load("res://scenes/momentum_lab.tscn").instantiate()
	add_child_autofree(lab)
	var player: MomentumPlayer = lab.get_node("Player")
	for i in 240:
		await wait_physics_frames(1)
		if player.is_on_floor():
			break
	assert_true(player.is_on_floor(), "player landed before the reset")
	# The lab reads the player one tick late (parent processes first): let it see the floor.
	await wait_physics_frames(1)
	assert_true(lab._was_on_floor, "precondition: the lab saw the floor before the reset")
	lab._reset_to_station()
	player.velocity = Vector3(0, 0, -18.0)
	await wait_physics_frames(3)
	assert_eq(lab._last_takeoff, 0.0, "the teleport recorded a takeoff at the carried speed")
