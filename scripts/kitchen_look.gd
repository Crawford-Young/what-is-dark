class_name KitchenLook
extends Zone
## Look lab: the dressed 10x kitchen (issue #23), kept to grade the sidecar v2 materials against
## Blender (#24) and to mine at #26's dressing step. Not a place in the game: its 8.5 m barriers
## are hopped at carried speed (#26), so it has no audit baseline and is not in the audit registry.

const SCENE_PATH := "res://scenes/kitchen_look.tscn"
const SIDECAR_PATH := "res://data/course/02-kitchen-look.json"
const DECL_PATH := "res://data/course/02-kitchen-look.declarations.json"
const ART_PATH := "res://assets/course/02-kitchen-look.glb"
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


static func _spec_with(zone: ZoneSpec) -> CourseSpec:
	var spec := Zone.spec_for(zone, DECL_PATH, SCENE_PATH, VOID_START, [])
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
