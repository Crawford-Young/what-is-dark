class_name Kitchen
extends Zone
## Place 2, the kitchen at night (issue #23): a Blender-exported zone. Its constants ARE its
## course spec; the sidecar supplies the line, the boxes and their roles.

const SCENE_PATH := "res://scenes/kitchen.tscn"
const SIDECAR_PATH := "res://data/course/02-kitchen.json"
const DECL_PATH := "res://data/course/02-kitchen.declarations.json"
const ART_PATH := "res://assets/course/02-kitchen.glb"
## The void's head start behind marker 0, metres along the line: the slice's 20 m. Every lap starts
## the void there (`SwallowDirector._loop_respawn`). On the first lap it waits until the rider's
## progress passes `VoidLogic.OPENING_END` (150 m, the rug's end before the barrier); a later lap has
## no such wait. The first leg runs straight from the spawn to z -278, and behind the line's start
## the sheet stands back along its heading, so no turn lies inside the head start.
const VOID_START := -20.0
## Plateau fog per metre (#26, user ruling "0.0025 /m"): a tenth of the slice's, so the 100x room
## is 31 % fogged at 150 m and 71 % at 500 m — the same room proportion as 10x at 0.025.
const FOG_DENSITY_MAX := 0.0025
## The void's sheet, sized for the 100x room (#26: ~400 x 500 m, 240 m ceiling): 1000 m across
## covers the room from a line anywhere in it, 480 m tall reaching 240 m under the line covers
## floor to ceiling from any line height, 500 m deep fills the room behind the face. It never
## blacks out a leg ahead because every leg of the route runs on away from the ones before it
## (-z, then -x, then -z again, never doubling back), so all of the line ahead stays in front of
## the sheet's face.
const VOID_SHEET := Vector3(1000, 480, 500)
const VOID_SHEET_BELOW := 240.0

## The pinned `law:subject` finding set (see `Slice.BASELINE_FINDINGS`). Changing it is a ruling;
## rulings live on issues #23 and #26.
##
## Empty for the 100x greybox, stretch 1 (#26 step 3): three legs (-z, -x, -z), each audited in its
## own frame. The audit sees the two cracks (bare_run, 3.0 m at loop 0 to 7.5 m at plateau), the
## barrier (76 m), the wall ride over it on the cupboard doors, and both junctions. The barrier law
## asks only for the 26.77 m reach at `CourseLaw.TOP_SPEED` on the flat; speed built by circling on
## the rug goes well past that, so `test_kitchen_route.gd` holds the gap to a 15 s run-up instead.
## The 10x keys went with the 10x geometry: no marker floor erodes, and every wall-like box is a
## short run - cupboard doors of 25 m at most behind 1 m recesses, the blocks inside the turns, the
## chair back and its rail, the near wall solid only behind the rug.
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
