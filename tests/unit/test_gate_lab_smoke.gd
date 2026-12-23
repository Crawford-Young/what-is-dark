extends GutTest

const EXPECTED_STATIONS := {
	"RETRACT-15": ["retract", GateLogic.NO_RECLOSE],
	"RETRACT-20": ["retract", GateLogic.NO_RECLOSE],
	"RETRACT-30": ["retract", GateLogic.NO_RECLOSE],
	"RETRACT-40": ["retract", GateLogic.NO_RECLOSE],
	"DEPLOY-15": ["deploy", GateLogic.NO_RECLOSE],
	"DEPLOY-20": ["deploy", GateLogic.NO_RECLOSE],
	"DEPLOY-30": ["deploy", GateLogic.NO_RECLOSE],
	"DEPLOY-40": ["deploy", GateLogic.NO_RECLOSE],
	"TIMED-50": ["retract", 1.0],
	"BLOCKS-3": ["blocks", GateLogic.NO_RECLOSE],
	"BLOCKS-5": ["blocks", GateLogic.NO_RECLOSE],
	"BLOCKS-6": ["blocks", GateLogic.NO_RECLOSE],
}
## [gap m, block count, block depth m, void m] per blocks lane. The void is stated by hand
## (N * depth + (N + 1) * gap), never read back off BlockSeq.
## BLOCKS-6 is pitched for natural speed: depth = 17 m/s x airtime - 6 m gap = 6.837 m.
const BLOCK_LANES := {"BLOCKS-3": [3.0, 4, 5.0, 35.0], "BLOCKS-5": [5.0, 3, 4.5, 33.5],
	"BLOCKS-6": [6.0, 3, 6.837, 44.511]}
const BLOCK_WIDTH := 3.0
const BLOCK_THICKNESS := 1.0
const NATURAL_SPEED := 17.0  ## owner's natural line speed, m/s (ride 2: 15-19; ruling 2026-10-14)


func _hidden_gate() -> GateNode:
	var gate := GateNode.new()
	gate.start_hidden = true
	add_child_autofree(gate)
	return gate


func test_lab_scene_instantiates_with_player_and_twelve_stations() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	assert_eq(lab.name, "GateLab")
	assert_not_null(lab.get_node_or_null("Player"))
	assert_eq(lab.STATIONS.size(), 12)


func test_each_station_has_a_gate_of_the_right_kind_and_window() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	for s in lab.STATIONS:
		var label: String = s["label"]
		assert_true(EXPECTED_STATIONS.has(label), "unexpected station %s" % label)
		var gate: GateNode = s["gate"]
		assert_eq(gate.kind, EXPECTED_STATIONS[label][0], label)
		assert_eq(gate.timed_window, EXPECTED_STATIONS[label][1], label)
		assert_false(gate.is_revealed(), "%s starts hidden" % label)


func test_crossing_the_approach_line_reveals_the_gate_and_restart_hides_it() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var s: Dictionary = lab.STATIONS[0]
	var gate: GateNode = s["gate"]
	var spawn: Vector3 = s["spawn"]
	lab.get_node("Player").teleport(Vector3(spawn.x, 1.0, s["line_z"] - 1.0), s["face"])
	await wait_physics_frames(2)
	assert_true(gate.is_revealed())
	lab._reset_to_station()
	assert_false(gate.is_revealed())


func _wall_spans(lab: Node3D, x: float) -> Array:
	var spans := []  ## [near_z, far_z] of each wall on the lane at x
	for wall in lab.get_tree().get_nodes_in_group(&"lab_wall"):
		if absf(wall.position.x - x) < lab.LANE_WIDTH:
			var half: float = (wall.get_child(0).shape as BoxShape3D).size.z / 2.0
			spans.append([wall.position.z + half, wall.position.z - half])
	return spans


func test_deploy_gate_uses_the_deploy_gap() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	for s in lab.STATIONS:
		if (s["gate"] as GateNode).kind == "deploy":
			assert_eq((s["gate"] as GateNode).gap_length, lab.DEPLOY_GAP, s["label"])


func test_retract_lane_has_unbroken_walls_on_both_sides() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var s: Dictionary = lab.STATIONS[0]
	var gate: GateNode = s["gate"]
	var spans := _wall_spans(lab, gate.position.x)
	assert_eq(spans.size(), 2, "one wall per side")
	for span in spans:
		assert_true(span[0] >= s["spawn"].z and span[1] <= gate.position.z - lab.RUNOUT_LENGTH + 0.01,
			"covers spawn to past the gate")


func test_void_lane_walls_leave_the_void_open() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var checked := 0
	for s in lab.STATIONS:
		var gate: GateNode = s["gate"]
		if gate.kind == "retract":
			continue
		checked += 1
		var spans := _wall_spans(lab, gate.position.x)
		assert_eq(spans.size(), 4, "%s: approach + landing wall per side" % s["label"])
		var void_near := gate.position.z
		var void_far: float = gate.position.z - gate.void_length()
		for span in spans:
			assert_true(span[1] >= void_near - 0.01 or span[0] <= void_far + 0.01,
				"%s: wall overlaps the void" % s["label"])
	assert_eq(checked, 7, "4 deploy + 3 blocks lanes walled")


func test_reset_spawns_the_rider_at_speed() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var player: Player = lab.get_node("Player")
	player.velocity = Vector3.ZERO
	lab._reset_to_station()
	var horiz := Vector2(player.velocity.x, player.velocity.z).length()
	assert_almost_eq(horiz, lab.SPAWN_SPEED, 0.01)


func test_resolve_gate_from_direct_child() -> void:
	var gate: GateNode = autofree(GateNode.new())
	var child := Node3D.new()
	gate.add_child(child)
	assert_eq(GateNode.resolve_gate(child), gate)


func test_resolve_gate_from_nested_grandchild() -> void:
	var gate: GateNode = autofree(GateNode.new())
	var child := Node3D.new()
	var grandchild := Node3D.new()
	gate.add_child(child)
	child.add_child(grandchild)
	assert_eq(GateNode.resolve_gate(grandchild), gate)


func test_resolve_gate_on_non_gate_tree_is_null() -> void:
	var root: Node3D = autofree(Node3D.new())
	var child := Node3D.new()
	root.add_child(child)
	assert_null(GateNode.resolve_gate(child))


func test_hidden_gate_rejects_activation_until_revealed() -> void:
	var gate := _hidden_gate()
	var target := gate.get_node("Target")
	assert_false(gate.try_activate_from(target))
	assert_eq(gate.logic.state, GateLogic.State.SHUT)
	gate.reveal()
	assert_true(gate.try_activate_from(target))


func test_only_the_target_activates_the_gate() -> void:
	var gate := _hidden_gate()
	gate.reveal()
	assert_false(gate.try_activate_from(gate.get_node("Barrier")))
	assert_eq(gate.logic.state, GateLogic.State.SHUT)
	assert_true(gate.try_activate_from(gate.get_node("Target")))


func test_reset_returns_to_shut_and_hidden() -> void:
	var gate := _hidden_gate()
	gate.reveal()
	gate.try_activate_from(gate.get_node("Target"))
	gate.logic.tick(GateLogic.ANIM_DURATION)
	gate.reset()
	assert_eq(gate.logic.state, GateLogic.State.SHUT)
	assert_eq(gate.logic.openness(), 0.0)
	assert_false(gate.is_revealed())
	assert_false(gate.try_activate_from(gate.get_node("Target")))


# --- blocks kind (#17): staggered stepping blocks over a void ---------------


func _blocks_station(lab: Node3D, label: String) -> Dictionary:
	for s in lab.STATIONS:
		if s["label"] == label:
			return s
	return {}


func _block_col(gate: GateNode, i: int) -> CollisionShape3D:
	return gate.get_node("Block%d" % i).get_child(0) as CollisionShape3D


func _block_mesh(gate: GateNode, i: int) -> MeshInstance3D:
	return gate.get_node("Block%d" % i).get_child(1) as MeshInstance3D


func _blocks_gate(count: int = 5, gap: float = 3.0, rise: float = 0.0) -> GateNode:
	var gate := GateNode.new()
	gate.kind = "blocks"
	gate.block_count = count
	gate.block_gap = gap
	gate.block_rise = rise
	add_child_autofree(gate)
	return gate


func test_blocks_lanes_have_their_stated_layout_and_void() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	for label in BLOCK_LANES:
		var spec: Array = BLOCK_LANES[label]
		var gate: GateNode = _blocks_station(lab, label)["gate"]
		assert_eq(gate.block_gap, float(label.get_slice("-", 1)), "%s: labelled gap" % label)
		assert_eq(gate.block_gap, spec[0], "%s gap" % label)
		assert_eq(gate.block_count, spec[1], "%s count" % label)
		var size := Vector3(BLOCK_WIDTH, BLOCK_THICKNESS, spec[2])
		assert_almost_eq(gate.block_size.distance_to(size), 0.0, 0.001, "%s block size" % label)
		assert_almost_eq(gate.void_length(), spec[3], 0.001, "%s void" % label)
		var seq := BlockSeq.new(gate.block_count, gate.block_gap, gate.block_rise, gate.block_size)
		assert_true(seq.is_valid(), "%s: %s" % [label, seq.defects()])


func test_blocks_lanes_land_a_flat_jump_at_run_speed_and_at_natural_speed() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var natural_reach := NATURAL_SPEED * CourseLaw.AIRTIME  # ~12.8 m, no air-brake
	for label in BLOCK_LANES:
		var gate: GateNode = _blocks_station(lab, label)["gate"]
		var w := BlockSeq.new(gate.block_count, gate.block_gap, gate.block_rise, gate.block_size).reach_window()
		for reach in [CourseLaw.FLAT_REACH, natural_reach]:
			assert_true(reach >= w.x and reach <= w.y, "%s: reach %.2f in window %s" % [label, reach, w])


func _seq_of(lab: Node3D, label: String) -> BlockSeq:
	var gate: GateNode = _blocks_station(lab, label)["gate"]
	return BlockSeq.new(gate.block_count, gate.block_gap, gate.block_rise, gate.block_size)


func test_only_the_natural_pitch_lane_chains_across_the_natural_speed_band() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var w := _seq_of(lab, "BLOCKS-6").chain_window()
	for speed in [15.0, NATURAL_SPEED, 19.0]:
		var reach: float = speed * CourseLaw.AIRTIME
		assert_true(reach >= w.x and reach <= w.y, "BLOCKS-6 at %.0f m/s: %.2f in %s" % [speed, reach, w])
	for label in ["BLOCKS-3", "BLOCKS-5"]:
		assert_true(NATURAL_SPEED * CourseLaw.AIRTIME > _seq_of(lab, label).chain_window().y,
			"%s drifts off at natural speed" % label)


func test_natural_pitch_lane_needs_no_bhop_at_run_speed() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var seq := _seq_of(lab, "BLOCKS-6")
	# Walking to the far edge before each jump lands anywhere from reach == gap upward.
	assert_true(CourseLaw.FLAT_REACH > seq.gap, "run-speed jump clears the gap")
	assert_true(CourseLaw.FLAT_REACH <= seq.reach_window().y)


func _press(lab: Node3D, key: Key) -> String:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	lab._unhandled_input(event)
	return (lab.get_node("HUD/StationLabel") as Label).text


func test_n_and_p_cycle_onto_the_natural_pitch_lane() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	assert_eq(_press(lab, KEY_P), "BLOCKS-6", "P from the first station wraps to the last")
	_press(lab, KEY_P)
	assert_eq(_press(lab, KEY_N), "BLOCKS-6", "N from BLOCKS-5")


func test_blocks_gate_builds_one_body_per_block_at_the_sequence_centres() -> void:
	var gate := _blocks_gate(4, 5.0, 0.5)
	var seq := BlockSeq.new(4, 5.0, 0.5, gate.block_size)
	var centres := seq.centres()
	for i in 4:
		var body := gate.get_node("Block%d" % i) as StaticBody3D
		assert_not_null(body, "Block%d built" % i)
		assert_almost_eq(body.position.distance_to(centres[i]), 0.0, 0.001, "Block%d centre" % i)
		assert_eq((_block_col(gate, i).shape as BoxShape3D).size, gate.block_size)
	assert_null(gate.get_node_or_null("Block4"), "no extra block")


func test_blocks_void_ends_at_a_landing_floor() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	await wait_physics_frames(2)
	var space := lab.get_world_3d().direct_space_state
	var hits := 0
	for label in BLOCK_LANES:
		var gate: GateNode = _blocks_station(lab, label)["gate"]
		var far_lip: float = gate.position.z - gate.void_length()
		for probe in [[far_lip - 1.0, true], [far_lip + 0.5, false], [gate.position.z - 0.5, false]]:
			var from := Vector3(gate.position.x, 5.0, probe[0])
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 20.0))
			assert_eq(not hit.is_empty(), probe[1], "%s ray at z %.2f" % [label, probe[0]])
			hits += 1
	assert_eq(hits, 9, "probe sample count")


func test_blocks_are_hidden_and_not_solid_before_activation() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	await wait_physics_frames(2)
	for label in BLOCK_LANES:
		var gate: GateNode = _blocks_station(lab, label)["gate"]
		gate.reveal()
		await wait_physics_frames(2)
		for i in gate.block_count:
			assert_true(_block_col(gate, i).disabled, "%s Block%d collider off" % [label, i])
			assert_false(_block_mesh(gate, i).is_visible_in_tree(), "%s Block%d hidden" % [label, i])


func test_activated_blocks_turn_solid_one_by_one_in_order() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var gate: GateNode = _blocks_station(lab, "BLOCKS-3")["gate"]
	gate.reveal()
	await wait_physics_frames(2)
	assert_true(gate.try_activate_from(gate.get_node("Target")))
	var on_frame := []
	on_frame.resize(gate.block_count)
	var budget := int(ceil(GateLogic.ANIM_DURATION * Engine.physics_ticks_per_second)) + 10
	for frame in budget:
		await wait_physics_frames(1)
		for i in gate.block_count:
			if on_frame[i] == null and not _block_col(gate, i).disabled:
				on_frame[i] = frame
				assert_true(_block_mesh(gate, i).is_visible_in_tree(), "Block%d visible once solid" % i)
	for i in gate.block_count:
		assert_not_null(on_frame[i], "Block%d turned solid within %d frames" % [i, budget])
	for i in range(1, gate.block_count):
		assert_true(on_frame[i] >= on_frame[i - 1], "Block%d after Block%d: %s" % [i, i - 1, on_frame])
	assert_true(on_frame[gate.block_count - 1] > on_frame[0], "staggered, not all at once: %s" % [on_frame])


func test_reset_hides_the_blocks_and_drops_their_collision() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var gate: GateNode = _blocks_station(lab, "BLOCKS-5")["gate"]
	gate.reveal()
	gate.try_activate_from(gate.get_node("Target"))
	await wait_physics_frames(int(ceil(GateLogic.ANIM_DURATION * Engine.physics_ticks_per_second)) + 4)
	for i in gate.block_count:
		assert_false(_block_col(gate, i).disabled, "Block%d solid when open" % i)
	gate.reset()
	# Synchronous: the gate's own tick re-applies openness 0 one frame later, so only
	# a read before any frame proves reset() itself put the blocks away.
	assert_false(gate.is_revealed())
	for i in gate.block_count:
		assert_false(_block_mesh(gate, i).visible, "Block%d mesh hidden by reset() itself" % i)
	# Collision flips deferred (it may happen inside the physics step); freezing the
	# gate's tick leaves reset()'s own queued disable as the only possible cause.
	gate.set_physics_process(false)
	await wait_physics_frames(2)
	for i in gate.block_count:
		assert_true(_block_col(gate, i).disabled, "Block%d collider off by reset() itself" % i)
		assert_false(_block_mesh(gate, i).is_visible_in_tree(), "Block%d hidden after reset" % i)
	gate.set_physics_process(true)


func test_player_click_on_the_target_activates_a_blocks_gate() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var gate: GateNode = _blocks_station(lab, "BLOCKS-3")["gate"]
	var player: Player = lab.get_node("Player")
	# Camera (head 1.6 m up the body) level with the Target centre, 3 m short of it.
	var eye := gate.global_position + gate.target_offset + Vector3(0.0, 0.0, 3.0)
	player.teleport(eye - Vector3(0.0, 1.6, 0.0), Vector3.FORWARD)
	player.frozen = true
	gate.reveal()
	await wait_physics_frames(2)
	player._activate_gate()
	assert_eq(gate.logic.state, GateLogic.State.OPENING)


## How many of `points`, on the face of `body` that looks along `normal`, the player's camera
## frames with a clear line. The face is checked too: a ray to a top above the eye hits the
## block's own front, and that top is not seen.
func _points_seen(player: Player, body: StaticBody3D, normal: Vector3, points: Array[Vector3]) -> int:
	var camera := player.get_node("Head/Camera") as Camera3D
	var eye := camera.global_position
	var seen := 0
	for point in points:
		var query := PhysicsRayQueryParameters3D.create(eye, point + eye.direction_to(point) * 0.05)
		query.exclude = [player.get_rid()]
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit["collider"] != body or hit["normal"].dot(normal) < 0.99:
			continue
		if camera.is_position_in_frustum(point):
			seen += 1
	return seen


## Centre and four corners (0.05 m in) of the box face at `centre` spanned by half-extents u, v.
func _face_points(centre: Vector3, u: Vector3, v: Vector3) -> Array[Vector3]:
	var points: Array[Vector3] = [centre]
	for corner in [u + v, u - v, v - u, -u - v]:
		points.append(centre + corner)
	return points


func test_blocks_target_is_framed_and_unblocked_the_moment_the_line_reveals_it() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var player: Player = lab.get_node("Player")
	player.frozen = true
	for label in BLOCK_LANES:
		var s := _blocks_station(lab, label)
		var gate: GateNode = s["gate"]
		lab._station = lab.STATIONS.find(s)
		player.teleport(Vector3(gate.position.x, 0.0, s["line_z"] - 0.1), s["face"])
		await wait_physics_frames(3)
		assert_true(gate.is_revealed(), "%s: the line reveals it" % label)
		var target := gate.get_node("Target") as StaticBody3D
		assert_true(target.is_visible_in_tree(), "%s: the Target is drawn" % label)
		var half := gate.target_size / 2.0
		var points := _face_points(target.global_position + Vector3(0.0, 0.0, half.z),
			Vector3(half.x - 0.05, 0.0, 0.0), Vector3(0.0, half.y - 0.05, 0.0))
		assert_eq(_points_seen(player, target, Vector3.BACK, points), 5,
			"%s: Target points seen, eyes level" % label)


func test_every_block_top_is_framed_and_unblocked_from_the_near_lip() -> void:
	var lab: Node3D = load("res://scenes/gate_lab.tscn").instantiate()
	add_child_autofree(lab)
	var player: Player = lab.get_node("Player")
	player.frozen = true
	for label in BLOCK_LANES:
		var gate: GateNode = _blocks_station(lab, label)["gate"]
		gate.reveal()
		gate.try_activate()
		gate.logic.tick(GateLogic.ANIM_DURATION)
		player.teleport(gate.global_position + Vector3(0.0, 0.0, 0.1), Vector3.FORWARD)
		await wait_physics_frames(3)
		var half := gate.block_size / 2.0
		for i in gate.block_count:
			var body := gate.get_node("Block%d" % i) as StaticBody3D
			var points := _face_points(body.global_position + Vector3(0.0, half.y, 0.0),
				Vector3(half.x - 0.05, 0.0, 0.0), Vector3(0.0, 0.0, half.z - 0.05))
			assert_eq(_points_seen(player, body, Vector3.UP, points), 5,
				"%s Block%d top points seen" % [label, i])


func test_a_block_never_activates_the_gate() -> void:
	var gate := _blocks_gate()
	assert_false(gate.try_activate_from(gate.get_node("Block0")))
	assert_eq(gate.logic.state, GateLogic.State.SHUT)


func test_hidden_blocks_gate_hides_its_target_and_rejects_activation() -> void:
	var gate := GateNode.new()
	gate.kind = "blocks"
	gate.start_hidden = true
	add_child_autofree(gate)
	assert_false(gate.get_node("Target").visible)
	assert_false(gate.try_activate_from(gate.get_node("Target")))


func test_illegal_blocks_layout_push_errors_and_builds_no_blocks() -> void:
	var gate := _blocks_gate(5, CourseLaw.FLAT_REACH + 1.0)
	assert_push_error("gap")
	assert_null(gate.get_node_or_null("Block0"))


func test_unknown_kind_push_errors() -> void:
	var gate := GateNode.new()
	gate.kind = "trampoline"
	add_child_autofree(gate)
	assert_push_error("unknown kind")
