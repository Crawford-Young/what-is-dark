extends GutTest

const SLICE_FOG := ErosionLogic.FOG_DENSITY_MAX


func test_world_scale_zero_at_loop_zero() -> void:
	assert_almost_eq(ErosionLogic.world_scale(0), 0.0, 0.0001)


func test_world_scale_ramps_linearly_to_plateau() -> void:
	assert_almost_eq(ErosionLogic.world_scale(1), 0.2, 0.0001)
	assert_almost_eq(ErosionLogic.world_scale(2), 0.4, 0.0001)
	assert_almost_eq(ErosionLogic.world_scale(4), 0.8, 0.0001)


func test_world_scale_reaches_one_at_plateau_loop() -> void:
	assert_almost_eq(ErosionLogic.world_scale(5), 1.0, 0.0001)


func test_world_scale_clamps_at_one_past_plateau() -> void:
	assert_almost_eq(ErosionLogic.world_scale(9), 1.0, 0.0001)


func test_world_scale_negative_loop_clamps_to_zero() -> void:
	assert_almost_eq(ErosionLogic.world_scale(-3), 0.0, 0.0001)


func test_world_scale_respects_custom_plateau_loop() -> void:
	assert_almost_eq(ErosionLogic.world_scale(1, 2), 0.5, 0.0001)
	assert_almost_eq(ErosionLogic.world_scale(2, 2), 1.0, 0.0001)


func test_eroded_size_returns_base_at_zero_scale() -> void:
	assert_almost_eq(ErosionLogic.eroded_size(14.0, 12.4, 0.0), 14.0, 0.0001)


func test_eroded_size_returns_min_at_full_scale() -> void:
	assert_almost_eq(ErosionLogic.eroded_size(14.0, 12.4, 1.0), 12.4, 0.0001)


func test_eroded_size_interpolates_between_base_and_min() -> void:
	assert_almost_eq(ErosionLogic.eroded_size(14.0, 12.4, 0.5), 13.2, 0.0001)
	assert_almost_eq(ErosionLogic.eroded_size(16.0, 5.0, 0.2), 13.8, 0.0001)


func test_eroded_size_clamps_scale_outside_unit_range() -> void:
	assert_almost_eq(ErosionLogic.eroded_size(14.0, 12.4, -2.0), 14.0, 0.0001)
	assert_almost_eq(ErosionLogic.eroded_size(14.0, 12.4, 3.0), 12.4, 0.0001)


func test_eroded_size_never_grows_a_platform() -> void:
	assert_almost_eq(ErosionLogic.eroded_size(8.0, 8.0, 1.0), 8.0, 0.0001)
	assert_almost_eq(ErosionLogic.eroded_size(8.0, 12.0, 1.0), 8.0, 0.0001)


func test_eroded_size_at_loop_zero_is_shipped_geometry() -> void:
	var scale := ErosionLogic.world_scale(0)
	assert_almost_eq(ErosionLogic.eroded_size(19.0, 18.3, scale), 19.0, 0.0001)
	assert_almost_eq(ErosionLogic.eroded_size(2.5, 1.4, scale), 2.5, 0.0001)


func test_fog_density_is_zero_at_zero_scale() -> void:
	assert_almost_eq(ErosionLogic.fog_density(0.0, SLICE_FOG), 0.0, 0.000001)


func test_fog_density_reaches_max_at_full_scale() -> void:
	assert_almost_eq(ErosionLogic.fog_density(1.0, SLICE_FOG), SLICE_FOG, 0.000001)


func test_fog_density_ramps_linearly() -> void:
	assert_almost_eq(
		ErosionLogic.fog_density(0.4, SLICE_FOG), SLICE_FOG * 0.4, 0.000001
	)


func test_fog_density_clamps_scale_outside_unit_range() -> void:
	assert_almost_eq(ErosionLogic.fog_density(-1.0, SLICE_FOG), 0.0, 0.000001)
	assert_almost_eq(ErosionLogic.fog_density(4.0, SLICE_FOG), SLICE_FOG, 0.000001)


## Per-place fog (#26, user ruling "0.0025 /m"): fog is per metre, so a room ten times the size
## takes a tenth of the density. The place hands in its own plateau maximum.
func test_fog_density_ramps_to_the_places_own_maximum() -> void:
	assert_almost_eq(ErosionLogic.fog_density(1.0, 0.0025), 0.0025, 0.0000001)
	assert_almost_eq(ErosionLogic.fog_density(0.4, 0.0025), 0.001, 0.0000001)
	assert_almost_eq(ErosionLogic.fog_density(3.0, 0.0025), 0.0025, 0.0000001)
	assert_almost_eq(ErosionLogic.fog_density(0.0, 0.0025), 0.0, 0.0000001)


func test_the_slices_fog_maximum_is_unchanged() -> void:
	assert_eq(ErosionLogic.FOG_DENSITY_MAX, 0.025)


# --- pinned_axis: float32 seam fidelity (issue #29) -----------------------------------------------
# Course._erode stores the eroded size and origin into float32 fields. Rounding the two
# independently opens a sub-micron sliver at a seam that must stay bit-identical to loop 0.

const SWEEP_LOOPS := ErosionLogic.PLATEAU_LOOP
const SIZE_TOLERANCE := 0.00001


func _f32(v: float) -> float:
	return PackedFloat32Array([v])[0]


## Dynamic call: a missing `pinned_axis` fails these tests at runtime instead of as a parse error,
## which GUT 9.7.1 swallows (the script is dropped and the run exits 0).
func _pinned(base_origin: float, base_size: float, size: float, anchor: float) -> Vector2:
	var script: GDScript = ErosionLogic
	return script.call("pinned_axis", base_origin, base_size, size, anchor)


## The pinned edge, evaluated exactly (float64) on the stored float32 values.
func _edge(origin: float, size: float, anchor: float) -> float:
	return origin + anchor * size * 0.5


## Concrete reproduction: a 4 m tile, anchor +1, pinned at the seam x = -4 (base origin -6),
## min size 2 m. At loop 1 independent float32 rounding leaves the high edge at -4.000000238.
func test_independent_float32_rounding_moves_the_pinned_edge_reproduction() -> void:
	var size := ErosionLogic.eroded_size(4.0, 2.0, ErosionLogic.world_scale(1))
	var origin := _f32(-6.0 + (4.0 - size) * 0.5)  # the pre-#29 anchored centre
	var edge := _edge(origin, _f32(size), 1.0)
	assert_ne(edge, -4.0, "current approach drifts off the seam: edge=%.12f" % edge)
	assert_almost_eq(edge, -4.000000238419, 0.000000000001)


func test_independent_float32_rounding_moves_the_pinned_edge_at_loop_3() -> void:
	var size := ErosionLogic.eroded_size(4.0, 2.5, ErosionLogic.world_scale(3))
	var origin := _f32(-6.0 + (4.0 - size) * 0.5)  # the pre-#29 anchored centre
	var edge := _edge(origin, _f32(size), 1.0)
	assert_ne(edge, -4.0, "current approach drifts off the seam: edge=%.12f" % edge)


func test_pinned_axis_keeps_the_reproduction_seam_exact() -> void:
	for case in [[2.0, 1], [2.5, 3], [3.0, 1], [3.5, 3]]:
		var size := ErosionLogic.eroded_size(4.0, case[0], ErosionLogic.world_scale(case[1]))
		var pair: Vector2 = _pinned(-6.0, 4.0, size, 1.0)
		assert_eq(_edge(pair.x, pair.y, 1.0), -4.0, "min %s loop %s" % [case[0], case[1]])


func test_pinned_axis_keeps_a_low_pinned_seam_exact() -> void:
	# mirror: anchor -1, base origin -2 (low edge at -4)
	var samples := 0
	for loop in range(SWEEP_LOOPS + 1):
		var size := ErosionLogic.eroded_size(4.0, 2.0, ErosionLogic.world_scale(loop))
		var pair: Vector2 = _pinned(-2.0, 4.0, size, -1.0)
		samples += 1
		assert_eq(_edge(pair.x, pair.y, -1.0), -4.0, "loop %s" % loop)
	assert_eq(samples, SWEEP_LOOPS + 1)


## The sweep: many seams, tile sizes, min sizes, both pinned anchors, loops 0..PLATEAU_LOOP.
func test_pinned_axis_keeps_the_pinned_edge_bit_identical_over_a_sweep() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 29
	var samples := 0
	var misses := 0
	var worst_size_error := 0.0
	for i in 400:
		var anchor := 1.0 if i % 2 == 0 else -1.0
		var base_size := _f32(rng.randf_range(1.0, 20.0))
		var min_size := _f32(base_size * rng.randf_range(0.2, 0.9))
		var seam := _f32(rng.randf_range(-60.0, 60.0))
		var base_origin := _f32(seam - anchor * base_size * 0.5)
		var loop_edge := _edge(base_origin, base_size, anchor)
		for loop in range(SWEEP_LOOPS + 1):
			var size := ErosionLogic.eroded_size(base_size, min_size, ErosionLogic.world_scale(loop))
			var pair: Vector2 = _pinned(base_origin, base_size, size, anchor)
			samples += 1
			if _edge(pair.x, pair.y, anchor) != loop_edge:
				misses += 1
			worst_size_error = maxf(worst_size_error, absf(pair.y - size))
	assert_eq(samples, 400 * (SWEEP_LOOPS + 1), "sweep sample count")
	assert_eq(misses, 0, "pinned edge off its loop-0 value in %s of %s samples" % [misses, samples])
	assert_lt(worst_size_error, SIZE_TOLERANCE, "worst size error over %s samples" % samples)


func test_pinned_axis_size_stays_within_tolerance_of_eroded_size() -> void:
	var size := ErosionLogic.eroded_size(4.0, 2.0, ErosionLogic.world_scale(1))
	var pair: Vector2 = _pinned(-6.0, 4.0, size, 1.0)
	assert_almost_eq(pair.y, size, SIZE_TOLERANCE)


func test_pinned_axis_anchor_zero_is_the_centred_result() -> void:
	var size := ErosionLogic.eroded_size(10.0, 4.0, ErosionLogic.world_scale(2))
	var pair: Vector2 = _pinned(-12.5, 10.0, size, 0.0)
	assert_eq(pair.x, -12.5, "centre never moves")
	assert_eq(pair.y, _f32(size), "size is just the float32 of the eroded size")


func test_pinned_axis_at_loop_zero_returns_the_base_geometry() -> void:
	var pair: Vector2 = _pinned(-6.0, 4.0, 4.0, 1.0)
	assert_eq(pair, Vector2(-6.0, 4.0))


## Fallback: a small base origin (0.3, ulp 2^-25) puts bits on the loop-0 edge (10.3) finer than
## the eroded origin (~1.3, ulp 2^-23) and half-size (9, ulp 2^-20) can carry, so no float32
## pair reproduces it exactly. The edge must then overlap the seam (never a gap) by under one
## float32 ulp of the size, for both pinned sides. Rounding the size to nearest here would fall
## 60 nm short of the seam — the gap this guards against.
func test_pinned_axis_overlaps_the_seam_when_no_exact_pair_exists() -> void:
	for anchor in [1.0, -1.0]:
		var base_origin: float = _f32(0.3) * anchor
		var loop_edge := _edge(base_origin, 20.0, anchor)
		var pair: Vector2 = _pinned(base_origin, 20.0, 18.0, anchor)
		var overlap: float = anchor * (_edge(pair.x, pair.y, anchor) - loop_edge)
		assert_gt(overlap, 0.0, "anchor %s: edge reaches past the seam" % anchor)
		assert_lt(overlap, 0.000002, "anchor %s: by under one ulp of the size" % anchor)
		assert_almost_eq(pair.y, 18.0, SIZE_TOLERANCE)


## Degenerate: a target size below one float32 ulp of the origin (-1590.05, ulp ~1.2e-4) used to
## return a NEGATIVE size. It is now clamped to zero at the rounded edge.
func test_pinned_axis_never_returns_a_negative_size() -> void:
	var samples := 0
	for anchor in [1.0, -1.0]:
		for target in [1.8e-6, 0.0, 5.0e-5, 1.0e-4]:
			var pair: Vector2 = _pinned(-1590.05, 1.26e-4, target, anchor)
			samples += 1
			assert_gte(pair.y, 0.0, "anchor %s target %s -> size %s" % [anchor, target, pair.y])
	assert_eq(samples, 8)


## Size bound at slice magnitudes: origins near z = -1600, both anchors, loops 0..PLATEAU. The edge
## is exact and the size misses the eroded target by at most one float32 ulp of the origin.
func test_pinned_axis_size_error_is_within_one_origin_ulp_at_slice_magnitudes() -> void:
	var samples := 0
	var worst_ratio := 0.0
	for anchor in [1.0, -1.0]:
		for seam_i in 12:
			var seam := _f32(-1560.0 - 7.3 * seam_i)
			for base_size in [6.0, 9.5, 15.0]:
				var base_origin := _f32(seam - anchor * base_size * 0.5)
				var ulp := absf(base_origin) * ErosionLogic.F32_EPSILON
				var loop_edge := _edge(base_origin, base_size, anchor)
				for loop in range(SWEEP_LOOPS + 1):
					var size := ErosionLogic.eroded_size(base_size, base_size * 0.4, ErosionLogic.world_scale(loop))
					var pair: Vector2 = _pinned(base_origin, base_size, size, anchor)
					samples += 1
					assert_eq(_edge(pair.x, pair.y, anchor), loop_edge, "edge a=%s s=%s l=%s" % [anchor, seam, loop])
					assert_lte(absf(pair.y - size), ulp, "size a=%s s=%s l=%s" % [anchor, seam, loop])
					worst_ratio = maxf(worst_ratio, absf(pair.y - size) / ulp)
	assert_eq(samples, 2 * 12 * 3 * (SWEEP_LOOPS + 1), "sample count %s, worst size error %s ulp" % [samples, worst_ratio])
