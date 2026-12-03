extends GutTest
## Sidecar v2 `materials` + `pattern_frame` (issue #24) -> parsed material records. The schema is
## the issue-#24 comment "Sidecar v2 materials schema": every key required, nothing defaulted,
## `null` the explicit "none", an unknown kind or key a listed error, colours scene-linear.

const FIXTURE := "res://tests/fixtures/zone/sidecar_v2.json"


func _fixture() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))


func _materials() -> Dictionary:
	return _fixture()["materials"]


func _frame() -> Dictionary:
	return _fixture()["pattern_frame"]


func _parse_with(name: String, record: Dictionary) -> MaterialSpec:
	var raw := _materials()
	raw[name] = record
	return MaterialSpec.parse(raw, _frame())


func _record(name: String) -> Dictionary:
	return (_materials()[name] as Dictionary).duplicate(true)


func _joined(spec: MaterialSpec) -> String:
	return "\n".join(spec.errors)


func test_the_fixture_block_parses_clean_with_every_kind() -> void:
	var spec := MaterialSpec.parse(_materials(), _frame())
	assert_eq(spec.errors, [] as Array[String])
	var names := spec.materials.keys()
	names.sort()
	assert_eq(
		names,
		["FloorVinyl", "HoodBulb", "PanBase", "TeaTowel", "WallPaint", "WallTile", "Worktop"]
	)
	var kinds := {}
	for name in spec.materials:
		kinds[spec.materials[name]["pattern"]["kind"]] = true
	for kind in MaterialSpec.PATTERN_KINDS:
		assert_true(kinds.has(kind), "the fixture exercises %s" % kind)


func test_the_pattern_frame_is_parsed_typed() -> void:
	var spec := MaterialSpec.parse(_materials(), _frame())
	assert_eq(spec.origin, Vector3(0, -9, 0))
	assert_eq(spec.axes, ["-x", "z", "y"] as Array[String])


func test_a_malformed_pattern_frame_is_listed() -> void:
	var bad_axes: Array = [["x", "y"], ["x", "x", "z"], ["x", "w", "z"], ["-x", "+z", "y"], "xyz"]
	for axes in bad_axes:
		var spec := MaterialSpec.parse(_materials(), {"origin": [0, 0, 0], "axes": axes})
		assert_string_contains(_joined(spec), "axes", "axes %s" % str(axes))
	var no_origin := MaterialSpec.parse(_materials(), {"axes": ["x", "y", "z"]})
	assert_string_contains(_joined(no_origin), "origin")
	var not_object := MaterialSpec.parse(_materials(), [])
	assert_string_contains(_joined(not_object), "pattern_frame")


func test_colours_stay_scene_linear_verbatim() -> void:
	var spec := MaterialSpec.parse(_materials(), _frame())
	var worktop: Dictionary = spec.materials["Worktop"]
	assert_eq(worktop["pattern"]["base"], Color(0.6, 0.58, 0.54))
	assert_eq(worktop["emission_color"], Color(0.6, 0.58, 0.54))
	var bulb: Dictionary = spec.materials["HoodBulb"]
	assert_eq(bulb["pattern"]["color"], Color(1.0, 0.8, 0.5))
	assert_eq(bulb["emission"], 40.0)
	assert_eq(bulb["practical"], true)


func test_a_record_carries_its_scalars_and_slots_typed() -> void:
	var spec := MaterialSpec.parse(_materials(), _frame())
	var worktop: Dictionary = spec.materials["Worktop"]
	assert_eq(worktop["roughness"], 0.5)
	assert_eq(worktop["coat"], 0.5)
	assert_eq(worktop["coat_roughness"], 0.03)
	assert_eq(worktop["bump"], null)
	var wiped: Dictionary = worktop["roughness_pattern"]
	assert_eq(wiped["kind"], "wiped")
	assert_eq(wiped["stretch"], Vector3(0.35, 0.12, 1.0))
	assert_eq(wiped["from"], Vector2(0.35, 0.7))
	assert_eq(wiped["to"], Vector2(0.03, 0.22))
	assert_eq(wiped["noise"]["distortion"], 2.5)
	assert_eq(
		worktop["detail"],
		{
			"set": "polyhaven/terrazzo_tiles", "scale_m": 20.0, "normal_strength": 0.4,
			"roughness_strength": 0.3,
		}
	)
	var tile: Dictionary = spec.materials["WallTile"]
	assert_eq(tile["bump"], {"strength": 0.25, "distance_m": 1.0})
	assert_eq(tile["pattern"]["plane"], ["Y", "Z"])
	assert_eq(tile["roughness_pattern"], null)
	assert_eq(tile["detail"], null)


func test_an_unknown_pattern_kind_fails_loudly() -> void:
	var record := _record("FloorVinyl")
	record["pattern"]["kind"] = "voronoi"
	var spec := _parse_with("FloorVinyl", record)
	assert_string_contains(_joined(spec), "FloorVinyl")
	assert_string_contains(_joined(spec), "unknown pattern kind \"voronoi\"")
	assert_false(spec.has("FloorVinyl"), "an invalid record is dropped AND reported")


func test_an_unknown_roughness_pattern_kind_fails_loudly() -> void:
	var record := _record("Worktop")
	record["roughness_pattern"]["kind"] = "polished"
	assert_string_contains(
		_joined(_parse_with("Worktop", record)), "unknown roughness pattern kind \"polished\""
	)


func test_a_missing_record_key_is_an_error_not_a_default() -> void:
	for key in MaterialSpec.RECORD_KEYS:
		var record := _record("HoodBulb")
		record.erase(key)
		var spec := _parse_with("HoodBulb", record)
		assert_string_contains(_joined(spec), "missing \"%s\"" % key, key)


func test_an_extra_record_key_is_an_error() -> void:
	var record := _record("HoodBulb")
	record["metalic"] = 1.0
	assert_string_contains(_joined(_parse_with("HoodBulb", record)), "unknown key \"metalic\"")


func test_a_missing_or_extra_pattern_param_is_an_error() -> void:
	var missing := _record("WallTile")
	(missing["pattern"] as Dictionary).erase("grout")
	assert_string_contains(_joined(_parse_with("WallTile", missing)), "missing \"grout\"")
	var extra := _record("WallTile")
	extra["pattern"]["offset"] = 0.5
	assert_string_contains(_joined(_parse_with("WallTile", extra)), "unknown key \"offset\"")
	var noise := _record("WallPaint")
	(noise["pattern"]["noise"] as Dictionary).erase("lacunarity")
	assert_string_contains(_joined(_parse_with("WallPaint", noise)), "missing \"lacunarity\"")


func test_out_of_range_scalars_are_listed() -> void:
	var cases := {
		"roughness": 1.5, "metallic": -0.1, "coat": "half", "coat_roughness": 2,
		"transmission": -1, "emission": -3.0, "memory": 1, "practical": "no",
		"emission_color": [1, -0.1, 0], "pattern": "plain",
	}
	for key in cases:
		var record := _record("HoodBulb")
		record[key] = cases[key]
		var spec := _parse_with("HoodBulb", record)
		assert_string_contains(_joined(spec), key, "%s = %s" % [key, str(cases[key])])


func test_out_of_range_pattern_params_are_listed() -> void:
	var cases := [
		["FloorVinyl", "size_m", 0],
		["FloorVinyl", "color_a", [0.2, 0.19]],
		["TeaTowel", "axis", "W"],
		["TeaTowel", "period_m", -1.2],
		["WallTile", "plane", ["Y", "Y"]],
		["WallTile", "mortar_smooth", 1.5],
		["Worktop", "threshold", 1.2],
		["PanBase", "rings_distortion", -0.4],
	]
	for case in cases:
		var record := _record(case[0])
		record["pattern"][case[1]] = case[2]
		var spec := _parse_with(case[0], record)
		assert_string_contains(_joined(spec), case[1], "%s.%s = %s" % case)


func test_noise_params_are_range_checked() -> void:
	for case in [["detail", 16.0], ["roughness", 1.5], ["scale", 0.0], ["distortion", -1.0]]:
		var record := _record("WallPaint")
		record["pattern"]["noise"][case[0]] = case[1]
		var spec := _parse_with("WallPaint", record)
		assert_string_contains(_joined(spec), case[0], "noise.%s = %s" % case)


func test_mortar_as_wide_as_half_a_tile_is_an_error() -> void:
	var record := _record("WallTile")
	record["pattern"]["mortar_m"] = 0.5
	assert_string_contains(_joined(_parse_with("WallTile", record)), "mortar_m")


func test_a_heat_ring_ending_before_it_starts_is_an_error() -> void:
	var record := _record("PanBase")
	record["pattern"]["heat_to"] = 0.2
	assert_string_contains(_joined(_parse_with("PanBase", record)), "heat_to")


func test_a_wiped_range_must_rise() -> void:
	var record := _record("Worktop")
	record["roughness_pattern"]["from"] = [0.7, 0.35]
	assert_string_contains(_joined(_parse_with("Worktop", record)), "from")
	var to := _record("Worktop")
	to["roughness_pattern"]["to"] = [0.03, 1.5]
	assert_string_contains(_joined(_parse_with("Worktop", to)), "to")


## Blender's bump height is the base pattern's: only `tiles` has one.
func test_a_bump_on_a_pattern_with_no_height_is_an_error() -> void:
	var record := _record("FloorVinyl")
	record["bump"] = {"strength": 0.25, "distance_m": 1.0}
	var spec := _parse_with("FloorVinyl", record)
	assert_string_contains(_joined(spec), "bump")
	assert_string_contains(_joined(spec), "tiles")


func test_a_malformed_bump_is_listed() -> void:
	var record := _record("WallTile")
	record["bump"] = {"strength": 2.0, "distance_m": 0}
	var joined := _joined(_parse_with("WallTile", record))
	assert_string_contains(joined, "strength")
	assert_string_contains(joined, "distance_m")


## Owner ruling (#24): CC0 sets are a normal + roughness detail layer only. No library albedo.
func test_a_detail_albedo_is_refused_by_the_ruling() -> void:
	var record := _record("Worktop")
	record["detail"]["albedo"] = "polyhaven/terrazzo_tiles"
	var joined := _joined(_parse_with("Worktop", record))
	assert_string_contains(joined, "albedo")
	assert_string_contains(joined, "#24")


func test_a_malformed_detail_is_listed() -> void:
	var cases := [["set", ""], ["scale_m", 0], ["normal_strength", 1.5], ["roughness_strength", -1]]
	for case in cases:
		var record := _record("Worktop")
		record["detail"][case[0]] = case[1]
		assert_string_contains(
			_joined(_parse_with("Worktop", record)), case[0], "detail.%s = %s" % case
		)
	var missing := _record("Worktop")
	(missing["detail"] as Dictionary).erase("set")
	assert_string_contains(_joined(_parse_with("Worktop", missing)), "missing \"set\"")


func test_non_object_slots_are_listed() -> void:
	for key in ["roughness_pattern", "bump", "detail"]:
		var record := _record("HoodBulb")
		record[key] = 3
		assert_string_contains(_joined(_parse_with("HoodBulb", record)), key, key)
	var not_object := MaterialSpec.parse({"Broken": 3}, _frame())
	assert_string_contains(_joined(not_object), "Broken")
	var not_block := MaterialSpec.parse([], _frame())
	assert_string_contains(_joined(not_block), "materials must be a JSON object")


func test_an_empty_material_name_is_an_error() -> void:
	assert_string_contains(_joined(_parse_with("", _record("HoodBulb"))), "name")


## An empty name does not hide the record's other defects: all are listed.
func test_an_empty_name_still_lists_the_records_other_defects() -> void:
	var record := _record("HoodBulb")
	record["metallic"] = 7
	var joined := _joined(_parse_with("", record))
	assert_string_contains(joined, "name")
	assert_string_contains(joined, "metallic must be")


## The wiped `to` range needs min < max (the shader clamps into it; GLSL clamp is undefined when min > max); the error
## names why, so the stricter-than-obvious rule is never a mystery.
func test_a_non_rising_wiped_to_range_says_why() -> void:
	var record := _record("Worktop")
	record["roughness_pattern"]["to"] = [0.2, 0.2]
	var joined := _joined(_parse_with("Worktop", record))
	assert_string_contains(joined, "min < max")
	assert_string_contains(joined, "clamp is undefined")


func test_malformed_nested_values_are_listed() -> void:
	var cases := [["stretch", [0.35, 0, 1.0]], ["noise", 3], ["from", "0.35"], ["to", [0.1, "x"]]]
	for case in cases:
		var record := _record("Worktop")
		record["roughness_pattern"][case[0]] = case[1]
		assert_string_contains(
			_joined(_parse_with("Worktop", record)), case[0], "wiped.%s = %s" % case
		)
