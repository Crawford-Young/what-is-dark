class_name ErosionLogic
extends RefCounted
## Erosion v3 (phase 3b, ruling #14): the player never erodes — movement
## constants are immutable across loops forever. Pressure is world-side
## instead: a per-loop scale ramping 0→1 as loops accumulate, consumed by
## world systems (the void's shrinking trail target, VoidLogic.trail_target;
## hand-picked platform shrink; fog ramp)
## rather than by scaling the player's own acceleration.

const PLATEAU_LOOP := 5
const FOG_DENSITY_MAX := 0.025  ## the slice's plateau exponential-fog density: ~71% fogged at
## 50 m, ~31% at 15 m — the far course dissolves into the dark, the next landing stays legible.
## It is per metre, so each place states its own (`CourseSpec.fog_density_max`, #26).

## `pinned_axis` search grid: it starts at 2^-40 m, finer than any float32 ulp above ~2e-5 m,
## and stops past 2^-21 of the magnitudes involved — at least 4x the largest float32 ulp they carry
## (ulp(M) <= M * 2^-23).
const PINNED_UNIT_MIN := 1.0 / 1099511627776.0
const PINNED_UNIT_LIMIT := 1.0 / 2097152.0
const F32_EPSILON := 1.0 / 8388608.0  ## 2^-23: float32 ulp of 1.0


static func world_scale(loop: int, plateau_loop: int = PLATEAU_LOOP) -> float:
	return clampf(float(loop) / float(plateau_loop), 0.0, 1.0)


## Size of one box axis at the given world scale. Erosion only ever removes:
## a min_size at or above base_size is treated as "no erosion authored".
static func eroded_size(base_size: float, min_size: float, scale: float) -> float:
	if min_size >= base_size:
		return base_size
	return lerpf(base_size, min_size, clampf(scale, 0.0, 1.0))


## Float32-exact (origin, size) of one eroded axis whose pinned edge stays BIT-identical to
## loop 0 (issue #29). `BoxShape3D.size` and `Node3D.position` are float32: rounding the
## anchored centre and the size independently moved a pinned edge by up to one ulp,
## opening a sub-micron sliver at a seam that a ray cast exactly on it fell through.
##
## The edge E = o0 + a·s0/2 (a = anchor ±1) is exact in float64. Round ONE term onto a
## power-of-two grid and take the other as the exact remainder — h = snap(size/2), o = E − a·h;
## or o = snap(E − a·size/2), h = a·(E − o) — so o + a·h = E holds exactly. The grid starts fine
## and doubles until both terms are float32-exact; carrying the rounding on the half covers the
## case where the origin has the finer ulp, carrying it on the origin the reverse, so the first
## fit misses the requested size by at most ~one ulp of the coarser term (7.6e-6 m below 128 m).
## If E carries bits finer than BOTH final terms can hold (a tiny-magnitude base origin), no
## exact pair exists; the fallback rounds the size UP past the exact remainder, so the edge
## overlaps the seam by under one ulp — never a gap. anchor 0 never moves the centre, so only
## the size is rounded. The size is never negative: when the target size is below about one
## float32 ulp of the origin, the pair that would hold the edge needs a negative size, so that
## pair is skipped and the fallback returns size 0 at the float32-rounded edge — in that degenerate
## case the edge may drift by under one origin ulp (a sliver-thin tile has no width to protect).
static func pinned_axis(
	base_origin: float, base_size: float, size: float, anchor: float
) -> Vector2:
	if anchor == 0.0:
		return Vector2(base_origin, _f32(size))
	var edge := base_origin + anchor * base_size * 0.5
	var half := size * 0.5
	# Past this unit every exact fit is coarser than the terms' own float32 ulps.
	var limit := (absf(edge) + base_size) * PINNED_UNIT_LIMIT
	var unit := PINNED_UNIT_MIN
	while unit <= limit:
		var h := snappedf(half, unit)
		if _f32(h) == h and _f32(edge - anchor * h) == edge - anchor * h:
			return Vector2(edge - anchor * h, h * 2.0)
		var o := snappedf(edge - anchor * half, unit)
		if _f32(o) == o and _f32(anchor * (edge - o)) == anchor * (edge - o) \
				and anchor * (edge - o) >= 0.0:
			return Vector2(o, anchor * (edge - o) * 2.0)
		unit *= 2.0
	# (1 + 2^-23) lifts the exact remainder by at least one float32 ulp, so rounding to nearest
	# can no longer land below it.
	var origin := _f32(edge - anchor * half)
	var remainder := anchor * (edge - origin)
	if remainder < 0.0:
		return Vector2(_f32(edge), 0.0)
	return Vector2(origin, _f32(remainder * 2.0 * (1.0 + F32_EPSILON)))


## Fog at the given world scale, ramping to the place's own plateau density `max_density`.
static func fog_density(scale: float, max_density: float) -> float:
	return max_density * clampf(scale, 0.0, 1.0)


static func _f32(v: float) -> float:
	return PackedFloat32Array([v])[0]
