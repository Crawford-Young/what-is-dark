extends GutTest
## Sidecar v1 (`data/course/0N-<place>.json`, written by the Blender exporter) + its hand-authored
## declarations file -> box specs and course-spec values. Every defect comes back in `errors`;
## nothing is defaulted or silently skipped, because a dropped box is a hole in the course that no
## later gate can see.


func _box(box_name: String, role: String = "floor") -> Dictionary:
	return {
		"name": box_name, "object": box_name.get_slice("_", 0), "role": role,
		"center": [0, -0.2, -4], "size": [4, 0.4, 8], "solid": true,
	}


func _sidecar() -> Dictionary:
	var eroding := _box("Slab_1")
	eroding["center"] = [3, -0.2, -4]
	eroding["size"] = [2.5, 0.4, 8]
	eroding["erode"] = {"axis": 0, "min": 0.25, "anchor": -1}
	return {
		"version": 1, "place": "09-test", "frame": "godot",
		"boxes": [_box("Slab_0", "marker_floor"), eroding, _box("Wall_0", "ride_wall")],
		"path": [[0, 0, 0], [0, 0, -10], [6, 0, -10]],
		"spawn": [0, 1, 0],
		"markers": [0, 4.5],
		"door_progress": 15.0,
		"fall_y": -6,
		"fall_depth": 6,
	}


func _declarations() -> Dictionary:
	return {"spans": {"Slab_0>Slab_1": {"decl": "bare_run"}}}


func _joined(spec: ZoneSpec) -> String:
	return "\n".join(spec.errors)


func test_a_valid_sidecar_parses_clean() -> void:
	var spec := ZoneSpec.parse(_sidecar(), _declarations())
	assert_eq(spec.errors, [] as Array[String])
	assert_eq(spec.place, "09-test")
	assert_eq(spec.boxes.size(), 3)
	assert_true(spec.has_line)
	assert_eq(spec.markers, [0.0, 4.5] as Array[float])
	assert_eq(spec.door_progress, 15.0)
	assert_eq(spec.fall_y, -6.0)
	assert_eq(spec.fall_depth, 6.0)
	assert_eq(spec.spawn, Vector3(0, 1, 0))
	var line: Array[Vector3] = [Vector3(0, 0, 0), Vector3(0, 0, -10), Vector3(6, 0, -10)]
	assert_eq(spec.path, line)


func test_a_box_carries_typed_geometry_and_its_erosion() -> void:
	var spec := ZoneSpec.parse(_sidecar(), _declarations())
	var eroding: Dictionary = spec.boxes[1]
	assert_eq(eroding["name"], "Slab_1")
	assert_eq(eroding["object"], "Slab")
	assert_eq(eroding["role"], "floor")
	assert_eq(eroding["center"], Vector3(3, -0.2, -4))
	assert_eq(eroding["size"], Vector3(2.5, 0.4, 8))
	assert_eq(eroding["solid"], true)
	assert_eq(eroding["erode"], {"axis": 0, "min": 0.25, "anchor": -1.0})
	assert_eq((spec.boxes[0] as Dictionary)["erode"], {}, "no erode key = a box that never erodes")
	assert_eq(eroding["ride"], true, "no ride key = a box a wall ride may use")


## `no_ride` lips (#26): a chasm or barrier lip says `"ride": false`, and its body joins the
## `no_ride` group, so its side face never carries a wall ride across the gap it guards.
func test_a_lip_box_carries_ride_false() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][1] as Dictionary)["ride"] = false
	var spec := ZoneSpec.parse(sidecar, _declarations())
	assert_eq(spec.errors, [] as Array[String])
	assert_eq((spec.boxes[1] as Dictionary)["ride"], false)


func test_a_ride_flag_that_is_not_a_bool_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][1] as Dictionary)["ride"] = 0
	var spec := ZoneSpec.parse(sidecar, _declarations())
	assert_string_contains(_joined(spec), "Slab_1")
	assert_string_contains(_joined(spec), "ride")
	assert_eq(spec.boxes.size(), 2, "the malformed box is dropped")


## A ride wall exists to be ridden: one tagged no-ride is a contradiction, not a lip.
func test_a_ride_wall_that_may_not_be_ridden_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][2] as Dictionary)["ride"] = false
	var spec := ZoneSpec.parse(sidecar, _declarations())
	assert_string_contains(_joined(spec), "Wall_0")
	assert_string_contains(_joined(spec), "ride_wall")


func test_an_unknown_role_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][2] as Dictionary)["role"] = "trampoline"
	var spec := ZoneSpec.parse(sidecar, _declarations())
	assert_string_contains(_joined(spec), "Wall_0")
	assert_string_contains(_joined(spec), "trampoline")


## The erodable-platform contract: `erode_axis` is 0 (x) or 2 (z). y is never an erosion axis.
func test_a_bad_erode_axis_is_an_error() -> void:
	for axis in [1, 3, "x"]:
		var sidecar := _sidecar()
		(sidecar["boxes"][1]["erode"] as Dictionary)["axis"] = axis
		var spec := ZoneSpec.parse(sidecar, _declarations())
		assert_string_contains(_joined(spec), "axis", "axis %s" % str(axis))


func test_an_anchor_off_the_three_pins_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][1]["erode"] as Dictionary)["anchor"] = 0.5
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, _declarations())), "anchor")


func test_a_plateau_size_outside_the_box_is_an_error() -> void:
	for min_size in [0.0, 2.6]:
		var sidecar := _sidecar()
		(sidecar["boxes"][1]["erode"] as Dictionary)["min"] = min_size
		var spec := ZoneSpec.parse(sidecar, _declarations())
		assert_string_contains(_joined(spec), "min", "min %s" % str(min_size))


## Issue #12's standing law: only a plain floor erodes.
func test_an_eroding_marker_floor_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][1] as Dictionary)["role"] = "marker_floor"
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, _declarations())), "marker_floor")


func test_a_duplicate_box_name_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"] as Array).append(_box("Slab_0"))
	var spec := ZoneSpec.parse(sidecar, _declarations())
	assert_string_contains(_joined(spec), "duplicate")
	assert_string_contains(_joined(spec), "Slab_0")


## The box name becomes the body's node name, and the audit looks roles up by node name. Godot
## rewrites characters a node name cannot hold (Blender's "Cube.001"), so such a box would lose
## its role without a word.
func test_a_box_name_godot_would_rewrite_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][2] as Dictionary)["name"] = "Wall.001"
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, _declarations())), "Wall.001")


func test_a_malformed_vector_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][0] as Dictionary)["size"] = [4, 0.4]
	(sidecar["boxes"][2] as Dictionary)["center"] = "origin"
	var spec := ZoneSpec.parse(sidecar, _declarations())
	assert_string_contains(_joined(spec), "Slab_0")
	assert_string_contains(_joined(spec), "Wall_0")


func test_a_non_positive_size_is_an_error() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][0] as Dictionary)["size"] = [4, 0, 8]
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, _declarations())), "size")


func test_a_missing_box_key_is_an_error_not_a_default() -> void:
	for key in ["name", "object", "role", "center", "size", "solid"]:
		var sidecar := _sidecar()
		(sidecar["boxes"][0] as Dictionary).erase(key)
		var spec := ZoneSpec.parse(sidecar, _declarations())
		assert_string_contains(_joined(spec), key, "missing %s" % key)


func test_an_invalid_box_is_dropped_and_reported() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][2] as Dictionary)["role"] = "trampoline"
	var spec := ZoneSpec.parse(sidecar, _declarations())
	assert_eq(spec.boxes.size(), 2)
	assert_eq(spec.errors.size(), 1, _joined(spec))


func test_the_header_is_checked() -> void:
	var sidecar := _sidecar()
	sidecar["version"] = 3  # 1 and 2 are the known versions (v2: materials, issue #24)
	sidecar["frame"] = "blender"
	var spec := ZoneSpec.parse(sidecar, _declarations())
	assert_string_contains(_joined(spec), "version")
	assert_string_contains(_joined(spec), "frame")


func test_a_non_dictionary_sidecar_is_an_error() -> void:
	assert_string_contains(_joined(ZoneSpec.parse(["not", "a", "sidecar"], {})), "sidecar")


func test_missing_top_level_keys_are_errors_not_defaults() -> void:
	for key in ["boxes", "spawn", "fall_y", "fall_depth", "path", "markers", "place"]:
		var sidecar := _sidecar()
		sidecar.erase(key)
		var spec := ZoneSpec.parse(sidecar, _declarations())
		assert_string_contains(_joined(spec), key, "missing %s" % key)


## The exporter writes the fall depth with the backstop it derives `fall_y` from (#26, user ruling
## "6 m below line"), one number for both; the zone reads it, never a constant of its own.
func test_the_fall_depth_must_be_a_positive_number() -> void:
	for depth in [0, -6, "6"]:
		var sidecar := _sidecar()
		sidecar["fall_depth"] = depth
		var spec := ZoneSpec.parse(sidecar, _declarations())
		assert_string_contains(_joined(spec), "fall_depth", "depth %s" % str(depth))


# --- the line ---------------------------------------------------------------------------------


## The school's sidecar today: it states "no line" with an empty path and no markers, and carries
## no door. That is a legal place (not yet ridable) — but only because the sidecar SAYS so.
func test_a_place_with_no_line_parses_when_it_says_so() -> void:
	var sidecar := _sidecar()
	sidecar["path"] = []
	sidecar["markers"] = []
	sidecar.erase("door_progress")
	var spec := ZoneSpec.parse(sidecar, {})
	assert_eq(spec.errors, [] as Array[String])
	assert_false(spec.has_line)


func test_a_lined_place_without_a_door_is_an_error() -> void:
	var sidecar := _sidecar()
	sidecar.erase("door_progress")
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, _declarations())), "door_progress")


func test_a_door_on_a_place_with_no_line_is_an_error() -> void:
	var sidecar := _sidecar()
	sidecar["path"] = []
	sidecar["markers"] = []
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, {})), "door_progress")


func test_half_a_line_is_an_error() -> void:
	var sidecar := _sidecar()
	sidecar["markers"] = []
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, _declarations())), "markers")
	sidecar = _sidecar()
	sidecar["path"] = []
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, _declarations())), "path")


func test_a_one_point_path_is_an_error() -> void:
	var sidecar := _sidecar()
	sidecar["path"] = [[0, 0, 0]]
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, _declarations())), "path")


# --- declarations -----------------------------------------------------------------------------


## Roles come only from the sidecar: the Blender builder tags each box, so a second role in the
## hand-authored file is a second source of truth that can silently disagree with the first.
func test_a_role_declared_in_both_files_is_an_error() -> void:
	var declarations := _declarations()
	declarations["surfaces"] = {"Slab_1": {"role": "floor"}}
	var spec := ZoneSpec.parse(_sidecar(), declarations)
	assert_string_contains(_joined(spec), "Slab_1")
	assert_string_contains(_joined(spec), "role")


func test_a_declaration_naming_an_unknown_box_is_an_error() -> void:
	var declarations := _declarations()
	declarations["spans"]["Slab_0>Ghost_0"] = {"decl": "bare_run"}
	declarations["surfaces"] = {"Phantom_0": {"width_shrink": true}}
	declarations["floors"] = {"F": {"L": ["Slab_1", "Missing_0"]}}
	var spec := ZoneSpec.parse(_sidecar(), declarations)
	for unknown in ["Ghost_0", "Phantom_0", "Missing_0"]:
		assert_string_contains(_joined(spec), unknown)


## Hand-authored values are type-checked before any cast: a malformed entry is a listed error,
## never a script error that leaves `errors` empty (GUT fails a case on an engine error).
func test_an_erode_record_missing_a_field_is_listed_not_raised() -> void:
	for case in [
		[{"axis": 0, "anchor": -1}, "min"],
		[{"axis": 0, "min": 0.25}, "anchor"],
		[{"axis": 0, "min": "x", "anchor": -1}, "min"],
	]:
		var sidecar := _sidecar()
		(sidecar["boxes"][1] as Dictionary)["erode"] = case[0]
		var spec := ZoneSpec.parse(sidecar, {})
		assert_string_contains(_joined(spec), str(case[1]), str(case[0]))
		assert_eq(spec.boxes.size(), 2, "the malformed box is dropped: %s" % str(case[0]))


func test_a_non_dictionary_surface_entry_is_listed() -> void:
	var declarations := _declarations()
	declarations["surfaces"] = {"Slab_1": 5, "Wall_0": {"role": "ride_wall"}}
	var spec := ZoneSpec.parse(_sidecar(), declarations)
	assert_string_contains(_joined(spec), "surface \"Slab_1\"")
	assert_string_contains(_joined(spec), "Wall_0 declares a role", "the other entries still check")
	assert_false((spec.manifest()["surfaces"]["Slab_1"] as Dictionary).has("5"))


func test_malformed_floor_and_lane_entries_are_listed() -> void:
	var declarations := _declarations()
	declarations["floors"] = {"F": 3, "G": {"L": 4}}
	var spec := ZoneSpec.parse(_sidecar(), declarations)
	assert_string_contains(_joined(spec), "floor \"F\"")
	assert_string_contains(_joined(spec), "lane \"L\"")
	assert_eq(spec.manifest()["floors"], {})


func test_malformed_span_and_landing_band_entries_are_listed() -> void:
	var declarations := _declarations()
	declarations["spans"]["Slab_1>Wall_0"] = "bare_run"
	declarations["landing_bands"] = [{"id": "B"}, 7]
	var spec := ZoneSpec.parse(_sidecar(), declarations)
	assert_string_contains(_joined(spec), "span \"Slab_1>Wall_0\"")
	assert_string_contains(_joined(spec), "landing band 1")
	assert_eq((spec.manifest()["spans"] as Dictionary).keys(), ["Slab_0>Slab_1"])
	assert_eq(spec.manifest()["landing_bands"], [{"id": "B"}])


func test_an_unknown_declarations_key_is_an_error() -> void:
	var declarations := _declarations()
	declarations["roles"] = {}
	assert_string_contains(_joined(ZoneSpec.parse(_sidecar(), declarations)), "roles")


func test_a_non_dictionary_declarations_file_is_an_error() -> void:
	assert_string_contains(_joined(ZoneSpec.parse(_sidecar(), [1, 2])), "declarations")


## The audit's manifest: spans/floors/landing bands from the declarations file, every box's role
## from the sidecar, plus any non-role surface keys the declarations add.
func test_the_manifest_merges_sidecar_roles_into_the_declarations() -> void:
	var declarations := _declarations()
	declarations["surfaces"] = {"Slab_1": {"width_shrink": true}}
	var manifest := ZoneSpec.parse(_sidecar(), declarations).manifest()
	assert_eq(manifest["spans"], {"Slab_0>Slab_1": {"decl": "bare_run"}})
	assert_eq(manifest["surfaces"], {
		"Slab_0": {"role": "marker_floor"},
		"Slab_1": {"role": "floor", "width_shrink": true},
		"Wall_0": {"role": "ride_wall"},
	})
	assert_eq(manifest["floors"], {})
	assert_eq(manifest["landing_bands"], [])


# --- products ---------------------------------------------------------------------------------


func test_eroding_objects_are_the_objects_owning_an_eroding_box() -> void:
	var sidecar := _sidecar()
	var second := _box("Slab_2")
	second["erode"] = {"axis": 2, "min": 4.0, "anchor": 1}
	(sidecar["boxes"] as Array).append(second)
	assert_eq(ZoneSpec.parse(sidecar, {}).eroding_objects(), ["Slab"] as Array[String])


func test_the_course_spec_carries_the_line_and_the_parse_errors() -> void:
	var course := ZoneSpec.parse(_sidecar(), _declarations()).course_spec()
	assert_eq(course.markers, [0.0, 4.5] as Array[float])
	assert_eq(course.door_progress, 15.0)
	assert_eq(course.fall_y, -6.0)
	assert_eq(course.fall_depth, 6.0)
	assert_eq(course.load_errors, [] as Array[String])

	var sidecar := _sidecar()
	sidecar["version"] = 3  # an unknown version: 1 and 2 are known (v2: materials, issue #24)
	var broken := ZoneSpec.parse(sidecar, _declarations()).course_spec()
	assert_eq(broken.load_errors.size(), 1)
	assert_string_contains(broken.validate()[0], "version")


func test_load_reports_a_missing_or_unparsable_file() -> void:
	var spec := ZoneSpec.load_files("res://tests/fixtures/zone/absent.json", "res://nowhere.json")
	assert_string_contains(_joined(spec), "absent.json")
	assert_string_contains(_joined(spec), "nowhere.json")


func test_load_reads_the_fixture_pair() -> void:
	var spec := ZoneSpec.load_files(
		"res://tests/fixtures/zone/sidecar.json", "res://tests/fixtures/zone/declarations.json"
	)
	assert_eq(spec.errors, [] as Array[String])
	assert_gt(spec.boxes.size(), 0)


## The shipped sidecars are the contract's real inputs; all must parse clean against it.
func test_the_shipped_sidecars_parse_clean() -> void:
	for place in ["02-kitchen", "02-kitchen-look"]:
		var kitchen := ZoneSpec.load_files(
			"res://data/course/%s.json" % place, "res://data/course/%s.declarations.json" % place
		)
		assert_eq(kitchen.errors, [] as Array[String], place)
		assert_true(kitchen.has_line, place)
	var school := ZoneSpec.parse(
		JSON.parse_string(FileAccess.get_file_as_string("res://data/course/01-school.json")), {}
	)
	assert_eq(school.errors, [] as Array[String])
	assert_false(school.has_line)


## The look lab's 73 materials: 9 with a pattern, 64 plain colours.
const KITCHEN_PATTERNS := {
	"Worktop": "speckle", "WallTile": "tiles", "WallTileEnd": "tiles", "WallPaint": "mottled",
	"FloorVinyl": "checker", "CalendarPhoto": "stripes", "TeaTowel": "stripes",
	"TeaTowelFlat": "stripes", "PanBase": "pan_base",
}
const KITCHEN_PLAIN := (
	"BlackPlastic BoardWood Book0 Book1 Book2 Book3 BreadBinEnamel Brushed BurnerBrass "
	+ "Carcass Card CardCake CardFlame CardIcing CardInk CastIron Ceiling Crisper DarkGlass "
	+ "Dishcloth Fascia Foil FridgeEnamel FridgeGlow FridgeLiner Gasket GreaseFilter Grille "
	+ "HallDark HallDoor Handle HoodBulb HoodLED JarRed JuiceCarton LightShade ListPaper "
	+ "Magnet0 Magnet1 Magnet2 Magnet3 Magnet4 MilkBottle NightOutside OvenClockLED PanHandle "
	+ "PanNonstick PanOutside Pencil Plinth RackTray RackWire RedPen ShelfGlass Skirting "
	+ "SpineInk Stainless ToasterRed UnitDoor WashingUp Water WhitePlastic WindowFrame "
	+ "WindowPane"
)


func test_the_shipped_kitchen_look_sidecar_is_v2_and_every_record_builds() -> void:
	var path := "res://data/course/02-kitchen-look.json"
	assert_eq(int(JSON.parse_string(FileAccess.get_file_as_string(path))["version"]), 2)
	var spec := ZoneSpec.load_files(
		path, "res://data/course/02-kitchen-look.declarations.json"
	)
	assert_not_null(spec.materials)
	if spec.materials == null:
		return
	assert_eq(spec.materials.errors, [] as Array[String])
	var expected := KITCHEN_PATTERNS.keys() + Array(KITCHEN_PLAIN.split(" "))
	var names := spec.materials.materials.keys()
	expected.sort()
	names.sort()
	assert_eq(expected.size(), 73)
	assert_eq(names, expected)
	for material_name in spec.materials.materials:
		var built := PatternMaterial.build(spec.materials.materials[material_name], spec.materials)
		assert_not_null(built.shader, material_name)
		var kind: String = KITCHEN_PATTERNS.get(material_name, "plain")
		assert_eq(
			built.get_shader_parameter("pattern_kind"), PatternMaterial.PATTERN_IDS[kind], material_name
		)


# --- sidecar v2: materials (issue #24) -------------------------------------------------------

const V2_FIXTURE := "res://tests/fixtures/zone/sidecar_v2.json"
const DECL_FIXTURE := "res://tests/fixtures/zone/declarations.json"


func _v2() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(V2_FIXTURE))


func _v2_box(sidecar: Dictionary, box_name: String) -> Dictionary:
	for box in sidecar["boxes"]:
		if box["name"] == box_name:
			return box
	return {}


func test_the_v2_fixture_loads_clean_with_its_materials() -> void:
	var spec := ZoneSpec.load_files(V2_FIXTURE, DECL_FIXTURE)
	assert_eq(spec.errors, [] as Array[String])
	assert_not_null(spec.materials)
	assert_true(spec.materials.has("Worktop"))
	assert_eq(spec.materials.origin, Vector3(0, -9, 0))
	assert_eq(spec.boxes.size(), 4)


func test_a_v2_box_carries_its_material_name_or_null() -> void:
	var spec := ZoneSpec.parse(_v2(), {})
	assert_eq(spec.errors, [] as Array[String])
	var by_name := {}
	for box in spec.boxes:
		by_name[box["name"]] = box
	assert_eq(by_name["Slab_1"]["material"], "Worktop")
	assert_eq(by_name["Wall_0"]["material"], "WallTile")
	assert_eq(by_name["Leaf_0"]["material"], null, "an explicit collider is never drawn")


## A v1 sidecar loads exactly as before v2 existed: no materials, no box material key.
func test_a_v1_sidecar_loads_exactly_as_before() -> void:
	var spec := ZoneSpec.parse(_sidecar(), _declarations())
	assert_eq(spec.errors, [] as Array[String])
	assert_null(spec.materials, "v1 has no materials block")
	assert_null(spec.fade, "v1 has no fade")
	var keys := (spec.boxes[0] as Dictionary).keys()
	keys.sort()
	assert_eq(keys, ["center", "erode", "name", "object", "ride", "role", "size", "solid"])


func test_v2_keys_on_a_v1_sidecar_are_errors() -> void:
	for key in ["materials", "pattern_frame", "lights", "nodes", "fade", "glare"]:
		var sidecar := _sidecar()
		sidecar[key] = _v2()[key]
		var joined := _joined(ZoneSpec.parse(sidecar, _declarations()))
		assert_string_contains(joined, key, key)
		assert_string_contains(joined, "v1", key)
	var boxed := _sidecar()
	(boxed["boxes"][0] as Dictionary)["material"] = "Worktop"
	assert_string_contains(_joined(ZoneSpec.parse(boxed, _declarations())), "material")


func test_a_v2_sidecar_missing_a_v2_key_is_an_error() -> void:
	for key in ["materials", "pattern_frame", "lights", "nodes", "fade", "glare"]:
		var sidecar := _v2()
		sidecar.erase(key)
		assert_string_contains(_joined(ZoneSpec.parse(sidecar, {})), "missing \"%s\"" % key, key)


## A missing frame and a defect inside the materials are both listed, not one hiding the other.
func test_a_missing_frame_does_not_hide_the_materials_own_defects() -> void:
	var sidecar := _v2()
	sidecar.erase("pattern_frame")
	sidecar["materials"]["HoodBulb"]["metallic"] = 7
	var joined := _joined(ZoneSpec.parse(sidecar, {}))
	assert_string_contains(joined, "pattern_frame")
	assert_string_contains(joined, "metallic")


func test_a_v2_box_missing_its_material_key_is_an_error_not_a_default() -> void:
	var sidecar := _v2()
	_v2_box(sidecar, "Wall_0").erase("material")
	var spec := ZoneSpec.parse(sidecar, {})
	assert_string_contains(_joined(spec), "Wall_0")
	assert_string_contains(_joined(spec), "missing \"material\"")


## Issue #24 Done-when: "an unknown material fails loudly".
func test_a_box_naming_an_unknown_material_fails_loudly() -> void:
	var sidecar := _v2()
	_v2_box(sidecar, "Wall_0")["material"] = "Marble"
	var spec := ZoneSpec.parse(sidecar, {})
	assert_string_contains(_joined(spec), "Wall_0")
	assert_string_contains(_joined(spec), "unknown material \"Marble\"")
	assert_eq(spec.boxes.size(), 3, "the box is dropped AND reported")


func test_a_non_string_material_is_an_error() -> void:
	var sidecar := _v2()
	_v2_box(sidecar, "Wall_0")["material"] = 7
	assert_string_contains(_joined(ZoneSpec.parse(sidecar, {})), "material")


## Godot redraws an eroding box from its record, so it must name the material to draw with.
func test_an_eroding_box_with_no_material_is_an_error() -> void:
	var sidecar := _v2()
	_v2_box(sidecar, "Slab_1")["material"] = null
	var spec := ZoneSpec.parse(sidecar, {})
	assert_string_contains(_joined(spec), "Slab_1")
	assert_string_contains(_joined(spec), "erod")


func test_material_block_defects_surface_in_the_zone_errors() -> void:
	var sidecar := _v2()
	sidecar["materials"]["Worktop"]["pattern"]["kind"] = "voronoi"
	var spec := ZoneSpec.parse(sidecar, {})
	assert_string_contains(_joined(spec), "voronoi")
	assert_string_contains(_joined(spec), "unknown material \"Worktop\"", "its box loses it too")


func test_the_v2_fade_is_parsed_and_its_defects_surface_in_the_zone_errors() -> void:
	var clean := ZoneSpec.parse(_v2(), {})
	assert_not_null(clean.fade)
	assert_eq(clean.fade.lights.size(), 2)
	assert_eq(clean.fade.nodes.size(), 4)
	var sidecar := _v2()
	sidecar["lights"][0]["light_r"] = 2
	sidecar["fade"]["lamp_dim"] = -1
	var joined := _joined(ZoneSpec.parse(sidecar, {}))
	assert_string_contains(joined, "light_r")
	assert_string_contains(joined, "lamp_dim")


func test_a_missing_fade_block_hides_no_defect_in_the_others() -> void:
	var defects := {"lights": "color", "nodes": "gone_at", "fade": "lamp_dim"}
	for absent in defects:
		var sidecar := _v2()
		sidecar["lights"][0]["color"] = "red"
		sidecar["nodes"][0]["gone_at"] = 99
		sidecar["fade"]["lamp_dim"] = -1
		sidecar.erase(absent)
		var joined := _joined(ZoneSpec.parse(sidecar, {}))
		assert_string_contains(joined, "missing \"%s\"" % absent)
		for block in defects:
			if block != absent:
				assert_string_contains(joined, defects[block], "without %s" % absent)


# --- review minors of the materials half (issue #24) ----------------------------------------------


func test_the_version_is_kept_for_the_zone_to_branch_on() -> void:
	assert_eq(ZoneSpec.parse(_sidecar(), {}).version, 1)
	assert_eq(ZoneSpec.parse(_v2(), {}).version, 2)


func test_a_missing_materials_block_hides_no_frame_defect() -> void:
	var sidecar := _v2()
	sidecar.erase("materials")
	sidecar["pattern_frame"]["axes"] = ["-x", "-x", "y"]
	var errors := ZoneSpec.parse(sidecar, {}).errors
	assert_true(errors.any(func(e: String) -> bool: return e.contains("pattern_frame axes")), str(errors))


## `Slab` erodes, so its mesh is stripped and EVERY box of it is redrawn, `Slab_0` included.
func test_a_null_material_on_a_non_eroding_box_of_a_stripped_object_is_a_defect() -> void:
	var sidecar := _v2()
	_v2_box(sidecar, "Slab_0")["material"] = null
	var spec := ZoneSpec.parse(sidecar, {})
	assert_eq(spec.errors.size(), 1, str(spec.errors))
	assert_true(str(spec.errors).contains("Slab_0"), str(spec.errors))
	assert_true(str(spec.errors).contains("material cannot be null"), str(spec.errors))


# --- a rider never stands on a surface the fade can open (issue #24, PR #63 review) ----------------


func _node(sidecar: Dictionary, node_name: String) -> Dictionary:
	for node in sidecar["nodes"]:
		if node["name"] == node_name:
			return node
	return {}


## A box's `solid` and its node's, changed together: only the box's role and ride can then object.
func _with_solid(box_name: String, role: String, ride: Variant, solid: bool) -> Dictionary:
	var sidecar := _v2()
	var box := _v2_box(sidecar, box_name)
	box["role"] = role
	box.erase("ride")
	if ride != null:
		box["ride"] = ride
	box["solid"] = solid
	_node(sidecar, box["object"])["solid"] = solid
	return sidecar


func test_a_box_that_can_carry_a_rider_must_be_solid() -> void:
	for role in ["floor", "marker_floor", "kicker", "surf_ramp", "feed_platform", "obstacle"]:
		for ride in [null, false]:
			var joined := _joined(ZoneSpec.parse(_with_solid("Wall_0", role, ride, false), {}))
			assert_string_contains(joined, "Wall_0: must be solid", "%s, ride %s" % [role, ride])
	for role in ["ride_wall", "prop", "ceiling"]:
		var joined := _joined(ZoneSpec.parse(_with_solid("Wall_0", role, null, false), {}))
		assert_string_contains(joined, "Wall_0: must be solid", "%s can be ridden" % role)


func test_a_box_no_rider_can_use_may_open() -> void:
	for role in ["prop", "ceiling"]:
		var spec := ZoneSpec.parse(_with_solid("Wall_0", role, false, false), {})
		assert_eq(spec.errors, [] as Array[String], role)


func test_a_box_and_its_object_must_agree_on_solid() -> void:
	for box_name in ["Slab_1", "Wall_0"]:
		var sidecar := _v2()
		var box := _v2_box(sidecar, box_name)
		_node(sidecar, box["object"])["solid"] = not box["solid"]
		var joined := _joined(ZoneSpec.parse(sidecar, {}))
		assert_string_contains(joined, "%s: solid is" % box_name)
	var orphan := _v2()
	(orphan["nodes"] as Array).erase(_node(orphan, "Leaf"))
	assert_string_contains(_joined(ZoneSpec.parse(orphan, {})), "Leaf_0: its object Leaf has no node")


## Its collider would stay behind, invisible: the no-ride prop's (Wall) as much as the floor's (Slab).
func test_an_object_with_a_box_is_never_gone() -> void:
	for object in ["Slab", "Wall"]:
		for gone_at in [0, 5]:
			var sidecar := _v2()
			_node(sidecar, object)["gone_at"] = gone_at
			var joined := _joined(ZoneSpec.parse(sidecar, {}))
			assert_string_contains(joined, "%s_0: its object %s is gone at loop" % [object, object])
	var loose := _v2()
	_node(loose, "Backdrop")["gone_at"] = 5
	assert_eq(ZoneSpec.parse(loose, {}).errors, [] as Array[String], "scenery has no collider")


## Glass draws see-through, and nothing a rider can stand on or ride may: a box is a collider whatever
## its role, and a `ride: false` prop still carries feet.
func test_no_box_wears_glass() -> void:
	for box_name in ["Slab_0", "Slab_1", "Wall_0"]:
		var sidecar := _v2()
		var worn: String = _v2_box(sidecar, box_name)["material"]
		sidecar["materials"][worn]["transmission"] = 0.01
		assert_string_contains(
			_joined(ZoneSpec.parse(sidecar, {})), "%s: wears %s, which is glass" % [box_name, worn]
		)
	var loose := _v2()
	loose["materials"]["TeaTowel"]["transmission"] = 1.0
	assert_eq(ZoneSpec.parse(loose, {}).errors, [] as Array[String], "no box wears it")


## The fade is v2's alone, so a v1 box may say what it likes.
func test_a_v1_box_may_be_non_solid() -> void:
	var sidecar := _sidecar()
	(sidecar["boxes"][0] as Dictionary)["solid"] = false
	assert_eq(ZoneSpec.parse(sidecar, _declarations()).errors, [] as Array[String])


func test_no_look_kitchen_box_that_can_carry_a_rider_opens_holes() -> void:
	var raw: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/course/02-kitchen-look.json")
	)
	var open: Array[String] = []
	for box in raw["boxes"]:
		if not box["solid"]:
			open.append(box["name"])
			assert_eq([box["role"], box.get("ride", true)], ["prop", false], box["name"])
	assert_eq(open.size(), 15, "the four room walls' boxes: %s" % [open])
