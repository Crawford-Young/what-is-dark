extends GutTest
## Obstacle lab smoke + the screen contract, read off the BUILT colliders (not the
## ROWS table that built them): every row is a wall-to-wall, full-height screen whose
## only clear passages are its 2-3 declared openings (parent §5.3's lines floor).

const ROW_LABELS := ["PILLAR-1", "HURDLE-3", "ARCH-1", "PILLAR-2", "HURDLE-2", "ARCH-PILLAR"]
const EPS := 0.001


func _lab() -> Node3D:
	var lab: Node3D = load("res://scenes/obstacle_lab.tscn").instantiate()
	add_child_autofree(lab)
	return lab


func _capsule(lab: Node3D) -> CapsuleShape3D:
	return lab.get_node("Player/Collider").shape


## A box body's world extents as [x0, x1, y0, y1, z0, z1]. Screen boxes only ever turn
## about x (asserted), so this is an axis-aligned prism along x and its x/y extents are
## EXACTLY its cross-section seen down the lane -- a ridge or chamfer diamond projects to
## a rectangle -- which keeps the tiling check exact.
func _extents_of(body: Node3D) -> Array:
	var half: Vector3 = (body.get_node("Col").shape as BoxShape3D).size / 2.0
	var b: Basis = body.transform.basis
	assert_true(b.x.is_equal_approx(Vector3.RIGHT), "%s turns about more than x" % body.name)
	var p := body.position
	var e := Vector3.ZERO
	for axis in 3:
		e[axis] = absf(b.x[axis]) * half.x + absf(b.y[axis]) * half.y + absf(b.z[axis]) * half.z
	return [p.x - e.x, p.x + e.x, p.y - e.y, p.y + e.y, p.z - e.z, p.z + e.z]


## A body's x/y cross-section as [x0, x1, y0, y1].
func _section_of(body: Node3D) -> Array:
	return _extents_of(body).slice(0, 4)


func _opening_rects(openings: Array) -> Array:
	var rects := []
	for o in openings:
		rects.append([o["x0"], o["x1"], o["y0"], o["y1"]])
	return rects


## Errors where solid boxes and openings fail to tile [lo, hi] x [bottom, top] exactly.
## Every vertical strip between consecutive x breakpoints must be stacked bottom to top
## with no gap (a hidden passage) and no overlap (an opening a box fills). Solids may
## overlap each other (a ridge diamond sinks into its sill box), so a strip's solid spans
## are merged first; an opening may still not touch any of them.
func _tiling_errors(solids: Array, openings: Array, lo: float, hi: float, bottom: float, top: float) -> Array:
	var errors := []
	var xs := [lo, hi]
	for r in solids + openings:
		if r[0] < lo - EPS or r[1] > hi + EPS:
			errors.append("rect %s outside [%.2f, %.2f]" % [r, lo, hi])
		xs.append_array([clampf(r[0], lo, hi), clampf(r[1], lo, hi)])
	xs.sort()
	for i in xs.size() - 1:
		if xs[i + 1] - xs[i] < EPS:
			continue
		var mid: float = (xs[i] + xs[i + 1]) / 2.0
		var solid := []
		for r in solids:
			if r[0] < mid and mid < r[1]:
				solid.append([r[2], r[3]])
		var spans := _merged(solid)
		for r in openings:
			if r[0] < mid and mid < r[1]:
				spans.append([r[2], r[3]])
		spans.sort_custom(func(a, b): return a[0] < b[0])
		var cursor := bottom
		for s in spans:
			if absf(s[0] - cursor) > EPS:
				errors.append("x=%.2f: %s at y %.2f..%.2f" % [mid, "gap" if s[0] > cursor else "overlap", cursor, s[0]])
			cursor = maxf(cursor, s[1])
		if absf(cursor - top) > EPS:
			errors.append("x=%.2f: column ends at y %.2f, not %.2f" % [mid, cursor, top])
	return errors


## Union of [y0, y1] spans as sorted disjoint spans (touching spans join).
func _merged(spans: Array) -> Array:
	spans.sort_custom(func(a, b): return a[0] < b[0])
	var out := []
	for s in spans:
		if not out.is_empty() and s[0] <= out[-1][1] + EPS:
			out[-1][1] = maxf(out[-1][1], s[1])
		else:
			out.append([s[0], s[1]])
	return out


func _screen_bounds(lab: Node3D, c: Dictionary) -> Array:
	var half: float = lab.LANE_WIDTH / 2.0
	var bottom := 0.0
	if c["section"] == "hard_stop":
		half += lab.OVERHANG
		bottom = -lab.FLOOR_THICKNESS
	return [c["x"] - half, c["x"] + half, bottom, lab.WALL_HEIGHT]


func test_lab_scene_instantiates_with_player() -> void:
	var lab := _lab()
	assert_eq(lab.name, "ObstacleLab")
	assert_not_null(lab.get_node_or_null("Player"))


func test_both_sections_carry_every_row() -> void:
	var lab := _lab()
	for section in ["speed_cost", "hard_stop"]:
		var labels := []
		for c in lab.CLUSTERS:
			if c["section"] == section:
				labels.append(c["label"])
		assert_eq(labels, ROW_LABELS, section)


func test_obstacles_are_named_obs_and_carry_no_metadata() -> void:
	var lab := _lab()
	var named := 0
	for node in lab.get_node("Geometry").get_children():
		if (node.name as String).begins_with("Obs"):
			named += 1
	var listed := 0
	for c in lab.CLUSTERS:
		for body in c["bodies"]:
			listed += 1
			assert_true((body.name as String).begins_with("Obs"), body.name)
			assert_eq(body.get_meta_list().size(), 0, "%s carries metadata" % body.name)
	assert_eq(named, listed, "every Obs* body belongs to a row")
	assert_gt(listed, 0)


func test_tiling_check_catches_a_hidden_gap_and_a_filled_opening() -> void:
	var solids := [[-4.2, -1.0, 0.0, 12.0], [1.0, 4.2, 0.0, 12.0], [-1.0, 1.0, 0.0, 1.5]]
	var window := [[-1.0, 1.0, 1.5, 12.0]]
	assert_eq(_tiling_errors(solids, window, -4.2, 4.2, 0.0, 12.0), [])
	var gappy := [[-4.2, -1.0, 0.0, 12.0], [1.0, 4.2, 0.0, 12.0], [-1.0, 1.0, 0.0, 1.0]]
	assert_eq(_tiling_errors(gappy, window, -4.2, 4.2, 0.0, 12.0).size(), 1, "0.5 m slit under the window")
	var filled := solids + [[-1.0, 1.0, 1.5, 12.0]]
	assert_eq(_tiling_errors(filled, window, -4.2, 4.2, 0.0, 12.0).size(), 1, "box inside the window")
	assert_gt(_tiling_errors(solids, window, -4.2, 5.0, 0.0, 12.0).size(), 0, "screen short of the wall")
	var ridged := [[-4.2, -1.0, 0.0, 12.0], [1.0, 4.2, 0.0, 12.0], [-1.0, 1.0, 0.0, 1.2], [-1.0, 1.0, 0.9, 1.5]]
	assert_eq(_tiling_errors(ridged, window, -4.2, 4.2, 0.0, 12.0), [], "a ridge sunk into its sill")
	var proud := [[-4.2, -1.0, 0.0, 12.0], [1.0, 4.2, 0.0, 12.0], [-1.0, 1.0, 0.0, 1.2], [-1.0, 1.0, 0.9, 1.6]]
	assert_eq(_tiling_errors(proud, window, -4.2, 4.2, 0.0, 12.0).size(), 1, "a ridge poking into the window")


func test_each_screen_is_solid_wall_to_wall_and_full_height_except_its_openings() -> void:
	var lab := _lab()
	for c in lab.CLUSTERS:
		var solids := []
		for body in c["bodies"]:
			solids.append(_section_of(body))
		var b := _screen_bounds(lab, c)
		var errors := _tiling_errors(solids, _opening_rects(c["openings"]), b[0], b[1], b[2], b[3])
		assert_eq(errors, [], "%s %s" % [c["section"], c["label"]])


## Every box stays inside its row's SCREEN_DEPTH slab, and the slab is solid front to
## back somewhere (the plain pillar/sill/lintel boxes span it exactly).
func test_every_screen_box_sits_in_the_row_plane() -> void:
	var lab := _lab()
	var half: float = lab.SCREEN_DEPTH / 2.0
	for c in lab.CLUSTERS:
		var full := 0
		for body in c["bodies"]:
			var e := _extents_of(body)
			assert_true(e[4] >= c["z"] - half - EPS and e[5] <= c["z"] + half + EPS, "%s leaves the slab" % body.name)
			if absf(e[4] - (c["z"] - half)) < EPS and absf(e[5] - (c["z"] + half)) < EPS:
				full += 1
		assert_gt(full, 0, "%s %s" % [c["section"], c["label"]])


func test_every_row_has_two_or_three_openings_a_rider_fits() -> void:
	var lab := _lab()
	var height := _capsule(lab).height
	for c in lab.CLUSTERS:
		var where := "%s %s" % [c["section"], c["label"]]
		assert_between(c["openings"].size(), 2, 3, where)
		for o in c["openings"]:
			assert_true(o["x1"] - o["x0"] >= lab.LINE_MIN_WIDTH - EPS, "%s opening %s narrower than a line" % [where, o])
			assert_true(o["y1"] - o["y0"] >= height, "%s opening %s shorter than the capsule" % [where, o])


func _ray(lab: Node3D, from: Vector3, to: Vector3) -> Dictionary:
	return lab.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))


## Down-rays across each sill's depth in the live physics space (user ruling 2026-10-15,
## "Ridge-top sills"): every hit off the apex is steeper than the player's floor limit, so a
## graze clips instead of landing and auto-hopping, and the apex sits at the opening's sill
## height, so the window does not shrink.
func test_every_sill_top_is_a_ridge_steeper_than_the_floor_limit() -> void:
	var lab := _lab()
	await wait_physics_frames(1)
	var floor_ny := cos(deg_to_rad(Player.FLOOR_LIMIT_DEG))
	var sills := 0
	for c in lab.CLUSTERS:
		var bottom: float = _screen_bounds(lab, c)[2]
		for o in c["openings"]:
			if o["y0"] <= bottom + EPS:
				continue
			sills += 1
			var x: float = (o["x0"] + o["x1"]) / 2.0
			var where := "%s %s sill at x %.2f" % [c["section"], c["label"], x]
			var apex := _ray(lab, Vector3(x, o["y0"] + 1.0, c["z"]), Vector3(x, o["y0"] - 1.0, c["z"]))
			assert_false(apex.is_empty(), where)
			if apex.is_empty():
				continue
			assert_almost_eq(apex["position"].y, o["y0"], 0.01, "%s: apex at the sill height" % where)
			for k in 12:
				var dz := -0.275 + 0.05 * k
				var hit := _ray(lab, Vector3(x, o["y0"] + 1.0, c["z"] + dz), Vector3(x, o["y0"] - 1.0, c["z"] + dz))
				assert_false(hit.is_empty(), "%s dz %.3f" % [where, dz])
				if not hit.is_empty():
					assert_lt(hit["normal"].y, floor_ny, "%s dz %.3f: floor-classified sill face" % [where, dz])
					assert_true(hit["position"].y <= o["y0"] + EPS, "%s dz %.3f: above the apex" % [where, dz])
	assert_eq(sills, 14, "5 windows per lane + 4 hard-stop arch sills")


## Up-rays under the speed-cost arch lintel (user ruling 2026-10-15, "Chamfer the lintel"):
## the back of the underside keeps the strict 2.2 m clear height, the rider-facing edge is a
## ~45 deg chamfer facing down and toward the rider, so a head hit deflects down instead of
## meeting a vertical face.
func test_speed_cost_arch_lintels_are_chamfered_toward_the_rider() -> void:
	var lab := _lab()
	await wait_physics_frames(1)
	var lintels := 0
	for c in lab.CLUSTERS:
		if c["section"] != "speed_cost":
			continue
		for o in c["openings"]:
			if o["y1"] >= lab.WALL_HEIGHT - EPS:
				continue
			lintels += 1
			var x: float = (o["x0"] + o["x1"]) / 2.0
			var where := "%s lintel at x %.2f" % [c["label"], x]
			var back := _ray(lab, Vector3(x, 1.0, c["z"] - 0.2), Vector3(x, 5.0, c["z"] - 0.2))
			assert_false(back.is_empty(), where)
			if not back.is_empty():
				assert_almost_eq(back["position"].y, o["y1"], 0.01, "%s: clear height" % where)
				assert_almost_eq(back["normal"].y, -1.0, 0.01, where)
			var front := _ray(lab, Vector3(x, 1.0, c["z"] + 0.25), Vector3(x, 5.0, c["z"] + 0.25))
			assert_false(front.is_empty(), where)
			if not front.is_empty():
				assert_gt(front["position"].y, o["y1"] + 0.05, "%s: front edge cut back" % where)
				assert_almost_eq(front["normal"].y, -sqrt(0.5), 0.05, "%s: 45 deg chamfer" % where)
				assert_almost_eq(front["normal"].z, sqrt(0.5), 0.05, "%s: faces the rider (+z)" % where)
	assert_eq(lintels, 4, "ARCH-1 x3 + ARCH-PILLAR x1")


func test_hard_stop_screens_overhang_the_void_down_to_the_floor_bottom() -> void:
	var lab := _lab()
	# 2.5 m (user ruling 2026-10-15) widened to 8.0 m: scripted max-air-turn curves crossed the
	# row plane at |x| up to 10.46 m and still landed (capsule edge 10.81 m vs the 12.2 m screen edge)
	assert_eq(lab.OVERHANG, 8.0, "curve-bypass sizing, #13")
	for c in lab.CLUSTERS:
		if c["section"] != "hard_stop":
			continue
		var lo := INF
		var hi := -INF
		var bottom := INF
		for body in c["bodies"]:
			var r := _section_of(body)
			lo = minf(lo, r[0])
			hi = maxf(hi, r[1])
			bottom = minf(bottom, r[2])
		var half: float = lab.LANE_WIDTH / 2.0 + lab.OVERHANG
		assert_almost_eq(lo, c["x"] - half, EPS, c["label"])
		assert_almost_eq(hi, c["x"] + half, EPS, c["label"])
		assert_true(bottom <= -lab.FLOOR_THICKNESS + EPS, c["label"])


func test_hard_stop_rows_stand_over_void_and_speed_cost_rows_on_floor() -> void:
	var lab := _lab()
	var floors := lab.get_tree().get_nodes_in_group(&"lab_floor")
	for c in lab.CLUSTERS:
		var covered := false
		for f in floors:
			var half: float = (f.get_node("Col").shape as BoxShape3D).size.z / 2.0
			if absf(f.position.x - c["x"]) < 0.01 and absf(f.position.z - c["z"]) <= half:
				covered = true
		assert_eq(covered, c["section"] == "speed_cost", "%s %s" % [c["section"], c["label"]])


func test_hard_stop_gap_is_clearable_from_a_bare_run() -> void:
	var lab := _lab()
	var airtime := 2.0 * SourceMove.JUMP_SPEED / SourceMove.GRAVITY
	assert_lt(lab.GAP_LENGTH, SourceMove.RUN_SPEED * airtime)


func test_hard_stop_fall_respawns_at_the_last_station_reached() -> void:
	var lab := _lab()
	var player: Player = lab.get_node("Player")
	var hs1: int = -1
	for i in lab.STATIONS.size():
		if lab.STATIONS[i]["section"] == "hard_stop":
			hs1 = i
			break
	lab._station = hs1
	lab._reset_to_station()
	var hs2: Dictionary = lab.STATIONS[hs1 + 1]
	var hs2_spawn: Vector3 = hs2["spawn"]
	player.teleport(Vector3(hs2_spawn.x, 0.0, hs2_spawn.z - 1.0), hs2["face"])
	await wait_physics_frames(10)
	assert_eq(lab._station, hs1 + 1, "landing past HS-2's spawn makes it the checkpoint")
	player.teleport(Vector3(hs2_spawn.x, lab._kill_y - 1.0, hs2_spawn.z - 20.0), hs2["face"])
	await wait_physics_frames(2)
	assert_lt(player.global_position.distance_to(hs2_spawn), 1.0, "respawned at HS-2")


func test_reset_spawns_the_rider_at_speed() -> void:
	var lab := _lab()
	var player: Player = lab.get_node("Player")
	player.velocity = Vector3.ZERO
	lab._reset_to_station()
	assert_almost_eq(Vector2(player.velocity.x, player.velocity.z).length(), lab.SPAWN_SPEED, 0.01)
