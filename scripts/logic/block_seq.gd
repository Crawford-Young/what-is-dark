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
## Reveal: block i's threshold is i / N; it is shown while openness is STRICTLY
## above that, so block 0 appears on the first tick after activation, nothing
## shows while SHUT, and every block shows when fully open.

const MAX_GAP := CourseLaw.FLAT_REACH  ## edge-to-edge, m: every jump within flat reach
const MAX_RISE := 0.4 * CourseLaw.JUMP_APEX  ## step-up per block, m (~1.0): never a perfect jump

var count: int
var gap: float
var rise: float
var block_size: Vector3


func _init(n: int, edge_gap: float, step_rise: float = 0.0, size: Vector3 = Vector3(3.0, 1.0, 2.5)) -> void:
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
	if rise < 0.0 or rise > MAX_RISE + CourseLaw.EPS:
		out.append("rise %.2f m: must be in [0, %.2f] (40%% of jump apex)" % [rise, MAX_RISE])
	if block_size.x <= 0.0 or block_size.y <= 0.0 or block_size.z <= 0.0:
		out.append("block_size %s: every axis must be positive" % block_size)
	return out


func is_valid() -> bool:
	return defects().is_empty()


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


## Per-block reveal thresholds on GateLogic.openness(): i / N.
func thresholds() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for i in count:
		out.append(float(i) / count)
	return out


func shown(i: int, openness: float) -> bool:
	return openness > float(i) / count


## Scale-in progress of block i, 0 -> 1 across its own 1/N slot of openness.
func pop(i: int, openness: float) -> float:
	return clampf((openness - float(i) / count) * count, 0.0, 1.0)
