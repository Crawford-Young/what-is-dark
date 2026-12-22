extends GutTest

const DT := 1.0 / 120.0


func test_lab_scene_instantiates_with_player_void_and_straight() -> void:
	var lab: Node3D = load("res://scenes/pursuit_lab.tscn").instantiate()
	add_child_autofree(lab)
	assert_eq(lab.name, "PursuitLab")
	assert_not_null(lab.get_node_or_null("Player"))
	assert_not_null(lab.get_node_or_null("VoidWall"))
	var path: Path3D = lab.get_node("LanePath")
	assert_almost_eq(path.curve.get_baked_length(), lab.STRAIGHT_LENGTH, 0.01)
	assert_eq(lab.STATIONS.size(), 2, "STRAIGHT + FEEDER")


func test_reset_starts_a_fresh_void_start_gap_behind_the_spawn() -> void:
	var lab: Node3D = load("res://scenes/pursuit_lab.tscn").instantiate()
	add_child_autofree(lab)
	assert_almost_eq(lab.player_progress() - lab.void_logic.progress, lab.START_GAP, 0.01)


## The sheet stands at the void's progress on the lane, facing the rider, from the first frame.
func test_the_sheet_stands_at_the_voids_progress() -> void:
	var lab: Node3D = load("res://scenes/pursuit_lab.tscn").instantiate()
	add_child_autofree(lab)
	var sheet := lab.get_node("VoidWall") as VoidWall
	for i in range(2):
		assert_almost_eq(
			sheet.global_position, Vector3(0.0, 0.0, -lab.void_logic.progress), Vector3.ONE * 0.001
		)
		assert_almost_eq(-sheet.global_basis.z, Vector3.FORWARD, Vector3.ONE * 0.001)
		lab._physics_process(DT)


## The lab's own advance() call site, guarded like the courses' (test_course_void.gd). The rider is
## parked inside loop 0's opening stretch, so only the selected loop reaching advance() can move the
## void: at loop 2 the stall branch moves it, and a dropped or hard-coded loop argument (loop 0)
## freezes it, exactly like the negative control.
func _lab_void_motion(loop: int) -> float:
	var lab: Node3D = load("res://scenes/pursuit_lab.tscn").instantiate()
	add_child_autofree(lab)
	await wait_physics_frames(2)
	lab.loop = loop
	(lab.get_node("Player") as Player).teleport(Vector3(0.0, 1.0, -100.0), Vector3.FORWARD)
	var before: float = lab.void_logic.progress
	for i in range(120):
		lab._physics_process(DT)
	return lab.void_logic.progress - before


func test_lab_void_wiring_moves() -> void:
	assert_gt(await _lab_void_motion(2), 0.0, "loop 2 reaches advance(): the void moves")
	assert_eq(await _lab_void_motion(0), 0.0, "negative control: loop 0 holds inside the opening stretch")
