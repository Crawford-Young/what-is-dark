extends Zone
## The smallest ridable zone: tests/unit/test_zone_smoke.gd builds it from the fixture sidecar.

const SCENE_PATH := "res://tests/fixtures/zone/fixture_zone.tscn"
const SIDECAR_PATH := "res://tests/fixtures/zone/sidecar.json"
const DECL_PATH := "res://tests/fixtures/zone/declarations.json"
const ART_PATH := "res://tests/fixtures/zone/art.tscn"
const VOID_START := -5.0
const FOG_DENSITY_MAX := 0.005
const VOID_SHEET := Vector3(30, 20, 50)
const VOID_SHEET_BELOW := 4.0


func _build_spec() -> CourseSpec:
	var zone := _parse_zone(DECL_PATH)
	var spec := Zone.spec_for(zone, DECL_PATH, SCENE_PATH, VOID_START, [] as Array[String])
	spec.fog_density_max = FOG_DENSITY_MAX
	spec.void_sheet = VOID_SHEET
	spec.void_sheet_below = VOID_SHEET_BELOW
	return spec


func _sidecar_path() -> String:
	return SIDECAR_PATH


func _art_path() -> String:
	return ART_PATH
