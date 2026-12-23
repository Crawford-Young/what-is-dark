extends GutTest
## Parsed v2 material record -> the uniforms of `course_pattern.gdshader`, or `course_glass.gdshader`
## (issue #24). Both are checked to compile and to declare every uniform the mapping writes; the
## pixels are `just shader-check`'s.

const FIXTURE := "res://tests/fixtures/zone/sidecar_v2.json"
## What the two shaders share: all but how they blend.
const BODY := "res://shaders/course_pattern.gdshaderinc"


func _spec() -> MaterialSpec:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var spec := MaterialSpec.parse(raw["materials"], raw["pattern_frame"])
	assert_eq(spec.errors, [] as Array[String], "the fixture parses clean")
	return spec


func _fade() -> Dictionary:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	return FadeSpec.parse(raw["lights"], raw["nodes"], raw["fade"], raw["glare"]).fade


func _uniforms(name: String) -> Dictionary:
	var spec := _spec()
	return PatternMaterial.uniforms(spec.materials[name], spec)


func _shader_uniforms(path: String) -> Dictionary:
	var shader := load(path) as Shader
	var names := {}
	for u in shader.get_shader_uniform_list():
		names[u["name"]] = u
	return names


## The dummy headless renderer still compiles shaders: a compile error empties the uniform list
## and raises an engine error, which GUT fails the test on.
func test_both_shaders_compile_and_declare_the_same_uniforms() -> void:
	var declared := _shader_uniforms(PatternMaterial.SHADERS["opaque"])
	assert_gt(declared.size(), 0, "a shader that fails to compile declares nothing")
	for name in ["detail_normal_map", "detail_roughness_map"]:
		assert_true(declared.has(name), name)
	assert_eq(_shader_uniforms(PatternMaterial.SHADERS["glass"]), declared)


## Two mappings write the shader: the material's record, and the zone's fade and bounced light
## (`LoopFade`).
func test_every_mapped_uniform_is_declared_by_the_shader_and_vice_versa() -> void:
	var declared := _shader_uniforms(PatternMaterial.SHADERS["opaque"])
	var spec := _spec()
	var fade := _fade()
	var faded := LoopFade.place_uniforms(fade, false)
	faded.merge(LoopFade.loop_uniforms(fade, 0, false, false))
	faded.merge(LoopFade.bounce([], fade, 0, Vector3.ONE))
	for material_name in spec.materials:
		var mapped := PatternMaterial.uniforms(spec.materials[material_name], spec)
		for name in faded:
			assert_false(mapped.has(name), "%s is the fade's alone" % name)
		mapped.merge(faded)
		for name in mapped:
			assert_true(declared.has(name), "%s: %s is a shader uniform" % [material_name, name])
		for name in declared:
			if name not in PatternMaterial.TEXTURE_UNIFORMS:
				assert_true(mapped.has(name), "%s: %s is mapped" % [material_name, name])


## Strength uniforms default to 0, so a material with no detail set needs no texture bound. The
## headless dummy renderer reports no uniform defaults, so the declaration itself is read.
func test_the_detail_strengths_default_to_zero_in_the_shader() -> void:
	var code := FileAccess.get_file_as_string(BODY)
	for name in ["detail_normal_strength", "detail_roughness_strength"]:
		var declared := RegEx.create_from_string(
			"(?m)^uniform float %s = (\\S+);" % name
		).search(code)
		assert_not_null(declared, "%s is declared" % name)
		if declared:
			assert_eq(declared.get_string(1), "0.0", name)


func test_the_pattern_frame_becomes_three_signed_rows_and_an_origin() -> void:
	var u := _uniforms("HoodBulb")
	assert_eq(u["frame_origin"], Vector3(0, -9, 0))
	assert_eq(u["frame_x"], Vector3(-1, 0, 0), "pattern X = Godot -x")
	assert_eq(u["frame_y"], Vector3(0, 0, 1), "pattern Y = Godot z")
	assert_eq(u["frame_z"], Vector3(0, 1, 0), "pattern Z = Godot y")


func test_plain_maps_its_colour_and_the_principled_scalars() -> void:
	var u := _uniforms("HoodBulb")
	assert_eq(u["pattern_kind"], PatternMaterial.PATTERN_IDS["plain"])
	assert_eq(u["color_a"], Vector3(1.0, 0.8, 0.5))
	assert_eq(u["roughness"], 0.5)
	assert_eq(u["rough_kind"], PatternMaterial.ROUGH_NONE)
	assert_eq(u["metallic"], 0.0)
	assert_eq(u["coat"], 0.0)
	assert_eq(u["coat_roughness"], 0.03)
	assert_eq(u["emission"], 40.0)
	assert_eq(u["emission_color"], Vector3(1.0, 0.5, 0.15))
	assert_eq(u["bump_strength"], 0.0, "no bump = zero strength")
	assert_eq(u["detail_normal_strength"], 0.0, "no detail = zero strengths")
	assert_eq(u["detail_roughness_strength"], 0.0)


func test_tiles_map_plane_pitch_mortar_colours_and_bump() -> void:
	var u := _uniforms("WallTile")
	assert_eq(u["pattern_kind"], PatternMaterial.PATTERN_IDS["tiles"])
	assert_eq(u["tile_plane"], Vector2i(1, 2), "plane Y,Z = pattern axes 1, 2")
	assert_eq(u["tile_size"], 1.0)
	assert_eq(u["tile_mortar"], 0.04)
	assert_eq(u["tile_mortar_smooth"], 0.1)
	assert_eq(u["color_a"], Vector3(0.8, 0.8, 0.77))
	assert_eq(u["color_b"], Vector3(0.78, 0.79, 0.76))
	assert_eq(u["color_c"], Vector3(0.42, 0.41, 0.38), "grout")
	assert_eq(u["bump_strength"], 0.25)
	assert_eq(u["bump_distance"], 1.0)


func test_speckle_maps_its_noise_threshold_and_colours() -> void:
	var u := _uniforms("Worktop")
	assert_eq(u["pattern_kind"], PatternMaterial.PATTERN_IDS["speckle"])
	assert_eq(u["noise_scale"], 9.0)
	assert_eq(u["noise_detail"], 4.0)
	assert_eq(u["noise_roughness"], 0.5)
	assert_eq(u["noise_lacunarity"], 2.0)
	assert_eq(u["noise_distortion"], 0.0)
	assert_eq(u["speckle_threshold"], 0.36)
	assert_eq(u["color_a"], Vector3(0.6, 0.58, 0.54), "base")
	assert_eq(u["color_b"], Vector3(0.36, 0.35, 0.33), "fleck")


func test_wiped_maps_its_stretched_noise_and_ranges() -> void:
	var u := _uniforms("Worktop")
	assert_eq(u["rough_kind"], PatternMaterial.ROUGH_IDS["wiped"])
	assert_eq(u["rough_stretch"], Vector3(0.35, 0.12, 1.0))
	assert_eq(u["rough_noise_scale"], 2.0)
	assert_eq(u["rough_noise_detail"], 3.0)
	assert_eq(u["rough_noise_roughness"], 0.5)
	assert_eq(u["rough_noise_lacunarity"], 2.0)
	assert_eq(u["rough_noise_distortion"], 2.5)
	assert_eq(u["rough_from"], Vector2(0.35, 0.7))
	assert_eq(u["rough_to"], Vector2(0.03, 0.22))


func test_detail_maps_scale_and_strengths_but_never_an_albedo() -> void:
	var u := _uniforms("Worktop")
	assert_eq(u["detail_scale"], 20.0)
	assert_eq(u["detail_normal_strength"], 0.4)
	assert_eq(u["detail_roughness_strength"], 0.3)
	for name in u:
		assert_false(str(name).contains("albedo"), "no albedo uniform: %s" % name)


func test_mottled_checker_and_stripes_map_their_params() -> void:
	var paint := _uniforms("WallPaint")
	assert_eq(paint["pattern_kind"], PatternMaterial.PATTERN_IDS["mottled"])
	assert_eq(paint["noise_scale"], 0.25)
	assert_eq(paint["noise_roughness"], 0.65)
	assert_eq(paint["color_b"], Vector3(0.3, 0.25, 0.18), "dark")
	var vinyl := _uniforms("FloorVinyl")
	assert_eq(vinyl["pattern_kind"], PatternMaterial.PATTERN_IDS["checker"])
	assert_eq(vinyl["checker_size"], 3.0)
	assert_eq(vinyl["color_a"], Vector3(0.2, 0.19, 0.17))
	assert_eq(vinyl["color_b"], Vector3(0.11, 0.105, 0.1))
	var towel := _uniforms("TeaTowel")
	assert_eq(towel["pattern_kind"], PatternMaterial.PATTERN_IDS["stripes"])
	assert_eq(towel["stripe_axis"], 2, "pattern Z")
	assert_eq(towel["stripe_period"], 1.2)
	assert_eq(towel["stripe_width"], 0.18)
	assert_eq(towel["color_b"], Vector3(0.1, 0.2, 0.45), "stripe")


func test_pan_base_maps_rings_heat_and_scorch() -> void:
	var u := _uniforms("PanBase")
	assert_eq(u["pattern_kind"], PatternMaterial.PATTERN_IDS["pan_base"])
	assert_eq(u["rings_scale"], 4.0)
	assert_eq(u["rings_distortion"], 0.4)
	assert_eq(u["heat_range"], Vector2(0.35, 0.95))
	assert_eq(u["noise_scale"], 3.0)
	assert_eq(u["color_a"], Vector3(0.66, 0.66, 0.64))
	assert_eq(u["color_b"], Vector3(0.52, 0.52, 0.5))
	assert_eq(u["color_c"], Vector3(0.4, 0.25, 0.12), "scorch")
	assert_eq(u["metallic"], 1.0)


func test_build_returns_a_shader_material_carrying_the_mapping() -> void:
	var spec := _spec()
	var material := PatternMaterial.build(spec.materials["WallTile"], spec)
	assert_eq(material.shader.resource_path, PatternMaterial.SHADERS["opaque"])
	var u := PatternMaterial.uniforms(spec.materials["WallTile"], spec)
	for name in u:
		assert_eq(material.get_shader_parameter(name), u[name], name)


## Blended surfaces cost more and are sorted by object: only what lets light through is one.
func test_a_material_that_transmits_wears_the_glass_shader() -> void:
	var spec := _spec()
	var record: Dictionary = spec.materials["HoodBulb"]
	for transmission in [0.0, 0.3, 1.0]:
		var material := PatternMaterial.build(
			record.merged({"transmission": transmission}, true), spec
		)
		var kind := "opaque" if transmission == 0.0 else "glass"
		assert_eq(material.shader.resource_path, PatternMaterial.SHADERS[kind], str(transmission))
		assert_eq(material.get_shader_parameter("transmission"), transmission)


## `PATTERN_IDS` / `ROUGH_IDS` are mirrored by hand in the shader's `const int KIND_*` /
## `ROUGH_*` lines: renumbering or adding on one side only must fail here.
func test_pattern_and_roughness_ids_match_the_shaders_constants() -> void:
	var source := FileAccess.get_file_as_string(BODY)
	var consts := {}
	var re := RegEx.create_from_string("(?m)^const int (KIND|ROUGH)_([A-Z_]+) = (\\d+);")
	for m in re.search_all(source):
		consts["%s_%s" % [m.get_string(1), m.get_string(2)]] = int(m.get_string(3))
	for name in PatternMaterial.PATTERN_IDS:
		assert_eq(consts.get("KIND_" + name.to_upper(), -1), PatternMaterial.PATTERN_IDS[name], name)
	for name in PatternMaterial.ROUGH_IDS:
		assert_eq(consts.get("ROUGH_" + name.to_upper(), -1), PatternMaterial.ROUGH_IDS[name], name)
	var kinds := 0
	for key in consts:
		kinds += 1 if key.begins_with("KIND_") else 0
	assert_eq(kinds, PatternMaterial.PATTERN_IDS.size(), "no shader kind lacks a mapping id")
	assert_eq(consts.size() - kinds, PatternMaterial.ROUGH_IDS.size(), "nor a roughness kind")


## Godot converts a `Color` from sRGB when it sets a shader parameter, even on a plain vec3 uniform,
## and the sidecar's colours are already linear.
func test_no_uniform_is_a_color() -> void:
	var spec := _spec()
	assert_gt(spec.materials.size(), 0, "no records checked")
	for material_name in spec.materials:
		var mapped := PatternMaterial.uniforms(spec.materials[material_name], spec)
		for name in mapped:
			assert_ne(typeof(mapped[name]), TYPE_COLOR, "%s: %s" % [material_name, name])
