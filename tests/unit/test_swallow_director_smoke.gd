extends GutTest


func test_slice_scene_instantiates_with_swallow_director() -> void:
	var slice: Slice = load("res://scenes/slice.tscn").instantiate()
	add_child_autofree(slice)
	await wait_physics_frames(2)
	assert_not_null(slice.get_node("SwallowDirector"))
	assert_true(slice.catch_armed)


## #26 resizes the void's sheet and fog per place; the slice keeps its 40 x 24 x 60 m sheet
## standing on the line and its 0.025 /m plateau fog.
func test_the_slice_keeps_its_sheet_and_fog() -> void:
	var slice: Slice = load("res://scenes/slice.tscn").instantiate()
	add_child_autofree(slice)
	await wait_physics_frames(2)
	var sheet := slice.get_node("VoidWall/Sheet") as MeshInstance3D
	assert_eq((sheet.mesh as BoxMesh).size, Vector3(40, 24, 60))
	assert_eq(sheet.position, Vector3(0, 12, 30))
	slice.loop_logic.loop_count = ErosionLogic.PLATEAU_LOOP
	slice.apply_erosion()
	var env := (slice.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_almost_eq(env.fog_density, 0.025, 0.0000001)
