extends GutTest
## `MeshSplit` (issue #24): Godot projects an area lamp's shadow vertex by vertex onto a paraboloid,
## so a face that looks wide from the lamp casts a wrong shadow until it is cut into smaller ones.

const LAMP := Vector3(0, 0, 0)


## A 20 x 40 m wall of two triangles, 4 m in front of the lamp, UV 0..1 across it.
func _wall(z := -4.0) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[Vector3(-10, -20, z), Vector3(10, -20, z), Vector3(10, 20, z), Vector3(-10, 20, z)]
	)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(
		[Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK]
	)
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(
		[Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	return arrays


func _split(arrays: Array, place := Transform3D.IDENTITY) -> Array:
	return MeshSplit.split(arrays, place, [LAMP] as Array[Vector3])


## The widest any edge looks from the lamp: its length over its distance.
func _widest(arrays: Array, place := Transform3D.IDENTITY) -> float:
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var widest := 0.0
	for i in range(0, index.size(), 3):
		for k in 3:
			var a := place * at[index[i + k]]
			var b := place * at[index[i + (k + 1) % 3]]
			var near := Geometry3D.get_closest_point_to_segment(LAMP, a, b).distance_to(LAMP)
			widest = maxf(widest, a.distance_to(b) / maxf(near, MeshSplit.NEAREST))
	return widest


func test_a_wide_wall_is_cut_until_no_edge_looks_wide_from_the_lamp() -> void:
	assert_gt(_widest(_wall()), MeshSplit.WIDEST)
	var cut := _split(_wall())
	assert_lte(_widest(cut), MeshSplit.WIDEST)
	assert_gt(cut[Mesh.ARRAY_INDEX].size(), 100)


func test_the_cut_wall_is_the_same_wall() -> void:
	var cut := _split(_wall())
	var at: PackedVector3Array = cut[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = cut[Mesh.ARRAY_INDEX]
	var area := 0.0
	for i in range(0, index.size(), 3):
		var across := (at[index[i + 1]] - at[index[i]]).cross(at[index[i + 2]] - at[index[i]])
		assert_gt(across.z, 0.0, "every piece faces as the wall did")
		area += across.length() / 2.0
	assert_almost_eq(area, 800.0, 0.01, "20 x 40 m, no gap and no overlap")
	for i in at.size():
		assert_almost_eq(at[i].z, -4.0, 1e-5)
		assert_eq(cut[Mesh.ARRAY_NORMAL][i], Vector3.BACK)
		var uv := Vector2((at[i].x + 10.0) / 20.0, (at[i].y + 20.0) / 40.0)
		assert_almost_eq(cut[Mesh.ARRAY_TEX_UV][i], uv, Vector2.ONE * 1e-5)


## A crack would let light through the wall. Whatever cuts an edge must cut it alike on both sides.
func test_two_faces_that_share_an_edge_are_cut_at_the_same_points() -> void:
	var cut := _split(_wall())
	var used := {}
	var at: PackedVector3Array = cut[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = cut[Mesh.ARRAY_INDEX]
	for i in range(0, index.size(), 3):
		for k in 3:
			var pair := [at[index[i + k]], at[index[i + (k + 1) % 3]]]
			pair.sort()
			used[pair] = used.get(pair, 0) + 1
	for pair: Array in used:
		var mid: Vector3 = (pair[0] + pair[1]) / 2.0
		var rim := is_equal_approx(absf(mid.x), 10.0) or is_equal_approx(absf(mid.y), 20.0)
		assert_eq(used[pair], 1 if rim else 2, "edge %s" % [pair])


func test_a_far_or_small_face_is_left_as_it_is() -> void:
	var far := _wall(-1000.0)
	assert_eq(_split(far), far)
	assert_eq(MeshSplit.split(_wall(), Transform3D.IDENTITY, [] as Array[Vector3]), _wall(), "no lamp")


## The mesh is measured where it stands, at the size it is drawn.
func test_the_object_transform_counts() -> void:
	var place := Transform3D(Basis.from_scale(Vector3.ONE * 0.1), Vector3(0, 0, -100))
	assert_eq(_split(_wall(), place), _wall(), "2 x 4 m at 100 m")
	var near := Transform3D(Basis.IDENTITY, Vector3(0, 0, -2))
	assert_lte(_widest(_split(_wall(), near), near), MeshSplit.WIDEST)


func test_a_face_the_lamp_touches_is_cut_to_a_finite_size() -> void:
	var cut := _split(_wall(0.0))
	assert_lte(_widest(cut), MeshSplit.WIDEST)
	assert_lt(cut[Mesh.ARRAY_INDEX].size(), 60000)


func test_a_mesh_without_an_index_is_cut_too() -> void:
	var arrays := _wall()
	arrays[Mesh.ARRAY_VERTEX] = arrays[Mesh.ARRAY_VERTEX].slice(0, 3)
	arrays[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL].slice(0, 3)
	arrays[Mesh.ARRAY_TEX_UV] = null
	arrays[Mesh.ARRAY_INDEX] = null
	assert_lte(_widest(_split(arrays)), MeshSplit.WIDEST)


## A redrawn box is cut by its own subdivisions: they last while erosion resizes it.
func test_a_box_is_cut_into_enough_steps_on_each_axis() -> void:
	var lamps: Array[Vector3] = [LAMP]
	var box := AABB(Vector3(-10, -2, -8), Vector3(20, 0.5, 4))
	var near := Vector3(0, -1.5, -4).length()
	var cuts := MeshSplit.box_cuts(box, lamps)
	for k in 3:
		assert_lte(box.size[k] / (cuts[k] + 1), MeshSplit.WIDEST * near / sqrt(2.0) + 1e-5, "axis %d" % k)
	assert_eq(cuts.y, 0, "half a metre is small enough")
	assert_eq(MeshSplit.box_cuts(box, [] as Array[Vector3]), Vector3i.ZERO)


## Halfway between two unit normals lies a shorter vector: shaded with, it would dim the cut wall.
func test_a_cut_normal_is_still_a_unit_vector() -> void:
	var arrays := _wall()
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(
		[Vector3.LEFT, Vector3.RIGHT, Vector3.BACK, Vector3.BACK]
	)
	arrays[Mesh.ARRAY_NORMAL][0] = Vector3(-1, 0, 1).normalized()
	arrays[Mesh.ARRAY_NORMAL][1] = Vector3(1, 0, 1).normalized()
	var normals: PackedVector3Array = _split(arrays)[Mesh.ARRAY_NORMAL]
	assert_gt(normals.size(), 4)
	for normal in normals:
		assert_almost_eq(normal.length(), 1.0, 1e-5)
