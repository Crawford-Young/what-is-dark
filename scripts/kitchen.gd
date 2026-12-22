class_name Kitchen
extends Zone
## Place 2, the kitchen at night (issue #23): a Blender-exported zone. Its constants ARE its
## course spec; the sidecar supplies the line, the boxes and their roles.

const SCENE_PATH := "res://scenes/kitchen.tscn"
const SIDECAR_PATH := "res://data/course/02-kitchen.json"
const DECL_PATH := "res://data/course/02-kitchen.declarations.json"
const ART_PATH := "res://assets/course/02-kitchen.glb"
## Same 20 m head start behind marker 0 as the slice.
const VOID_START := -20.0
## Plateau fog per metre (#26, user ruling "0.0025 /m"): a tenth of the slice's, so the 100x room
## is 31 % fogged at 150 m and 71 % at 500 m — the same room proportion as 10x at 0.025.
const FOG_DENSITY_MAX := 0.0025
## The void's sheet, sized for the 100x room (#26: ~400 x 500 m, 240 m ceiling): 1000 m across
## covers the room from a line anywhere in it, 480 m tall reaching 240 m under the line covers
## floor to ceiling from any line height, 500 m deep fills the room behind the face.
const VOID_SHEET := Vector3(1000, 480, 500)
const VOID_SHEET_BELOW := 240.0

## The pinned `law:subject` finding set (see `Slice.BASELINE_FINDINGS`). Changing it is a ruling;
## rulings live on issue #23.
##
## The line has five legs since #26's leg frames (−z, +x, −z, −x, −z), audited each in its own
## frame. Sample counts are loop-invariant per leg (box 25 / 20 / 20 / 26 / 71, ray 325 / 80 /
## 165 / 165 / 480): the #23 loop-5 drop is gone, because the wall-aspect test is role-aware
## (#26) and the 0.25 m plateau strips, roled `floor`, stay floors.
const BASELINE_FINDINGS: Array[String] = [
	# User ruling (#23): baselined as a tooling false positive, and it stays one (#25). Each
	# worktop run is a fixed back slab plus an eroding front strip abutting it at |x| 4.0, and the
	# span model pairs boxes by x overlap, so the strip-to-strip span reads the strip's width alone
	# (1.15 m at loop 3). The real landing is strip + slab, >= 5.6 m wide at every loop. #25 tried
	# reading abutting floors as one landing and dropped it: it hid landings that do fail.
	"landing_width:WorktopL0_1>WorktopL1_4",
	# User ruling (#23): the back walls are OPEN from the floor to the uppers' underside behind
	# the R0->R1, R1->R2 and L1->L2 gaps (+-1.05 m: ride-ray reach + capsule radius), so no low
	# wall ride crosses a barrier. The height-blind merge still reads one run per side, bridged
	# by the lintels over the openings and the uppers spanning the gaps (UpperR1, UpperR2,
	# UpperL1), which are kept; the user feel-rides (probe running) whether a high ride across
	# them is reachable. Since #26 the runs are read per leg, either side of each leg's own line
	# (+x 65.50 / 44.86 m, -x 43.00 / 49.00 m; one run per side was 79.3 / 78.5 m).
	"shell_segment:+x",
	"shell_segment:-x",
	# #26: 10× barrier crossable at carried speed; kitchen rebuilt in step 3.
	"barrier_reach:WorktopL1_1>WorktopL2_0",
	# #26: 10× barrier crossable at carried speed; kitchen rebuilt in step 3.
	"barrier_reach:WorktopL1_4>WorktopL2_1",
	# #26: 10× barrier crossable at carried speed; kitchen rebuilt in step 3.
	"barrier_reach:WorktopR0_0>WorktopR1_0",
	# #26: 10× barrier crossable at carried speed; kitchen rebuilt in step 3.
	"barrier_reach:WorktopR0_1>WorktopR1_1",
	# #26: 10× barrier crossable at carried speed; kitchen rebuilt in step 3.
	"barrier_reach:WorktopR1_0>WorktopR2_0",
	# #26: 10× barrier crossable at carried speed; kitchen rebuilt in step 3.
	"barrier_reach:WorktopR1_1>WorktopR2_1",
	# Director ruling (#26): real edge at loop 5 on the 10× kitchen's −x leg (an eroding strip
	# under the marker's tangent offsets); 10× kitchen retired in step 3, the 100× builder keeps
	# marker floors non-eroding. Marker 2 (x −4.5) stands on the −x leg, so its offsets run along
	# x. Only loop 5 reports it: WorktopR1_1 has eroded to x [−4, −3.75] by then, so the +1.0 m
	# offset at x −3.5 is real void. (Loops 1 and 3 used to report a float32 sliver at the
	# WorktopR1_0 | WorktopR1_1 seam as well; #29 closed it.)
	"marker_standable:marker 2",
]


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
