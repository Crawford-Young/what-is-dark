class_name Kitchen
extends Zone
## Place 2, the kitchen at night (issue #23): a Blender-exported zone. Its constants ARE its
## course spec; the sidecar supplies the line, the boxes and their roles.

const SCENE_PATH := "res://scenes/kitchen.tscn"
const SIDECAR_PATH := "res://data/course/02-kitchen.json"
const DECL_PATH := "res://data/course/02-kitchen.declarations.json"
const ART_PATH := "res://assets/course/02-kitchen.glb"
## The void's head start behind marker 0, metres along the line (#26 step 3, re-derived for the
## 100x route). The pursuit is measured in the rider's units, which the scale never touches: creep
## (6 m/s at your back, 9.6 at plateau) and the rider's speed are both scale-free, so the slice's
## 20 m — 3.3 s at loop 0, 2.1 s at plateau before the dark reaches a rider who never moves — is
## the same grace here. The route's first leg runs 250 m straight from the spawn, so the sheet
## stands back along that one heading and no turn lies inside the head start.
const VOID_START := -20.0
## Plateau fog per metre (#26, user ruling "0.0025 /m"): a tenth of the slice's, so the 100x room
## is 31 % fogged at 150 m and 71 % at 500 m — the same room proportion as 10x at 0.025.
const FOG_DENSITY_MAX := 0.0025
## The void's sheet, sized for the 100x room (#26: ~400 x 500 m, 240 m ceiling): 1000 m across
## covers the room from a line anywhere in it, 480 m tall reaching 240 m under the line covers
## floor to ceiling from any line height, 500 m deep fills the room behind the face. It never
## blacks out a leg ahead because every leg of the route runs on away from the ones before it
## (-z, then -x, then -z again, never doubling back), so all of the line ahead stays in front of
## the sheet's face: a live probe (#26 step 3) stood the sheet at every metre from VOID_START to
## the door and found 0 of 280230 line points ahead, at the feet and at eye height, inside it.
const VOID_SHEET := Vector3(1000, 480, 500)
const VOID_SHEET_BELOW := 240.0

## The pinned `law:subject` finding set (see `Slice.BASELINE_FINDINGS`). Changing it is a ruling;
## rulings live on issues #23 and #26.
##
## Empty for the 100x greybox, stretch 1 (#26 step 3): three legs (−z, −x, −z), audited each in
## its own frame. The audit sees the two cracks (bare_run, 3.0 m at loop 0 to 7.5 m at plateau),
## the barrier (36 m, past the 26.77 m top-speed reach at every loop), the wall ride over it on
## the cupboard doors, and both junctions. The 10x keys are retired with the 10x geometry: the
## barriers are wider than the reach, no marker floor erodes, and every wall-like box is a short
## run — cupboard doors <= 25 m behind 1 m recesses, a spindle chair back, the near wall solid
## only behind the rug. Sample counts are loop-invariant per leg (box 21 / 60 / 48, ray 255 /
## 100 / 10).
const BASELINE_FINDINGS: Array[String] = []


## Static so `just audit kitchen` can resolve the kitchen before its scene is instantiated.
static func spec() -> CourseSpec:
	return _spec_with(ZoneSpec.load_files(SIDECAR_PATH, DECL_PATH))


static func _spec_with(zone: ZoneSpec) -> CourseSpec:
	var spec := Zone.spec_for(zone, DECL_PATH, SCENE_PATH, VOID_START, BASELINE_FINDINGS)
	spec.fog_density_max = FOG_DENSITY_MAX
	spec.void_sheet = VOID_SHEET
	spec.void_sheet_below = VOID_SHEET_BELOW
	return spec


func _build_spec() -> CourseSpec:
	return _spec_with(_parse_zone(DECL_PATH))


func _sidecar_path() -> String:
	return SIDECAR_PATH


func _art_path() -> String:
	return ART_PATH
