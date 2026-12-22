extends GutTest
## BlockSeq (#17): stepping-block layout + staggered reveal for the "blocks" gate kind.
## Frame: approach along -Z, near lip at z = 0, floor top at y = 0.

const TOL := 0.0001
const SIZE := BlockSeq.DEFAULT_SIZE
const SHORT := Vector3(3.0, 1.0, 2.5)  ## the first-ride block: 3 m gap + 2.5 m depth overshoots


func _seq(count: int = 5, gap: float = 3.0, rise: float = 0.0, size: Vector3 = SIZE) -> BlockSeq:
	return BlockSeq.new(count, gap, rise, size)


func test_valid_layout_has_no_defects() -> void:
	assert_eq(_seq().defects(), PackedStringArray())
	assert_true(_seq().is_valid())


func test_gap_at_flat_reach_is_legal_and_beyond_it_is_a_defect() -> void:
	assert_true(_seq(5, CourseLaw.FLAT_REACH).is_valid())
	var seq := _seq(5, CourseLaw.FLAT_REACH + 0.01)
	assert_false(seq.is_valid())
	assert_eq(seq.defects().size(), 1)
	assert_string_contains(seq.defects()[0], "gap")


func test_zero_or_negative_gap_is_a_defect() -> void:
	assert_false(_seq(5, 0.0).is_valid())
	assert_false(_seq(5, -1.0).is_valid())


func test_rise_cap_is_forty_percent_of_jump_apex() -> void:
	assert_almost_eq(BlockSeq.RISE_APEX_FRACTION, 0.4, TOL)
	assert_almost_eq(BlockSeq.MAX_RISE, 0.4 * CourseLaw.JUMP_APEX, TOL)
	assert_true(_seq(5, 3.0, 1.0).is_valid(), "1.0 m step-up is legal")
	var seq := _seq(5, 3.0, 1.01)
	assert_false(seq.is_valid())
	assert_string_contains(seq.defects()[0], "rise")


func test_negative_rise_is_a_defect() -> void:
	assert_false(_seq(5, 3.0, -0.5).is_valid())


func test_count_below_one_is_a_defect() -> void:
	assert_false(_seq(0).is_valid())


func test_non_positive_block_size_is_a_defect() -> void:
	assert_false(_seq(5, 3.0, 0.0, Vector3(3.0, 0.0, 5.0)).is_valid())
	assert_false(_seq(5, 3.0, 0.0, Vector3(-1.0, 1.0, 5.0)).is_valid())


func test_every_defect_is_listed_not_just_the_first() -> void:
	assert_eq(_seq(0, 9.0, 2.0).defects().size(), 3)


# --- stride law: a jump must be able to LAND on the next block ---------------
# Take off with lead t in [0, depth] before a block's far edge and a jump of reach r
# lands r - t past it; that is on the next block iff gap <= r - t <= gap + depth, so
# some take-off lands iff gap <= r <= gap + 2 * depth.


func test_reach_window_spans_gap_to_gap_plus_two_depths() -> void:
	assert_eq(_seq(4, 3.0, 0.0, Vector3(3.0, 1.0, 5.0)).reach_window(), Vector2(3.0, 13.0))
	assert_eq(_seq(3, 5.0, 0.0, Vector3(3.0, 1.0, 4.5)).reach_window(), Vector2(5.0, 14.0))


func test_pitch_a_flat_jump_overshoots_from_any_take_off_is_a_stride_defect() -> void:
	# 3 m gap + 2 * 2.5 m depth = 8 m < 8.31 m flat reach at RUN_SPEED.
	var seq := _seq(5, 3.0, 0.0, SHORT)
	assert_false(seq.is_valid())
	assert_eq(seq.defects().size(), 1, str(seq.defects()))
	assert_string_contains(seq.defects()[0], "stride")


func test_stride_window_reaching_exactly_flat_reach_is_legal() -> void:
	var depth := (CourseLaw.FLAT_REACH - 3.0) / 2.0
	assert_true(_seq(5, 3.0, 0.0, Vector3(3.0, 1.0, depth)).is_valid())
	assert_false(_seq(5, 3.0, 0.0, Vector3(3.0, 1.0, depth - 0.01)).is_valid())


func test_one_block_has_no_block_to_block_jump_to_overshoot() -> void:
	# lip -> block 0 takes off from the approach floor (any lead), block 0 -> far lip
	# lands on the landing floor (any depth): no jump can only overshoot.
	assert_true(_seq(1, 3.0, 0.0, SHORT).is_valid())


func test_default_size_and_gap_satisfy_every_law() -> void:
	assert_true(BlockSeq.new(5, 3.0).is_valid(), str(BlockSeq.new(5, 3.0).defects()))


# --- chain law: constant speed, a hop on every landing, best first take-off ---
# Landing u past a block's near edge and hopping at once lands u + r - (gap + depth) on
# the next; the first landing is free in [0, min(depth, r - gap)].


func test_chain_window_is_gap_plus_n_over_n_plus_one_depths_to_pitch_plus_depth_over_n_minus_one() -> void:
	var w := _seq(3, 6.0, 0.0, Vector3(3.0, 1.0, 8.0)).chain_window()
	assert_almost_eq(w.x, 12.0, TOL, "6 + 8 * 3/4")
	assert_almost_eq(w.y, 18.0, TOL, "14 + 8 / 2")


func test_one_block_chain_has_no_upper_reach() -> void:
	var w := _seq(1, 3.0, 0.0, Vector3(3.0, 1.0, 4.0)).chain_window()
	assert_almost_eq(w.x, 5.0, TOL, "3 + 4 / 2")
	assert_eq(w.y, INF)


## Independent of the formula: try first landings 1 cm apart and hop every one.
func _chain_crosses(seq: BlockSeq, reach: float) -> bool:
	var depth := seq.block_size.z
	var pitch := seq.gap + depth
	var steps := int(floor(minf(depth, reach - seq.gap) * 100.0 + 0.5))
	for step in steps + 1:
		var u := step / 100.0
		var ok := true
		for i in range(1, seq.count):
			u += reach - pitch
			if u < -TOL or u > depth + TOL:
				ok = false
				break
		if ok and u + reach - pitch >= -TOL:  # the last hop clears the far lip
			return true
	return false


func test_chain_window_edges_match_a_hop_by_hop_walk() -> void:
	var checked := 0
	for spec in [[2, 4.0, 6.0], [3, 6.0, 8.0], [4, 3.0, 5.0], [5, 5.0, 6.0]]:
		var seq := _seq(spec[0], spec[1], 0.0, Vector3(3.0, 1.0, spec[2]))
		var w := seq.chain_window()
		for probe in [[w.x + 0.05, true], [w.x - 0.05, false], [w.y - 0.05, true], [w.y + 0.05, false]]:
			assert_eq(_chain_crosses(seq, probe[0]), probe[1], "%s reach %.3f" % [spec, probe[0]])
			checked += 1
	assert_eq(checked, 16, "probe sample count")


# --- layout -------------------------------------------------------------------


func test_void_length_is_blocks_plus_one_more_gap_than_blocks() -> void:
	# N blocks need N + 1 jumps: lip -> block 0 -> ... -> block N-1 -> far lip.
	assert_almost_eq(_seq(4, 3.0, 0.0, Vector3(3.0, 1.0, 5.0)).void_length(), 4 * 5.0 + 5 * 3.0, TOL)
	assert_almost_eq(_seq(3, 5.0, 0.0, Vector3(3.0, 1.0, 4.5)).void_length(), 3 * 4.5 + 4 * 5.0, TOL)


func test_first_block_sits_one_gap_past_the_near_lip() -> void:
	var c: Vector3 = _seq(5, 3.0).centres()[0]
	assert_almost_eq(c.z + SIZE.z / 2.0, -3.0, TOL, "near edge one gap past z = 0")


func test_every_edge_to_edge_gap_equals_the_gap() -> void:
	var seq := _seq(6, 3.0)
	var c := seq.centres()
	assert_eq(c.size(), 6)
	for i in range(1, c.size()):
		var near_far_edge: float = c[i - 1].z - SIZE.z / 2.0
		var next_near_edge: float = c[i].z + SIZE.z / 2.0
		assert_almost_eq(near_far_edge - next_near_edge, 3.0, TOL, "gap before block %d" % i)


func test_last_block_far_edge_plus_gap_lands_on_the_far_lip() -> void:
	var seq := _seq(4, 5.0)
	var last: Vector3 = seq.centres()[3]
	assert_almost_eq(last.z - SIZE.z / 2.0 - 5.0, -seq.void_length(), TOL)


func test_blocks_run_down_the_lane_centre() -> void:
	for c in _seq().centres():
		assert_eq(c.x, 0.0)


func test_flat_sequence_tops_sit_at_floor_height() -> void:
	for c in _seq().centres():
		assert_almost_eq(c.y + SIZE.y / 2.0, 0.0, TOL)


func test_each_block_top_rises_by_rise_over_the_one_before() -> void:
	var c := _seq(5, 3.0, 0.75).centres()
	for i in c.size():
		assert_almost_eq(c[i].y + SIZE.y / 2.0, 0.75 * (i + 1), TOL, "block %d top" % i)


# --- staggered reveal -----------------------------------------------------------


func test_thresholds_are_i_over_n_and_monotonic() -> void:
	var seq := _seq(5)
	for i in 5:
		assert_almost_eq(seq.threshold(i), float(i) / 5.0, TOL)
		if i > 0:
			assert_true(seq.threshold(i) > seq.threshold(i - 1), "threshold %d after %d" % [i, i - 1])


func test_nothing_is_shown_while_shut() -> void:
	var seq := _seq()
	for i in 5:
		assert_false(seq.shown(i, 0.0), "block %d at openness 0" % i)


func test_block_zero_shows_the_instant_opening_starts() -> void:
	var seq := _seq()
	assert_true(seq.shown(0, 0.001))
	assert_false(seq.shown(1, 0.001))


func test_block_shows_only_strictly_past_its_threshold() -> void:
	var seq := _seq()
	assert_false(seq.shown(2, 0.4))
	assert_true(seq.shown(2, 0.4001))


func test_every_block_is_shown_when_fully_open() -> void:
	var seq := _seq()
	for i in 5:
		assert_true(seq.shown(i, 1.0), "block %d at openness 1" % i)


func test_shown_blocks_form_a_prefix_at_any_openness() -> void:
	var seq := _seq(7)
	for step in 101:
		var o := step / 100.0
		var seen_hidden := false
		for i in 7:
			if not seq.shown(i, o):
				seen_hidden = true
			else:
				assert_false(seen_hidden, "block %d shown after a hidden one at %.2f" % [i, o])


func test_pop_runs_zero_to_one_across_the_block_slot() -> void:
	var seq := _seq()  # slot of block 2: openness 0.4 .. 0.6
	assert_almost_eq(seq.pop(2, 0.4), 0.0, TOL)
	assert_almost_eq(seq.pop(2, 0.5), 0.5, TOL)
	assert_almost_eq(seq.pop(2, 0.6), 1.0, TOL)
	assert_almost_eq(seq.pop(2, 0.9), 1.0, TOL, "clamped above")
	assert_almost_eq(seq.pop(2, 0.1), 0.0, TOL, "clamped below")


func test_last_block_is_fully_popped_when_open() -> void:
	assert_almost_eq(_seq().pop(4, 1.0), 1.0, TOL)
