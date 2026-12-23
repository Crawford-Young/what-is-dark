extends GutTest
## Sidecar v2 `lights`, `nodes`, `fade` and `glare` (issue #24) -> typed records. Every key is required,
## nothing is defaulted, and every defect is listed.

const FIXTURE := "res://tests/fixtures/zone/sidecar_v2.json"
const COMMON_KEYS := [
	"name", "kind", "position", "energy0_w", "color", "light_r", "dominant",
]
const TABLES := [
	"desat", "mem_desat", "edge_m", "dead", "holes", "dominant_gain", "exposure_lift",
]


func _fixture() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))


func _place(place: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/course/%s.json" % place))


func _parse(raw: Dictionary) -> FadeSpec:
	return FadeSpec.parse(raw["lights"], raw["nodes"], raw["fade"], raw["glare"])


func _joined(raw: Dictionary) -> String:
	return "\n".join(_parse(raw).errors)


func test_the_fixture_parses_clean() -> void:
	var spec := _parse(_fixture())
	assert_eq(spec.errors, [] as Array[String])
	assert_eq(spec.lights.size(), 2)
	assert_eq(spec.nodes.size(), 4)


func test_lamps_are_typed() -> void:
	var spec := _parse(_fixture())
	assert_eq(spec.lights[0], {
		"name": "BackLight", "kind": "area", "position": Vector3(0, 3.9, -19.6),
		"energy0_w": 2000.0, "color": Color(0.56, 0.77, 1.0), "light_r": 1.0, "dominant": true,
		"size_m": Vector2(4.6, 10.0), "direction": Vector3(0, 0, 1), "up": Vector3(0, 1, 0),
	})
	assert_eq(spec.lights[1], {
		"name": "Bulb", "kind": "point", "position": Vector3(-1.5, 6.2, -6.0),
		"energy0_w": 45.0, "color": Color(1.0, 0.5, 0.15), "light_r": 0.4, "dominant": false,
		"radius_m": 0.35,
	})


func test_nodes_are_typed_and_null_stays_the_explicit_none() -> void:
	var spec := _parse(_fixture())
	assert_eq(spec.nodes[0], {
		"name": "Rug", "gone_at": 3, "solid": false, "light_r": null, "dominant": false,
	})
	assert_typeof(spec.nodes[0]["gone_at"], TYPE_INT)
	assert_eq(spec.nodes[1]["gone_at"], null)
	assert_eq(spec.nodes[1]["solid"], true)
	assert_eq(spec.nodes[2]["light_r"], 0.4)
	assert_eq(spec.nodes[2]["dominant"], true)


func test_a_node_may_be_gone_from_loop_0() -> void:
	var raw := _fixture()
	raw["nodes"][0]["gone_at"] = 0
	var spec := _parse(raw)
	assert_eq(spec.errors, [] as Array[String])
	assert_eq(spec.nodes[0]["gone_at"], 0)


func test_the_fade_is_typed() -> void:
	var fade := _parse(_fixture()).fade
	assert_eq(fade["desat"], [0.0, 0.2, 0.45, 0.65, 0.8, 0.9] as Array[float])
	assert_eq(fade["dead"][1], 1.0 / 6.0, "unrounded: a lamp dies on a strict light_r < dead")
	assert_eq(fade["exposure0"], -0.6)
	assert_eq(fade["core_y_m"], Vector2(-25, 5))
	assert_eq(fade["lamp_dim"], 0.3)
	assert_eq(fade["edge_noise_depth_m"], 4.0)
	assert_eq(fade["hole_noise"], {
		"scale": 0.55, "detail": 8.0, "roughness": 0.6, "lacunarity": 2.0, "distortion": 0.0,
	})


func test_a_fade_at_100_times_the_school_keeps_its_own_metres() -> void:
	var raw := _fixture()
	raw["fade"].merge({
		"edge_m": [0.0, 100.0, 300.0, 600.0, 1000.0, 1500.0], "core_y_m": [-4000.0, 1200.0],
		"edge_noise_depth_m": 400.0, "edge_slope": 0.03, "edge_dark_m": 400.0,
	}, true)
	raw["fade"]["edge_noise"]["scale"] = 0.0045
	raw["fade"]["hole_noise"]["scale"] = 0.0055
	var spec := _parse(raw)
	assert_eq("\n".join(spec.errors), "")
	assert_eq(spec.fade["edge_m"], [0.0, 100.0, 300.0, 600.0, 1000.0, 1500.0] as Array[float])
	assert_eq(spec.fade["core_y_m"], Vector2(-4000, 1200))
	assert_eq(spec.fade["edge_noise_depth_m"], 400.0)
	assert_eq(spec.fade["edge_slope"], 0.03)
	assert_eq(spec.fade["edge_dark_m"], 400.0)
	assert_eq(spec.fade["edge_noise"]["scale"], 0.0045)
	assert_eq(spec.fade["hole_noise"]["scale"], 0.0055)


func test_a_missing_key_is_an_error_not_a_default() -> void:
	for index in 2:
		var own: Array = ["size_m", "direction", "up"] if index == 0 else ["radius_m"]
		for key in COMMON_KEYS + own:
			var raw := _fixture()
			(raw["lights"][index] as Dictionary).erase(key)
			assert_string_contains(_joined(raw), key, "light %d without %s" % [index, key])
			assert_eq(_parse(raw).lights.size(), 1, "the lamp is dropped AND reported")
	for key in ["name", "gone_at", "solid", "light_r", "dominant"]:
		var raw := _fixture()
		(raw["nodes"][0] as Dictionary).erase(key)
		assert_string_contains(_joined(raw), "missing \"%s\"" % key)
		assert_eq(_parse(raw).nodes.size(), 3, "the node is dropped AND reported")
	for key in _fixture()["fade"]:
		var raw := _fixture()
		(raw["fade"] as Dictionary).erase(key)
		assert_string_contains(_joined(raw), "missing \"%s\"" % key)


func test_an_unknown_key_is_an_error() -> void:
	var raw := _fixture()
	raw["lights"][1]["size_m"] = [1, 1]
	raw["nodes"][0]["gone"] = 2
	raw["fade"]["fog"] = 0.1
	var joined := _joined(raw)
	assert_string_contains(joined, "light \"Bulb\": unknown key \"size_m\"")
	assert_string_contains(joined, "node \"Rug\": unknown key \"gone\"")
	assert_string_contains(joined, "fade: unknown key \"fog\"")


func test_bad_lamp_values_are_listed() -> void:
	var cases := [
		["name", ""], ["name", 3], ["kind", "sun"], ["position", [0, 1]],
		["energy0_w", -1], ["energy0_w", "2kW"], ["color", [1, -1, 0]], ["light_r", 1.5],
		["light_r", null], ["dominant", 1], ["size_m", [4.6, 0]], ["size_m", 4.6],
		["size_m", [4.6, "x"]], ["direction", [0, 0, 2]], ["direction", "down"], ["up", [0, 0, 0]],
		["up", [0, 0, 1]],
	]
	for case in cases:
		var raw := _fixture()
		raw["lights"][0][case[0]] = case[1]
		assert_string_contains(_joined(raw), case[0], "%s = %s" % case)
		assert_eq(_parse(raw).lights.size(), 1, "%s = %s" % case)
	var bulb := _fixture()
	bulb["lights"][1]["radius_m"] = -0.1
	assert_string_contains(_joined(bulb), "radius_m")


## Without a kind the lamp's own keys are unknowable, but the common ones are still required and a
## key no kind has is still a typo.
func test_a_lamp_of_no_known_kind_still_lists_its_other_defects() -> void:
	for kind in ["sun", ["area"], null, "<absent>"]:
		var raw := _fixture()
		var lamp: Dictionary = raw["lights"][0]
		lamp["kind"] = kind
		if kind is String and kind == "<absent>":
			lamp.erase("kind")
		lamp.erase("position")
		lamp["zzz"] = 1
		var joined := _joined(raw)
		for part in ["kind", "missing \"position\"", "unknown key \"zzz\""]:
			assert_string_contains(joined, part, str(kind))
		for own in ["size_m", "direction", "up"]:
			assert_false(joined.contains("unknown key \"%s\"" % own), "%s: an area lamp's own key" % own)


func test_bad_node_values_are_listed() -> void:
	var cases := [
		["name", ""], ["name", null], ["gone_at", 2.5], ["gone_at", -1], ["gone_at", 6],
		["gone_at", "4"], ["solid", 1], ["light_r", -0.1], ["light_r", "x"], ["dominant", null],
	]
	for case in cases:
		var raw := _fixture()
		raw["nodes"][0][case[0]] = case[1]
		assert_string_contains(_joined(raw), case[0], "%s = %s" % case)
		assert_eq(_parse(raw).nodes.size(), 3, "%s = %s" % case)


func test_a_duplicate_name_is_an_error() -> void:
	var raw := _fixture()
	raw["lights"][1]["name"] = "BackLight"
	raw["nodes"][1]["name"] = "Rug"
	var joined := _joined(raw)
	assert_string_contains(joined, "light \"BackLight\": duplicate name")
	assert_string_contains(joined, "node \"Rug\": duplicate name")


## Godot's importer rewrites a glb name (`.` becomes `_`), so two glb names can land on one node.
func test_names_stay_the_glbs_and_two_that_import_alike_are_an_error() -> void:
	var raw := _fixture()
	raw["nodes"][0]["name"] = "Burner5.7"
	assert_eq(_parse(raw).nodes[0]["name"], "Burner5.7")
	assert_eq(_parse(raw).errors, [] as Array[String])
	raw["nodes"][1]["name"] = "Burner5_7"
	assert_string_contains(_joined(raw), "node \"Burner5_7\": duplicate name")


func test_a_fade_table_needs_one_number_per_loop() -> void:
	for key in TABLES:
		for bad in [[0, 0, 0, 0, 0], [0, 0, 0, 0, 0, "x"], 0.5]:
			var raw := _fixture()
			raw["fade"][key] = bad
			assert_string_contains(_joined(raw), "fade %s" % key, "%s = %s" % [key, str(bad)])
	# The exposure only ever lifts: the eye adapts to a darkening place (`wid_common.py`).
	for case in [
		["desat", 1.2], ["dead", -0.1], ["edge_m", -1.0], ["dominant_gain", 0.0],
		["mem_desat", 1.2], ["holes", 1.2], ["exposure_lift", -0.1],
	]:
		var raw := _fixture()
		raw["fade"][case[0]][5] = case[1]
		assert_string_contains(_joined(raw), "fade %s" % case[0], "%s[5] = %s" % case)


func test_bad_fade_constants_are_listed() -> void:
	var cases := [
		["exposure0", "dark"], ["core_y_m", [5, -25]], ["core_y_m", null], ["lamp_dim", 1.5],
		["value_dim", -0.1], ["value_dim", 1.1], ["emission_dim", 2], ["edge_noise", 3],
		["edge_noise_depth_m", -1],
		["edge_slope", 0], ["edge_dark_m", 0], ["edge_dark", 1.1], ["hole_slope", 0],
		["rim_slope", 0], ["rim_floor", 2],
	]
	for case in cases:
		var raw := _fixture()
		raw["fade"][case[0]] = case[1]
		assert_string_contains(_joined(raw), case[0], "%s = %s" % case)
	var noise := _fixture()
	(noise["fade"]["hole_noise"] as Dictionary).erase("detail")
	noise["fade"]["hole_noise"]["scale"] = 0
	noise["fade"]["hole_noise"]["detale"] = 8
	for part in ["missing \"detail\"", "hole_noise scale", "unknown key \"detale\""]:
		assert_string_contains(_joined(noise), part, "one noise defect hides no other")


## The bounced light is worked out from every lamp at every pixel: past the shader's array the export
## has too many, and dropping one in silence would leave its corner dark.
func test_more_lamps_than_the_shader_can_bounce_is_an_error() -> void:
	var raw := _fixture()
	var lamp: Dictionary = raw["lights"][1]
	raw["lights"] = range(LoopFade.BOUNCE_MAX).map(func(i: int) -> Dictionary:
		return lamp.merged({"name": "Bulb%d" % i}, true)
	)
	assert_eq(_parse(raw).errors, [] as Array[String])
	(raw["lights"] as Array).append(lamp)
	assert_string_contains(_joined(raw), "%d lights" % (LoopFade.BOUNCE_MAX + 1))


func test_the_glare_is_typed_and_null_is_a_place_without_one() -> void:
	var raw := _fixture()
	assert_eq(_parse(raw).glare, {"threshold": 0.9, "strength": 0.4, "size": 0.6})
	raw["glare"] = null
	var spec := _parse(raw)
	assert_eq(spec.errors, [] as Array[String])
	assert_eq(spec.glare, {})


func test_glare_defects_are_listed() -> void:
	for key in ["threshold", "strength", "size"]:
		var raw := _fixture()
		(raw["glare"] as Dictionary).erase(key)
		assert_string_contains(_joined(raw), "glare: missing \"%s\"" % key, key)
	for case in [
		["threshold", -0.1], ["threshold", null], ["strength", 1.1], ["strength", "x"], ["size", 2],
	]:
		var raw := _fixture()
		raw["glare"][case[0]] = case[1]
		assert_string_contains(_joined(raw), "glare %s" % case[0], "%s = %s" % case)
	var typo := _fixture()
	typo["glare"]["sise"] = 0.5
	assert_string_contains(_joined(typo), "glare: unknown key \"sise\"")
	var empty := _fixture()
	empty["glare"] = {}
	assert_string_contains(_joined(empty), "glare: missing \"threshold\"")


## Both kitchens' bloom, as `wid_common.py` builds it and their .blends hold it.
func test_a_places_glare_is_its_blends() -> void:
	for place in ["02-kitchen", "02-kitchen-look"]:
		var glare := _parse(_place(place)).glare
		assert_eq(glare, {"threshold": 1.0, "strength": 0.35, "size": 0.6}, place)


func test_every_defect_is_listed_at_once() -> void:
	var raw := _fixture()
	(raw["lights"][0] as Dictionary).erase("up")
	raw["lights"][0]["color"] = "red"
	raw["nodes"][2]["light_r"] = 7
	(raw["fade"] as Dictionary).erase("dead")
	raw["fade"]["rim_floor"] = 2
	var joined := _joined(raw)
	for part in ["missing \"up\"", "color", "node \"Wall\"", "missing \"dead\"", "rim_floor"]:
		assert_string_contains(joined, part)


func test_a_block_of_the_wrong_type_is_an_error() -> void:
	var joined := "\n".join(FadeSpec.parse({}, "x", [], 3).errors)
	for block in ["lights must be", "nodes must be", "fade must be", "glare must be"]:
		assert_string_contains(joined, block)
	var entries := "\n".join(FadeSpec.parse([3], [null], _fixture()["fade"], null).errors)
	assert_string_contains(entries, "light 0")
	assert_string_contains(entries, "node 0")


## A record names its object as the glb does; Godot's import turns that into `validate_node_name()`
## (the burners' "." becomes "_"). Each must land on exactly one node, and an art mesh with no
## record would silently never fade.
func test_every_node_record_of_a_v2_place_is_one_node_of_its_imported_glb() -> void:
	var renamed_by_import := {
		"02-kitchen": [],
		"02-kitchen-look": [
			"Burner5.7_-14.6", "Burner5.7_-17.4", "Burner7.7_-14.6", "Burner7.7_-17.4",
			"BurnerCap5.7_-14.6", "BurnerCap5.7_-17.4", "BurnerCap7.7_-14.6", "BurnerCap7.7_-17.4",
		],
	}
	for place: String in renamed_by_import:
		var raw := _place(place)
		var spec := _parse(raw)
		assert_eq(spec.errors, [] as Array[String], place)
		assert_eq(spec.nodes.size(), (raw["nodes"] as Array).size(), place)
		assert_gt(spec.nodes.size(), 0, place)
		var art: Node = (load("res://assets/course/%s.glb" % place) as PackedScene).instantiate()
		autofree(art)
		var recorded := {}
		var renamed: Array[String] = []
		for node in spec.nodes:
			var imported: String = (node["name"] as String).validate_node_name()
			recorded[imported] = true
			if imported != node["name"]:
				renamed.append(node["name"])
			var hits := art.find_children(imported, "", true, false).size()
			assert_eq(hits, 1, "%s in %s" % [imported, place])
		assert_eq(renamed, Array(renamed_by_import[place], TYPE_STRING, "", null), place)
		for mesh in art.find_children("*", "MeshInstance3D", true, false):
			assert_true(recorded.has(str(mesh.name)), "%s: %s has a record" % [place, mesh.name])


## The look lab is built at the school's scale and the kitchen at 100 times it: the same fade, with
## its lengths x 100, its per-metre rates / 100 and everything else as it is.
func test_the_kitchens_fade_is_the_look_labs_at_100_times_the_scale() -> void:
	var look := _parse(_place("02-kitchen-look")).fade
	var kitchen := _parse(_place("02-kitchen")).fade
	var scaled := look.duplicate(true)
	scaled["edge_m"] = (look["edge_m"] as Array).map(func(m: float) -> float: return m * 100.0)
	for metres in ["edge_noise_depth_m", "edge_dark_m"]:
		scaled[metres] = look[metres] * 100.0
	scaled["edge_slope"] = look["edge_slope"] / 100.0
	for noise in ["edge_noise", "hole_noise"]:
		scaled[noise]["scale"] = look[noise]["scale"] / 100.0
	# where each room's core lies is the room's own
	scaled.erase("core_y_m")
	for key: String in scaled:
		assert_eq(str(kitchen[key]), str(scaled[key]), key)


# --- the ends of each range -----------------------------------------------------------------------


func test_the_last_loop_is_a_legal_gone_at() -> void:
	var raw := _fixture()
	raw["nodes"][0]["gone_at"] = 5
	assert_eq(_joined(raw), "")
	raw["nodes"][0]["gone_at"] = 6
	assert_string_contains(_joined(raw), "gone_at")


## The export rounds an axis to 6 decimals: that much off unit is legal, a visible lean is not.
func test_an_axis_may_be_off_by_the_exports_rounding_only() -> void:
	var raw := _fixture()
	raw["lights"][0]["direction"] = [0, 0, 1.00005]
	raw["lights"][0]["up"] = [0, 1, 0.00005]
	assert_eq(_joined(raw), "")
	raw["lights"][0]["direction"] = [0, 0, 1.0005]
	assert_string_contains(_joined(raw), "direction must be a unit")
	raw = _fixture()
	raw["lights"][0]["up"] = [0, 0.9999999, 0.0005]
	assert_string_contains(_joined(raw), "square to direction")


func test_a_table_past_the_plateau_or_a_share_above_1_is_an_error() -> void:
	var raw := _fixture()
	(raw["fade"]["edge_m"] as Array).append(20.0)
	assert_string_contains(_joined(raw), "fade edge_m must be 6 numbers")
	raw = _fixture()
	raw["fade"]["dead"][5] = 1.01
	assert_string_contains(_joined(raw), "fade dead")
	raw["fade"]["dead"][5] = 1.0
	assert_eq(_joined(raw), "")


func test_a_defective_fade_key_is_absent_and_the_others_stay() -> void:
	var raw := _fixture()
	raw["fade"]["dead"][2] = "x"
	raw["fade"]["rim_floor"] = 7
	var fade := _parse(raw).fade
	assert_false(fade.has("dead"))
	assert_false(fade.has("rim_floor"))
	assert_eq(fade.size(), FadeSpec.FADE_PARAMS.size() - 2)


## JSON's 1e999 parses to infinity, which passes every `>= 0`.
func test_a_number_that_overflows_is_an_error() -> void:
	var huge := INF
	for key: String in ["energy0_w", "position"]:
		var raw := _fixture()
		raw["lights"][0][key] = huge if key == "energy0_w" else [0, huge, 0]
		assert_string_contains(_joined(raw), key)
	var faded := _fixture()
	faded["fade"]["edge_m"][5] = huge
	assert_string_contains(_joined(faded), "fade edge_m")
