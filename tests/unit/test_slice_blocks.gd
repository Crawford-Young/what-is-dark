extends GutTest
## `SliceBlocks` (#17): the first course with a blocks gate between Sh9 and G1, a variant scene.
## Geometry is read off the live colliders and by rays, never off BlockSeq alone. z here is
## PROGRESS (world z is negative).

## [label, edge gap m, block count, block depth m, far lip m] - stated by hand:
## far lip = 614 + N x depth + (N + 1) x gap. BLOCKS-6 is pitched at 17 m/s x airtime (12.837 m).
const SPACINGS := [
	["BLOCKS-3", 3.0, 4, 5.0, 649.0],
	["BLOCKS-5", 5.0, 3, 4.5, 647.5],
	["BLOCKS-6", 6.0, 2, 6.837, 645.674],
]
const NEAR_LIP := 614.0
const REVEAL_AT := 584.0
const EPS := 0.01

var _course: SliceBlocks


func before_each() -> void:
	_course = load("res://scenes/slice_blocks.tscn").instantiate() as SliceBlocks
	add_child_autofree(_course)
	await wait_physics_frames(2)


func after_each() -> void:
	Input.action_release(&"activate")


func _player() -> Player:
	return _course.get_node("Player") as Player


func _director() -> SwallowDirector:
	return _course.get_node("SwallowDirector") as SwallowDirector


func _station() -> String:
	return (_course.get_node("HUD/StationLabel") as Label).text


func _hint() -> String:
	return (_course.get_node("HUD/HintLabel") as Label).text


func _press_b(echo := false) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_B
	key.physical_keycode = KEY_B
	key.pressed = true
	key.echo = echo
	_course._unhandled_input(key)


## Picks spacing `index` from the start of the line, where a pick applies at once.
func _pick(index: int) -> void:
	for i in SPACINGS.size():
		if _station() == SPACINGS[index][0]:
			break
		_press_b()
	await wait_physics_frames(2)


## Stands the rider on the line at `progress`, as a teleport of the game's does.
func _stand(progress: float) -> void:
	var at := Vector3(0.0, 0.05, -progress)
	_player().teleport(at, Vector3.FORWARD)
	_course.reseed_progress(progress)


func _span_z(body_path: String) -> Array:
	var body := _course.get_node(body_path) as StaticBody3D
	var size := ((body.get_node("Col") as CollisionShape3D).shape as BoxShape3D).size
	var mesh := ((body.get_node("Mesh") as MeshInstance3D).mesh as BoxMesh).size
	assert_eq(size, mesh, "%s: mesh and collider are one box" % body_path)
	return [-body.position.z - size.z / 2.0, -body.position.z + size.z / 2.0, size.x]


## The highest collider under (x, progress) from y 3, or null; the player is not counted.
func _ray(x: float, progress: float) -> Variant:
	var from := Vector3(x, 3.0, -progress)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 8.0)
	query.exclude = [_player().get_rid()]
	var hit := _course.get_world_3d().direct_space_state.intersect_ray(query)
	return null if hit.is_empty() else hit


# --- geometry --------------------------------------------------------------------------------


func test_the_default_spacing_is_blocks_6() -> void:
	assert_eq(SliceBlocks.DEFAULT_SPACING, "BLOCKS-6")
	assert_eq(_station(), "BLOCKS-6")
	assert_eq(_hint(), "B: next spacing")


func test_every_spacing_moves_only_the_far_lip() -> void:
	for i in SPACINGS.size():
		await _pick(i)
		var label: String = SPACINGS[i][0]
		var handoff := _span_z("Shame/Sh9Handoff")
		assert_almost_eq(float(handoff[0]), 600.0, EPS, label)
		assert_almost_eq(float(handoff[1]), NEAR_LIP, EPS, label)
		assert_eq(handoff[2], 12.0, label)
		var landing := _span_z("Grief/G1Floor")
		assert_almost_eq(float(landing[0]), float(SPACINGS[i][4]), EPS, label)
		assert_almost_eq(float(landing[1]), 664.0, EPS, label)
		assert_eq(landing[2], 16.0, label)


func test_the_void_is_open_while_shut_and_the_blocks_stand_in_it_when_open() -> void:
	for i in SPACINGS.size():
		await _pick(i)
		var label: String = SPACINGS[i][0]
		var gap: float = SPACINGS[i][1]
		var count: int = SPACINGS[i][2]
		var depth: float = SPACINGS[i][3]
		var far: float = SPACINGS[i][4]
		var samples := 0
		var z := NEAR_LIP + 0.05
		while z < far:
			for x in [-7.9, -4.0, -1.4, 0.0, 1.4, 4.0, 7.9]:
				assert_null(_ray(x, z), "%s shut: something at x %.1f z %.2f" % [label, x, z])
				samples += 1
			z += 0.25
		assert_gt(samples, 800, "%s: the void was sampled" % label)
		assert_not_null(_ray(0.0, NEAR_LIP - 0.05), "%s: near floor" % label)
		assert_not_null(_ray(0.0, far + 0.05), "%s: landing floor" % label)

		var gate := _course.current_gate()
		gate.reveal()
		assert_true(gate.try_activate(), label)
		await wait_seconds(GateLogic.ANIM_DURATION + 0.1)
		z = NEAR_LIP + 0.05
		while z < far:
			var past := fmod(z - NEAR_LIP, gap + depth)
			var block := int((z - NEAR_LIP) / (gap + depth))
			var on_block := past > gap and block < count
			# Within a hair of an edge either answer is right.
			if absf(past - gap) > 0.02 and past > 0.02 and past < gap + depth - 0.02:
				for x in [-1.4, 0.0, 1.4]:
					var hit: Variant = _ray(x, z)
					assert_eq(hit != null, on_block, "%s open at x %.1f z %.2f" % [label, x, z])
					if hit != null:
						assert_almost_eq(float(hit["position"].y), 0.0, EPS, label)
				assert_null(_ray(1.6, z), "%s: a block is 3 m wide" % label)
			z += 0.25
		gate.reset()
		await wait_physics_frames(2)


func test_only_the_selected_gate_is_there() -> void:
	for i in SPACINGS.size():
		await _pick(i)
		assert_eq(_course.gates.size(), SPACINGS.size())
		for g in _course.gates.size():
			var gate: GateNode = _course.gates[g]
			assert_eq(gate.visible, g == i)
			assert_eq(gate.can_process(), g == i)
			assert_eq(gate.kind, "blocks")
			assert_eq(gate.timed_window, GateLogic.NO_RECLOSE)
			assert_almost_eq(gate.position.z, -NEAR_LIP, EPS)
			if g != i:
				assert_false(gate.is_revealed())
				assert_eq(gate.logic.state, GateLogic.State.SHUT)


func test_the_plain_slice_keeps_its_floors_and_gurneys() -> void:
	var plain := load("res://scenes/slice.tscn").instantiate() as Slice
	add_child_autofree(plain)
	for path in ["Shame/Sh9Handoff", "Shame/Sh9Exit"]:
		var col := plain.get_node(path + "/Col") as CollisionShape3D
		assert_eq((col.shape as BoxShape3D).size, Vector3(12, 1, 8), path)
		var mesh := plain.get_node(path + "/Mesh") as MeshInstance3D
		assert_eq((mesh.mesh as BoxMesh).size, Vector3(12, 1, 8), path)
	assert_eq(plain.get_node("Shame/Sh9Handoff").position, Vector3(0, -0.5, -604))
	var landing := plain.get_node("Grief/G1Floor/Col") as CollisionShape3D
	assert_eq((landing.shape as BoxShape3D).size, Vector3(16, 1, 56))
	var landing_mesh := plain.get_node("Grief/G1Floor/Mesh") as MeshInstance3D
	assert_eq((landing_mesh.mesh as BoxMesh).size, Vector3(16, 1, 56))
	assert_eq(plain.get_node("Grief/G1Floor").position, Vector3(0, -0.5, -636))
	assert_eq(plain.get_node("Grief/G1Gurneys").get_child_count(), 16)


func test_the_gurneys_over_the_void_are_gone_and_nothing_else_stands_there() -> void:
	var left: Array[String] = []
	for child in _course.get_node("Grief/G1Gurneys").get_children():
		left.append(str(child.name))
	assert_eq(left, ["C7", "M7", "C8", "M8"] as Array[String])
	var standing: Array[String] = []
	for node in _course.find_children("*", "Node3D", true, false):
		if not (node is MeshInstance3D or node is CollisionShape3D or node is Light3D):
			continue
		var at := (node as Node3D).global_position
		# The lane's width, above the floor, between the lips of the longest void.
		if absf(at.x) < 8.0 and at.y > -0.5 and -at.z > NEAR_LIP and -at.z < 649.0:
			if GateNode.resolve_gate(node) == null and not _player().is_ancestor_of(node):
				if not _course.get_node("VoidWall").is_ancestor_of(node):
					standing.append(str(_course.get_path_to(node)))
	assert_eq(standing, [] as Array[String])


# --- audit -----------------------------------------------------------------------------------


func test_the_spec_is_the_slice_s_with_its_own_scene() -> void:
	var mine := SliceBlocks.spec()
	var theirs := Slice.spec()
	assert_eq(mine.scene_path, "res://scenes/slice_blocks.tscn")
	assert_eq(mine.validate(), [] as Array[String])
	for field in ["declarations_path", "markers", "door_progress", "fall_y", "fall_depth",
			"void_start", "fog_density_max", "void_sheet", "void_sheet_below", "baseline"]:
		assert_eq(mine.get(field), theirs.get(field), field)
	assert_eq(_course.course_spec().scene_path, mine.scene_path)


func test_the_manifest_is_the_slice_s_plus_the_one_gate_span() -> void:
	var manifest: Dictionary = _course.audit_manifest()
	var plain := CourseAudit.load_manifest(Slice.DECL_PATH)
	var span: Dictionary = (manifest["spans"] as Dictionary)["Sh9Handoff>G1Floor"]
	assert_eq(span["decl"], "gate_deploy")
	assert_eq(CourseDecl.validate_span("Sh9Handoff>G1Floor", span), [] as Array[String])
	(manifest["spans"] as Dictionary).erase("Sh9Handoff>G1Floor")
	assert_eq(manifest, plain)


func _audit_keys() -> Array[String]:
	var audit := CourseAudit.new(_course)
	assert_eq(audit.assert_setup(), [] as Array[String])
	var declarations := audit.declarations()
	var keys: Array[String] = []
	var surveys: Array[Dictionary] = []
	var findings: Array[Dictionary] = []
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		var boxes := audit.survey_boxes(loop)
		var rays: Dictionary = await audit.survey_rays(loop)
		assert_gt(int(boxes["sample_count"]), 0)
		assert_gt(int(rays["sample_count"]), 0)
		surveys.append_array([boxes, rays])
		findings.append_array(CourseSweep.sweep_legs([boxes], declarations))
		findings.append_array(CourseSweep.sweep_legs([rays], declarations))
		findings.append_array(audit.disagreements(boxes, rays))
	findings.append_array(CourseSweep.unsurveyed(surveys, declarations))
	for f in findings:
		var key := "%s:%s" % [f["law"], f["subject"]]
		if not keys.has(key):
			keys.append(key)
	keys.sort()
	return keys


func test_the_audit_matches_the_slice_s_baseline_at_every_spacing() -> void:
	var baseline: Array[String] = Slice.BASELINE_FINDINGS.duplicate()
	baseline.sort()
	for i in SPACINGS.size():
		await _pick(i)
		assert_eq(await _audit_keys(), baseline, SPACINGS[i][0])


# --- reveal, click, reset --------------------------------------------------------------------


func _open_by_hand() -> void:
	_course.current_gate().reveal()
	assert_true(_course.current_gate().try_activate())


func _assert_shut(what: String) -> void:
	var gate := _course.current_gate()
	assert_eq(gate.logic.state, GateLogic.State.SHUT, what)
	assert_eq(gate.logic.openness(), 0.0, what)


func test_the_gate_reveals_30_m_before_the_lip_and_stays() -> void:
	_stand(REVEAL_AT - 1.0)
	await wait_physics_frames(3)
	assert_false(_course.current_gate().is_revealed())
	_stand(REVEAL_AT + 0.5)
	await wait_physics_frames(3)
	assert_true(_course.current_gate().is_revealed())
	_player().global_position.z = -(REVEAL_AT - 3.0)
	await wait_physics_frames(3)
	assert_true(_course.current_gate().is_revealed(), "it stays revealed")


## The real click: the mouse turns the view up to the Target, and the activate action fires.
func test_a_click_from_30_m_out_opens_the_gate() -> void:
	for i in SPACINGS.size():
		await _pick(i)
		_stand(REVEAL_AT + 0.2)
		await wait_physics_frames(30)
		var camera := _player().get_node("Head/Camera") as Camera3D
		var target := _course.current_gate().global_position + _course.current_gate().target_offset
		var to := target - camera.global_position
		var move := InputEventMouseMotion.new()
		move.relative = Vector2(0.0, -atan2(to.y, -to.z) / Player.MOUSE_SENS)
		_player()._unhandled_input(move)
		await wait_physics_frames(2)
		_assert_shut("not clicked yet")
		Input.action_press(&"activate")
		await wait_physics_frames(2)
		Input.action_release(&"activate")
		assert_ne(_course.current_gate().logic.state, GateLogic.State.SHUT, SPACINGS[i][0])
		_stand(10.0)
		await wait_physics_frames(2)


func test_a_fall_shuts_the_gate_and_the_marker_reveals_it_again() -> void:
	_stand(605.0)
	await wait_physics_frames(3)
	_open_by_hand()
	_director()._fall_respawn(_course, _player())
	assert_almost_eq(_course.player_progress(), 600.0, 0.5)
	_assert_shut("after the fall")
	assert_false(_course.current_gate().is_revealed())
	await wait_physics_frames(3)
	assert_true(_course.current_gate().is_revealed(), "600 is past the reveal line")
	_assert_shut("it wants a new click")


func test_a_catch_shuts_and_hides_the_gate() -> void:
	_stand(655.0)
	await wait_physics_frames(3)
	_open_by_hand()
	_director()._respawn(_course, _player())
	_assert_shut("after the catch")
	assert_false(_course.current_gate().is_revealed())


func test_the_door_shuts_and_hides_the_gate() -> void:
	_stand(700.0)
	await wait_physics_frames(3)
	_open_by_hand()
	_director()._loop_respawn(_course, _player())
	_director()._lap_ending = false
	await wait_physics_frames(3)
	_assert_shut("after the door")
	assert_false(_course.current_gate().is_revealed())
	assert_eq(_course.loop_logic.loop_count, 1)


# --- the B key -------------------------------------------------------------------------------


func test_b_cycles_the_spacings_at_once_before_the_stretch() -> void:
	var seen: Array[String] = [_station()]
	for i in 3:
		_press_b()
		seen.append(_station())
	assert_eq(seen, ["BLOCKS-6", "BLOCKS-3", "BLOCKS-5", "BLOCKS-6"] as Array[String])
	_press_b(true)
	assert_eq(_station(), "BLOCKS-6", "a held key repeats nothing")
	_stand(612.5)
	await wait_physics_frames(2)
	_press_b()
	assert_eq(_station(), "BLOCKS-3", "1.5 m short of the lip still applies")


func test_b_shuts_the_gate_it_swaps_out() -> void:
	_stand(590.0)
	await wait_physics_frames(3)
	_open_by_hand()
	var old := _course.current_gate()
	_press_b()
	assert_eq(old.logic.state, GateLogic.State.SHUT)
	assert_false(old.visible)
	_assert_shut("the new one")
	await wait_physics_frames(3)
	assert_true(_course.current_gate().is_revealed())


func test_b_waits_while_the_rider_is_between_the_lip_and_marker_650() -> void:
	for progress in [613.2, 630.0, 649.5]:
		_stand(10.0)
		await _pick(2)
		_stand(progress)
		await wait_physics_frames(1)
		var landing := _span_z("Grief/G1Floor")
		_press_b()
		assert_eq(_station(), "BLOCKS-6", "at %.1f the station stays" % progress)
		assert_eq(_hint(), "B: next spacing (BLOCKS-3 waiting)")
		assert_eq(_span_z("Grief/G1Floor"), landing, "no floor moves")
		_press_b()
		assert_eq(_hint(), "B: next spacing (BLOCKS-5 waiting)")
		_press_b()
		assert_eq(_hint(), "B: next spacing", "back to the one in place")
		_press_b()
		_stand(600.0)
		assert_eq(_station(), "BLOCKS-3", "applied by the respawn")
		assert_eq(_hint(), "B: next spacing")


func test_a_waiting_pick_applies_once_the_rider_has_passed_on() -> void:
	_stand(648.0)
	await wait_physics_frames(2)
	_press_b()
	assert_eq(_station(), "BLOCKS-6")
	Input.action_press(&"move_forward")
	_player().velocity = Vector3(0, 0, -11)
	await wait_until(func() -> bool: return _station() == "BLOCKS-3", 2.0)
	Input.action_release(&"move_forward")
	assert_eq(_station(), "BLOCKS-3")
	assert_gt(_course.player_progress(), 650.0)


func test_the_choice_survives_falls_catches_and_laps() -> void:
	_press_b()
	_stand(605.0)
	await wait_physics_frames(2)
	_director()._fall_respawn(_course, _player())
	_director()._respawn(_course, _player())
	_director()._loop_respawn(_course, _player())
	_director()._lap_ending = false
	await wait_physics_frames(3)
	assert_eq(_station(), "BLOCKS-3")
	assert_eq(_course.current_gate(), _course.gates[0])
