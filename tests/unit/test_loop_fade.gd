extends GutTest
## `LoopFade`: what a loop does to a place's lamps, objects and exposure (issue #24). The expected
## values are Blender's own: `fade_reference.json` is what `wid_common.apply_loop` left on a small
## place at each loop, written by `art/course/build/fade_fixture.py` (its header says how to run it).

const REFERENCE := "res://tests/fixtures/zone/fade_reference.json"
## Blender keeps a lamp's watts and a scene's stops in 32-bit floats.
const FLOAT32 := 1e-5

var _blender: Dictionary
var _spec: FadeSpec


func before_all() -> void:
	_blender = JSON.parse_string(FileAccess.get_file_as_string(REFERENCE))
	_spec = FadeSpec.parse(_blender["lights"], _blender["nodes"], _blender["fade"], null)


func _light(light_name: String) -> Dictionary:
	return _spec.lights.filter(func(l: Dictionary) -> bool: return l["name"] == light_name)[0]


func test_the_reference_is_a_clean_place_with_every_loop() -> void:
	assert_eq(_spec.errors, [] as Array[String])
	assert_eq((_blender["loops"] as Array).size(), ErosionLogic.PLATEAU_LOOP + 1)
	assert_eq(_spec.lights.size(), 3)
	assert_eq(_spec.nodes.size(), 8)


func test_every_lamp_burns_and_dies_as_in_blender() -> void:
	for loop in _blender["loops"].size():
		for light in _spec.lights:
			var want: Dictionary = _blender["loops"][loop]["lamps"][light["name"]]
			var what := "%s, loop %d" % [light["name"], loop]
			assert_eq(LoopFade.is_dead(light, _spec.fade, loop), want["hidden"], what)
			var watts := LoopFade.lamp_watts(light, _spec.fade, loop)
			assert_almost_eq(watts, float(want["watts"]), FLOAT32 * float(want["watts"]), what)


func test_every_object_goes_dies_and_gains_as_in_blender() -> void:
	for loop in _blender["loops"].size():
		for node in _spec.nodes:
			var want: Dictionary = _blender["loops"][loop]["nodes"][node["name"]]
			var got := LoopFade.node_state(node, _spec.fade, loop)
			var what := "%s, loop %d" % [node["name"], loop]
			assert_eq(got["hidden"], want["hidden"], what)
			assert_eq(got["dead"], float(want["dead"]), what)
			assert_almost_eq(got["gain"], float(want["gain"]), FLOAT32, what)
			assert_eq(got["solid"], 1.0 if node["name"] == "Solid" else 0.0, what)


## Tonemap exposure multiplies the light; the sidecar's is in stops.
func test_the_exposure_is_blenders_stops_as_a_factor() -> void:
	for loop in _blender["loops"].size():
		var stops: float = _blender["loops"][loop]["exposure_stops"]
		assert_almost_eq(LoopFade.exposure(_spec.fade, loop), pow(2.0, stops), FLOAT32, str(loop))


func test_a_practical_glow_fails_with_the_loops_dead_share() -> void:
	for loop in _blender["loops"].size():
		var left: Dictionary = _blender["loops"][loop]["emission"]
		for name in {"Practical": true, "Glow": false}:
			var u := LoopFade.loop_uniforms(_spec.fade, loop, name == "Practical", false)
			assert_almost_eq(
				u["fade_glow"], float(left[name]) / float(_blender["emission"]), FLOAT32,
				"%s, loop %d" % [name, loop]
			)


## wid_common's tables, by hand at loop 3: a memory material reads the later curve.
func test_the_loops_own_uniforms() -> void:
	assert_eq(LoopFade.loop_uniforms(_spec.fade, 3, false, false), {
		"fade_desat": 0.65, "fade_edge": 6.0, "fade_holes": 0.37, "fade_glow": 1.0,
	})
	assert_eq(LoopFade.loop_uniforms(_spec.fade, 3, true, true), {
		"fade_desat": 0.15, "fade_edge": 6.0, "fade_holes": 0.37, "fade_glow": 0.5,
	})


func test_the_places_uniforms_are_the_sidecars_constants() -> void:
	assert_eq(LoopFade.place_uniforms(_spec.fade, true), {
		"fade_on": true, "fade_memory": true, "fade_core": Vector2(-30, 25),
		"fade_value_dim": 0.35, "fade_emission_dim": 0.4,
		"edge_noise_scale": 0.45, "edge_noise_detail": 6.0, "edge_noise_roughness": 0.65,
		"edge_noise_lacunarity": 2.0, "edge_noise_distortion": 0.0,
		"edge_noise_depth": 4.0, "edge_slope": 3.0, "edge_dark_depth": 4.0, "edge_dark": 0.85,
		"hole_noise_scale": 0.55, "hole_noise_detail": 8.0, "hole_noise_roughness": 0.6,
		"hole_noise_lacunarity": 2.0, "hole_noise_distortion": 0.0,
		"hole_slope": 25.0, "rim_slope": 6.0, "rim_floor": 0.25,
	})
	assert_eq(LoopFade.place_uniforms(_spec.fade, false)["fade_memory"], false)


## The game's loop count never stops; the tables do, at the plateau.
func test_a_loop_past_the_plateau_is_the_plateau_and_one_before_0_is_loop_0() -> void:
	var bulb := _light("Bulb")
	var kept := _light("Kept")
	var gone: Dictionary = _spec.nodes[2]
	for pair in [[6, 5], [400, 5], [-1, 0]]:
		var far: int = pair[0]
		var near: int = pair[1]
		assert_eq(LoopFade.is_dead(bulb, _spec.fade, far), LoopFade.is_dead(bulb, _spec.fade, near))
		assert_eq(
			LoopFade.lamp_watts(kept, _spec.fade, far), LoopFade.lamp_watts(kept, _spec.fade, near)
		)
		assert_eq(
			LoopFade.node_state(gone, _spec.fade, far), LoopFade.node_state(gone, _spec.fade, near)
		)
		assert_eq(LoopFade.exposure(_spec.fade, far), LoopFade.exposure(_spec.fade, near))
		assert_eq(
			LoopFade.loop_uniforms(_spec.fade, far, true, true),
			LoopFade.loop_uniforms(_spec.fade, near, true, true)
		)


# --- the glare --------------------------------------------------------------------------------------


const BLOOM := {"threshold": 1.0, "strength": 0.35, "size": 0.6}


func _levels(glow: Dictionary) -> Array:
	return range(1, 8).map(func(i: int) -> float: return glow["glow_levels/%d" % i])


## Blender's bloom halves the frame while its size share of the shorter side lasts, and mixes every
## halving alike; Godot's glow has levels 1 to 7. The weights were fitted at 450 px.
func test_the_glare_spreads_over_blenders_levels() -> void:
	var small := LoopFade.glow(BLOOM, 1.0, Vector2(800, 450)) # 270 px: 8 halvings, the last 2 faint
	assert_eq(_levels(small), [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0])
	assert_almost_eq(small["glow_intensity"], 0.35 * 6.0 / 8.0, 1e-6)
	var full := LoopFade.glow(BLOOM, 1.0, Vector2(1920, 1080)) # 648 px: 9
	assert_eq(_levels(full), [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0])
	assert_almost_eq(full["glow_intensity"], 0.35 * 7.0 / 9.0, 1e-6)
	var tall := LoopFade.glow(BLOOM, 1.0, Vector2(1080, 1920))
	assert_eq(tall, full, "the shorter side decides")
	var huge := LoopFade.glow(BLOOM, 1.0, Vector2(7680, 4320)) # 2592 px: 11, and Godot has 7
	assert_almost_eq(huge["glow_intensity"], 0.35 * 7.0 / 11.0, 1e-6)
	var narrow := LoopFade.glow({"threshold": 1.0, "strength": 0.35, "size": 0.1}, 1.0, Vector2(800, 450))
	assert_eq(_levels(narrow), [1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0], "45 px: 5 halvings")
	var tiny := LoopFade.glow(BLOOM, 1.0, Vector2(2, 2))
	assert_eq(_levels(tiny), [1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], "never none: Godot would divide by 0")


## Blender's compositor sees the light before the exposure, Godot's glow after it.
func test_the_glares_levels_of_light_follow_the_exposure() -> void:
	var plain := LoopFade.glow(BLOOM, 1.0, Vector2(800, 450))
	var lifted := LoopFade.glow(BLOOM, 1.5, Vector2(800, 450))
	assert_almost_eq(plain["glow_hdr_threshold"], 1.0, 1e-6)
	for key in ["glow_hdr_threshold", "glow_hdr_scale", "glow_hdr_luminance_cap"]:
		assert_almost_eq(lifted[key], 1.5 * plain[key], 1e-4, key)
	assert_eq(lifted["glow_intensity"], plain["glow_intensity"], "a share of the light, not a level")
	var picky := LoopFade.glow({"threshold": 2.0, "strength": 0.35, "size": 0.6}, 1.0, Vector2(800, 450))
	assert_almost_eq(picky["glow_hdr_threshold"], 2.0, 1e-6)
	assert_almost_eq(picky["glow_hdr_scale"], 2.0 * plain["glow_hdr_scale"], 1e-6)


func test_the_glare_is_added_and_a_place_without_one_does_not_glow() -> void:
	var on := LoopFade.glow(BLOOM, 1.0, Vector2(800, 450))
	assert_true(on["glow_enabled"])
	assert_eq(on["glow_blend_mode"], Environment.GLOW_BLEND_MODE_ADDITIVE)
	assert_eq(on["glow_bloom"], 0.0, "nothing under the threshold glows")
	assert_eq(LoopFade.glow({}, 1.0, Vector2(800, 450)), {"glow_enabled": false})
	var known := Environment.new().get_property_list().map(
		func(p: Dictionary) -> String: return p["name"]
	)
	for key in on:
		assert_has(known, key, "a property of Godot's Environment")


# --- the bounced light ------------------------------------------------------------------------------


const HALL := Vector3(20, 20, 80)


func _lit(watts: float, change := {}) -> Dictionary:
	return {
		"name": "L", "kind": "point", "position": Vector3(1, 2, 3), "energy0_w": watts,
		"color": Color(1.0, 0.5, 0.25), "light_r": 1.0, "dominant": false, "radius_m": 0.1,
	}.merged(change, true)


func test_each_living_lamp_bounces_and_a_dead_one_does_not() -> void:
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		var alive := _spec.lights.filter(
			func(l: Dictionary) -> bool: return not LoopFade.is_dead(l, _spec.fade, loop)
		)
		var got := LoopFade.bounce(_spec.lights, _spec.fade, loop, HALL)
		assert_eq(got["bounce_count"], alive.size(), "loop %d" % loop)
		for i in alive.size():
			var at: Vector4 = got["bounce_at"][i]
			assert_almost_eq(Vector3(at.x, at.y, at.z), alive[i]["position"], Vector3.ONE * 1e-5)


## The bounce is the lamps' own light coming back: their colour, and their watts at this loop.
func test_the_bounce_has_the_lamps_colour_and_follows_their_watts() -> void:
	var lamps: Array[Dictionary] = [_lit(1000.0, {"dominant": true}), _lit(500.0)]
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		var light: PackedVector3Array = LoopFade.bounce(lamps, _spec.fade, loop, HALL)["bounce_light"]
		for i in 2:
			var watts := LoopFade.lamp_watts(lamps[i], _spec.fade, loop)
			var want := Vector3(1.0, 0.5, 0.25) * watts * LoopFade.BOUNCE
			assert_almost_eq(light[i], want, Vector3.ONE * 1e-4, "loop %d, lamp %d" % [loop, i])


## A lamp's bounce comes off as much of the room as it lights to white, and half of it at most.
func test_a_strong_lamps_bounce_spreads_over_half_the_room_and_a_weak_ones_stays_by_it() -> void:
	var strong: Array[Dictionary] = [_lit(1e6)]
	assert_almost_eq(LoopFade.bounce(strong, _spec.fade, 0, HALL)["bounce_at"][0].w, 1600.0, 1e-3)
	var weak: Array[Dictionary] = [_lit(4.0 * PI * PI * 25.0)]
	for loop in [0, 5]: # its walls stay where they are while it dims
		var spread: float = LoopFade.bounce(weak, _spec.fade, loop, HALL)["bounce_at"][0].w
		assert_almost_eq(spread, 25.0, 1e-3, "white up to 5 m")


## Watts grow with the square of a place's scale: the same place ten times the size looks the same.
func test_the_bounce_is_the_same_picture_at_any_scale() -> void:
	var small := LoopFade.bounce([_lit(400.0)] as Array[Dictionary], _spec.fade, 0, HALL)
	var big := LoopFade.bounce(
		[_lit(40000.0, {"position": Vector3(10, 20, 30)})] as Array[Dictionary],
		_spec.fade, 0, 10.0 * HALL
	)
	assert_almost_eq(big["bounce_at"][0], 10.0 * small["bounce_at"][0] + Vector4(
		0, 0, 0, 90.0 * small["bounce_at"][0].w
	), Vector4.ONE * 1e-2)
	assert_almost_eq(big["bounce_light"][0], 100.0 * small["bounce_light"][0], Vector3.ONE * 1e-3)


## Mirrored by hand in `bounce.gdshaderinc`.
func test_the_shader_holds_as_many_lamps_as_the_fade_allows() -> void:
	var code := FileAccess.get_file_as_string("res://shaders/bounce.gdshaderinc")
	assert_string_contains(code, "const int BOUNCE_MAX = %d;" % LoopFade.BOUNCE_MAX)
	for array in ["bounce_at", "bounce_light"]:
		assert_string_contains(code, "%s[%d]" % [array, LoopFade.BOUNCE_MAX])


# --- Blender's watts as Godot's energy -------------------------------------------------------------


## A white Lambert floor square under a lamp, Cycles 5.2 (no bounces, no haze): what it reflects.
## In Godot a lamp of energy 1 and decay 2 leaves 1 / d^2 there, less an area lamp's own spread.
func test_watts_become_the_energy_that_lights_a_floor_alike() -> void:
	var cycles_point := 0.15792 # 100 W, 4 m up
	assert_almost_eq(LoopFade.energy("point", 100.0) / 16.0, cycles_point, 0.005 * cycles_point)
	var cycles_area := 0.61837 # 100 W from 1 x 1 m, 4 m up
	var godot_area := 0.0612 # the same lamp at energy 1
	assert_almost_eq(LoopFade.energy("area", 100.0) * godot_area, cycles_area, 0.005 * cycles_area)


func test_energy_is_linear_in_watts() -> void:
	for kind in FadeSpec.LIGHT_KINDS:
		assert_eq(LoopFade.energy(kind, 0.0), 0.0)
		assert_almost_eq(LoopFade.energy(kind, 300.0), 3.0 * LoopFade.energy(kind, 100.0), 1e-9)


## Blender's lamps have no end. Godot's fade out over their range: at `FAINT` it may cut a lamp
## that lights nothing by then, and in a small room it never needs to reach further than the room.
func test_a_lamps_range_ends_where_it_is_faint_or_well_past_the_room() -> void:
	assert_almost_eq(LoopFade.lamp_range(4.0, 1e6), sqrt(4.0 / LoopFade.FAINT), 1e-6)
	assert_almost_eq(LoopFade.lamp_range(1e9, 50.0), 50.0 * LoopFade.ROOMS_REACHED, 1e-6)
	var across := pow(1.0 - pow(1.0 / LoopFade.ROOMS_REACHED, 4.0), 2.0)
	assert_gt(across, 0.95, "a lamp keeps its light across the whole room")
	assert_gt(LoopFade.lamp_range(0.0, 50.0), 0.0, "a lamp of 0 W still needs a legal range")
