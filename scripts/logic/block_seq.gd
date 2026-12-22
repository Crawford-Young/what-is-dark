class_name BlockSeq
extends RefCounted
## Pure layout + staggered reveal for the "blocks" gate kind (#17): a Target
## click makes N stepping blocks appear over a void, one by one, racing ahead
## of the rider (owner ruling 2026-12-03, "Staggered (Recommended)").
## Frame = GateNode local: approach along -Z, near lip at z = 0, floor top y = 0.
##
## Layout choice: the void is DERIVED from the sequence, never fitted to it.
## N blocks need N + 1 equal jumps (lip -> block 0 -> ... -> block N-1 -> far
## lip), so void_length() = N * size.z + (N + 1) * gap and the first block's
## near edge sits one gap past the near lip. Every jump is the same gap; no
## lead-in offset is a free parameter.
##
## Reach laws (gap + stride) are FLAT: they price a level jump at RUN_SPEED and
## ignore rise. A step-up lands the rider earlier than a flat jump, so real reach
## over a rising sequence is shorter than these laws assume -- rise-aware reach
## belongs to the 4.1 gate laws.
## Stride law: a rider may take off anywhere on a block (lead t in [0, depth]
## before its far edge) and lands r - t past that edge, so a jump of reach r can
## land on the next block iff gap <= r <= gap + 2 * depth (reach_window()). The
## layout must admit r = FLAT_REACH; a shorter pitch makes every full jump
## overshoot. Only block -> block jumps bind it: the lip jump takes off from the
## approach floor (any lead) and the last jump lands on the landing floor.
## Reveal: block i's threshold is i / N; it is shown while openness is STRICTLY
## above that, so block 0 appears on the first tick after activation, nothing
## shows while SHUT, and every block shows when fully open.

const MAX_GAP := CourseLaw.FLAT_REACH  ## edge-to-edge, m: every jump within flat reach (flat law)
const RISE_APEX_FRACTION := 0.4  ## step-up cap as a fraction of JUMP_APEX: never a perfect jump
const MAX_RISE := RISE_APEX_FRACTION * CourseLaw.JUMP_APEX  ## step-up per block, m (~1.0)
const DEFAULT_SIZE := Vector3(3.0, 1.0, 5.0)  ## one block (x wide, y thick, z deep), m

var count: int
var gap: float
var rise: float
var block_size: Vector3


func _init(n: int, edge_gap: float, step_rise: float = 0.0, size: Vector3 = DEFAULT_SIZE) -> void:
	count = n
	gap = edge_gap
	rise = step_rise
	block_size = size


## Every law the layout breaks; empty when buildable.
func defects() -> PackedStringArray:
	var out := PackedStringArray()
	if count < 1:
		out.append("count %d: needs at least one block" % count)
	if gap <= 0.0 or gap > MAX_GAP + CourseLaw.EPS:
		out.append("gap %.2f m: must be in (0, %.2f] (flat reach)" % [gap, MAX_GAP])
	if count > 1 and reach_window().y < CourseLaw.FLAT_REACH - CourseLaw.EPS:
		out.append("stride: gap + 2 * depth = %.2f m < %.2f m flat reach, every full jump overshoots"
			% [reach_window().y, CourseLaw.FLAT_REACH])
	if rise < 0.0 or rise > MAX_RISE + CourseLaw.EPS:
		out.append("rise %.2f m: must be in [0, %.2f] (%d%% of jump apex)"
			% [rise, MAX_RISE, roundi(RISE_APEX_FRACTION * 100.0)])
	if block_size.x <= 0.0 or block_size.y <= 0.0 or block_size.z <= 0.0:
		out.append("block_size %s: every axis must be positive" % block_size)
	return out


func is_valid() -> bool:
	return defects().is_empty()


## Flat-jump reaches (m) that can land on the next block from some take-off on
## this one: (gap, gap + 2 * depth). A speed fits iff speed * AIRTIME is inside.
func reach_window() -> Vector2:
	return Vector2(gap, gap + 2.0 * block_size.z)


## Flat-jump reaches (m) at which a constant-speed chain that hops on every landing
## clears the whole sequence from the best first take-off. With pitch = gap + depth each
## landing drifts reach - pitch along the block, so the band is
## (gap + depth * N / (N + 1), pitch + depth / (N - 1)); one block has no upper bound.
## A rider who instead walks forward before jumping only needs reach >= gap.
func chain_window() -> Vector2:
	var depth := block_size.z
	var upper := gap + depth + depth / (count - 1) if count > 1 else INF
	return Vector2(gap + depth * count / (count + 1), upper)


## Near lip (z = 0) to far lip, m.
func void_length() -> float:
	return count * block_size.z + (count + 1) * gap


## Block centres, block 0 nearest the lip; block i's top sits at (i + 1) * rise.
func centres() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in count:
		var near_edge := -(gap * (i + 1) + block_size.z * i)
		out.append(Vector3(0.0, rise * (i + 1) - block_size.y / 2.0, near_edge - block_size.z / 2.0))
	return out


## Block i's reveal threshold on GateLogic.openness(): i / N.
func threshold(i: int) -> float:
	return float(i) / count


func shown(i: int, openness: float) -> bool:
	return openness > threshold(i)


## Scale-in progress of block i, 0 -> 1 across its own 1/N slot of openness.
func pop(i: int, openness: float) -> float:
	return clampf((openness - threshold(i)) * count, 0.0, 1.0)
