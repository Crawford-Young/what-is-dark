extends GutTest
## A v2 zone's lamps and per-loop fade (issue #24): the scene half, which only puts `LoopFade`'s
## answers where they belong. The answers themselves are `test_loop_fade.gd`'s, the pixels
## `just shader-check`'s.

const FixtureZoneV2 := preload("res://tests/fixtures/zone/fixture_zone_v2.gd")
const FIXTURE := "res://tests/fixtures/zone/fixture_zone.tscn"
const FIXTURE_V2 := "res://tests/fixtures/zone/fixture_zone_v2.tscn"
const DECLARATIONS := "res://tests/fixtures/zone/declarations.json"
const PER_OBJECT := ["solid", "dead", "gain"]
const LOOK_KITCHEN := "res://scenes/kitchen_look.tscn"
const GREYBOX := "res://scenes/kitchen.tscn"
## What the fixture's boxes span.
const ROOM := Vector3(5.2, 6, 24)


func after_each() -> void:
	FixtureZoneV2.art = FixtureZoneV2.ART
	FixtureZoneV2.sidecar = FixtureZoneV2.SIDECAR_V2_PATH


func _zone(scene := FIXTURE_V2) -> Zone:
	var zone := load(scene).instantiate() as Zone
	add_child_autofree(zone)
	await wait_physics_frames(1)
	zone.set_physics_process(false)
	return zone


func _spec() -> FadeSpec:
	return ZoneSpec.load_files(FixtureZoneV2.SIDECAR_V2_PATH, DECLARATIONS).fade


func _at_loop(zone: Zone, loop: int) -> void:
	zone.loop_logic.loop_count = loop
	zone.apply_erosion()


func _art(zone: Zone, node_name: String) -> MeshInstance3D:
	return zone.get_node(Zone.ART_NODE).find_child(node_name, true, false) as MeshInstance3D


func _lamp(zone: Zone, lamp_name: String) -> Light3D:
	return zone.get_node_or_null("Lamps/" + lamp_name) as Light3D


## Every pattern material drawn, by its record's name: an art surface's imported material, a redrawn
## box's own record.
func _materials(zone: Zone) -> Dictionary[String, ShaderMaterial]:
	var found: Dictionary[String, ShaderMaterial] = {}
	for node in zone.get_node(Zone.ART_NODE).find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		for i in mesh.get_surface_override_material_count():
			_keep_pattern(found, mesh.mesh.surface_get_material(i), mesh.get_active_material(i))
	for body in zone.get_node(Zone.PLAY_NODE).get_children():
		var mesh := body.get_node_or_null("Mesh") as MeshInstance3D
		if mesh:
			for box in zone._zone.boxes:
				if box["name"] == String(body.name):
					var material := (mesh.mesh as BoxMesh).material as ShaderMaterial
					found[box["material"]] = material
	return found


func _keep_pattern(
	found: Dictionary[String, ShaderMaterial], imported: Material, worn: Material
) -> void:
	var pattern := worn as ShaderMaterial
	if pattern and pattern.shader.resource_path in PatternMaterial.SHADERS.values():
		found[imported.resource_name] = pattern


## The meshes that draw a sidecar object: its art, or the boxes redrawn for a stripped one.
func _drawn(zone: Zone, object: String) -> Array[MeshInstance3D]:
	var art := _art(zone, object)
	if art:
		return [art]
	var meshes: Array[MeshInstance3D] = []
	for box in zone._zone.boxes:
		if box["object"] == object:
			meshes.append(zone.get_node("%s/%s/Mesh" % [Zone.PLAY_NODE, box["name"]]))
	return meshes


## Everything a loop may change, by node path: two equal snapshots draw the same picture.
func _snapshot(zone: Zone) -> Dictionary:
	var out := {}
	for node in zone.find_children("*", "VisualInstance3D", true, false):
		var at := str(zone.get_path_to(node))
		var seen := [node.visible, node.layers, node.transform]
		if node is Light3D:
			seen.append_array([node.light_energy, node.light_color, node.shadow_enabled])
		if node is MeshInstance3D:
			for key in PER_OBJECT + ["solid_above"]:
				seen.append(node.get_instance_shader_parameter(key))
			seen.append(node.mesh.get_aabb())
			for i in node.get_surface_override_material_count():
				var material := node.get_active_material(i) as ShaderMaterial
				if material:
					for u in material.shader.get_shader_uniform_list():
						seen.append(material.get_shader_parameter(u["name"]))
		out[at] = seen
	var env := (zone.get_node("WorldEnvironment") as WorldEnvironment).environment
	out["env"] = [env.tonemap_mode, env.tonemap_exposure, env.fog_enabled, env.fog_density]
	return out


func test_every_lamp_in_the_sidecar_stands_in_the_zone() -> void:
	var zone := await _zone()
	var lights := _spec().lights
	assert_eq(lights.size(), 2, "the fixture's area lamp and point lamp")
	assert_eq(zone.get_node("Lamps").get_child_count(), lights.size())
	for light in lights:
		var lamp := _lamp(zone, light["name"])
		assert_not_null(lamp, light["name"])
		assert_almost_eq(lamp.global_position, light["position"], Vector3.ONE * 1e-5)
		# Godot takes a light's colour as sRGB and shades with the linear value.
		var shone := lamp.light_color.srgb_to_linear()
		for k in 3:
			assert_almost_eq(shone[k], light["color"][k], 1e-4, "%s colour" % light["name"])
		assert_true(lamp.shadow_enabled, "Blender's lamps cast shadows")
		assert_eq(lamp.shadow_normal_bias, 4.0, "a place this size stripes at the default")


func test_an_area_lamp_is_the_sidecars_panel_facing_its_way() -> void:
	var lamp := _lamp(await _zone(), "BackLight") as AreaLight3D
	assert_not_null(lamp, "an area lamp is an AreaLight3D")
	assert_almost_eq(lamp.area_size, Vector2(4.6, 10.0), Vector2.ONE * 1e-5)
	assert_almost_eq(-lamp.global_basis.z, Vector3(0, 0, 1), Vector3.ONE * 1e-5, "it shines at +z")
	assert_almost_eq(lamp.global_basis.y, Vector3(0, 1, 0), Vector3.ONE * 1e-5)
	assert_true(lamp.area_normalize_energy, "a panel's watts do not grow with its size")
	assert_eq(lamp.area_attenuation, 2.0, "inverse square")


func test_a_point_lamp_is_an_omni_with_the_sidecars_radius() -> void:
	var lamp := _lamp(await _zone(), "Bulb") as OmniLight3D
	assert_not_null(lamp, "a point lamp is an OmniLight3D")
	assert_almost_eq(lamp.light_size, 0.35, 1e-5)
	assert_eq(lamp.omni_attenuation, 2.0, "inverse square")


## The room is the fixture's boxes corner to corner; a lamp must not end short of what it lights.
func test_a_lamp_reaches_as_far_as_its_loudest_loop_can_be_seen() -> void:
	var zone := await _zone()
	var room := AABB()
	for body in zone.get_node(Zone.PLAY_NODE).get_children():
		var size: Vector3 = body.get_node("Col").shape.size
		var box := AABB(body.position - size / 2.0, size)
		room = box if room.size == Vector3.ZERO else room.merge(box)
	for light in _spec().lights:
		var loudest := 0.0
		for loop in ErosionLogic.PLATEAU_LOOP + 1:
			var watts := LoopFade.lamp_watts(light, _spec().fade, loop)
			loudest = maxf(loudest, LoopFade.energy(light["kind"], watts))
		var want := LoopFade.lamp_range(loudest, room.size.length())
		var lamp := _lamp(zone, light["name"])
		var reach: float = lamp.area_range if lamp is AreaLight3D else lamp.omni_range
		assert_almost_eq(reach, want, 1e-3, light["name"])


func test_the_lamps_burn_and_die_with_the_loops() -> void:
	var zone := await _zone()
	var spec := _spec()
	var died := 0
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		_at_loop(zone, loop)
		for light in spec.lights:
			var lamp := _lamp(zone, light["name"])
			var dead := LoopFade.is_dead(light, spec.fade, loop)
			died += int(dead)
			assert_eq(lamp.visible, not dead, "%s at loop %d" % [light["name"], loop])
			var watts := LoopFade.lamp_watts(light, spec.fade, loop)
			assert_almost_eq(
				lamp.light_energy, LoopFade.energy(light["kind"], watts), 1e-4,
				"%s at loop %d" % [light["name"], loop]
			)
	assert_gt(died, 0, "the bulb dies on the way")


## Blender's hide_render takes the object and leaves its children; Godot's `visible` would not.
func test_a_gone_detail_leaves_its_children_and_its_shadow_goes_with_it() -> void:
	var zone := await _zone()
	var rug := _art(zone, "Rug")
	var fringe := _art(zone, "Fringe")
	var layers := rug.layers
	for loop in [0, 2, 3, 5, 0]:
		_at_loop(zone, loop)
		assert_eq(rug.layers, 0 if loop >= 3 else layers, "the rug at loop %d" % loop)
		assert_true(fringe.is_visible_in_tree(), "the fringe at loop %d" % loop)
		assert_ne(fringe.layers, 0, "the fringe at loop %d" % loop)


## The renderer pairs a mesh with the lamps that reach it and can only undo that under the layers the
## pair was made with, so the layers may change only while the mesh is hidden. Headless makes no
## pairs: what goes wrong otherwise shows in `just shader-check`.
func test_a_mesh_is_out_of_the_renderer_while_its_layers_change() -> void:
	var zone := await _zone()
	var rug := _art(zone, "Rug")
	var shipped := rug.layers
	var seen: Array = []
	rug.visibility_changed.connect(func() -> void: seen.append([rug.visible, rug.layers]))
	_at_loop(zone, 2)
	assert_eq(seen, [], "nothing to change yet")
	_at_loop(zone, 3)
	assert_eq(seen, [[false, shipped], [true, 0]], "going")
	_at_loop(zone, 5)
	assert_eq(seen.size(), 2, "gone already")
	_at_loop(zone, 0)
	assert_eq(seen.slice(2), [[false, 0], [true, shipped]], "coming back")


func test_a_mesh_that_ships_hidden_stays_hidden() -> void:
	var zone := await _zone()
	var rug := _art(zone, "Rug")
	rug.hide()
	for loop in [3, 0]:
		_at_loop(zone, loop)
		assert_false(rug.visible, "at loop %d" % loop)


func test_every_object_carries_its_state_to_the_shader() -> void:
	var zone := await _zone()
	var spec := _spec()
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		_at_loop(zone, loop)
		for node in spec.nodes:
			var state := LoopFade.node_state(node, spec.fade, loop)
			var drawn := _drawn(zone, node["name"])
			assert_eq(drawn.size(), 2 if node["name"] == "Slab" else 1, "the slab is two boxes")
			for mesh in drawn:
				for key in PER_OBJECT:
					assert_eq(
						mesh.get_instance_shader_parameter(key), state[key],
						"%s %s at loop %d" % [node["name"], key, loop]
					)


func test_every_surface_plays_the_loop() -> void:
	var zone := await _zone()
	var spec := _spec()
	var records: Dictionary = ZoneSpec.load_files(
		FixtureZoneV2.SIDECAR_V2_PATH, DECLARATIONS
	).materials.materials
	assert_gt(_materials(zone).size(), 3, "art and redrawn boxes")
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		_at_loop(zone, loop)
		var worn := _materials(zone)
		for material_name in worn:
			var record: Dictionary = records[material_name]
			var want := LoopFade.place_uniforms(spec.fade, record["memory"])
			want.merge(
				LoopFade.loop_uniforms(spec.fade, loop, record["practical"], record["memory"])
			)
			for key in want:
				assert_eq(
					worn[material_name].get_shader_parameter(key), want[key],
					"%s %s at loop %d" % [material_name, key, loop]
				)


func test_the_exposure_lifts_and_the_tone_curve_is_blenders() -> void:
	var zone := await _zone()
	var env := (zone.get_node("WorldEnvironment") as WorldEnvironment).environment
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		_at_loop(zone, loop)
		assert_almost_eq(env.tonemap_exposure, LoopFade.exposure(_spec().fade, loop), 1e-5)
	assert_eq(env.tonemap_mode, Environment.TONE_MAPPER_AGX)
	# Blender's "AgX - Medium High Contrast", fitted on a ramp of 13 greys and 3 colours: 0.005 RMS.
	assert_almost_eq(env.tonemap_agx_contrast, 1.5, 1e-5)
	assert_almost_eq(env.tonemap_agx_white, 8.0, 1e-5)


## Blender's bounced light comes from its lamps, so the scene's one flat ambient goes out and every
## surface is told this loop's lamps instead.
func test_every_surface_gets_the_loops_bounced_light() -> void:
	var zone := await _zone()
	var env := (zone.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_eq(env.ambient_light_source, Environment.AMBIENT_SOURCE_DISABLED)
	assert_eq(env.reflected_light_source, Environment.REFLECTION_SOURCE_DISABLED)
	var spec := _spec()
	var counts := {}
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		_at_loop(zone, loop)
		var want := LoopFade.bounce(spec.lights, spec.fade, loop, ROOM)
		counts[want["bounce_count"]] = true
		var materials := _materials(zone)
		assert_gt(materials.size(), 1)
		for material_name in materials:
			for key in want:
				assert_eq(
					materials[material_name].get_shader_parameter(key), want[key],
					"%s, %s, loop %d" % [material_name, key, loop]
				)
	assert_gt(counts.size(), 1, "a lamp of the fixture dies on the way")


func _glow(env: Environment, like: Dictionary) -> Dictionary:
	var got := {}
	for key in like:
		got[key] = env.get(key)
	return got


## In a viewport of its own size, which changes while the zone stands in it.
func test_the_glare_follows_the_loop_and_the_frames_size() -> void:
	var frame := SubViewport.new()
	frame.size = Vector2i(800, 450)
	add_child_autofree(frame)
	var zone := load(FIXTURE_V2).instantiate() as Zone
	frame.add_child(zone)
	await wait_physics_frames(1)
	zone.set_physics_process(false)
	var env := (zone.get_node("WorldEnvironment") as WorldEnvironment).environment
	var spec := _spec()
	for loop in [0, 3, 5]:
		_at_loop(zone, loop)
		# The first size is the frame as it stands: a resize sets the glare too, and would hide a loop
		# that never did.
		for size in [frame.size, Vector2i(1920, 1080), Vector2i(800, 450)]:
			frame.size = size
			var want := LoopFade.glow(spec.glare, LoopFade.exposure(spec.fade, loop), size)
			var got := _glow(env, want)
			for key in want:
				if want[key] is float:
					assert_almost_eq(got[key], want[key], 1e-3, "%s, loop %d, %s" % [key, loop, size])
				else:
					assert_eq(got[key], want[key], "%s, loop %d, %s" % [key, loop, size])


## The scene's Environment is a cached resource: another instance of the scene must not see it.
func test_the_scenes_own_environment_is_left_alone() -> void:
	var zone := await _zone()
	_at_loop(zone, 5)
	var other := load(FIXTURE_V2).instantiate() as Zone
	var env := (other.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_eq(env.tonemap_mode, Environment.TONE_MAPPER_LINEAR)
	assert_eq(env.tonemap_exposure, 1.0)
	other.free()


func test_a_reset_to_loop_0_restores_the_place_exactly() -> void:
	var zone := await _zone()
	var shipped := _snapshot(zone)
	for loop in [1, 2, 3, 4, 5]:
		_at_loop(zone, loop)
		assert_ne(_snapshot(zone), shipped, "loop %d changes the picture" % loop)
	_at_loop(zone, 0)
	assert_eq(_snapshot(zone), shipped)


func test_a_loop_past_the_plateau_changes_nothing_more() -> void:
	var zone := await _zone()
	_at_loop(zone, ErosionLogic.PLATEAU_LOOP)
	var plateau := _snapshot(zone)
	_at_loop(zone, 40)
	assert_eq(_snapshot(zone), plateau)


func test_a_v1_zone_has_no_lamps_and_keeps_its_environment() -> void:
	var zone := await _zone(FIXTURE)
	assert_null(zone.get_node_or_null("Lamps"))
	var shipped := (zone.get_node("WorldEnvironment") as WorldEnvironment).environment
	for loop in [5, 0]:
		_at_loop(zone, loop)
		var env := (zone.get_node("WorldEnvironment") as WorldEnvironment).environment
		assert_eq(env, shipped, "the scene's own")
		assert_eq(env.ambient_light_source, Environment.AMBIENT_SOURCE_COLOR)
		assert_eq(env.tonemap_mode, Environment.TONE_MAPPER_LINEAR)
		assert_eq(env.tonemap_exposure, 1.0)


func test_an_object_the_art_lacks_is_reported() -> void:
	FixtureZoneV2.art = "res://tests/fixtures/zone/art.tscn"
	var zone := load(FIXTURE_V2).instantiate() as Zone
	assert_eq(_said("the fade names Leaf, which the art lacks"), 1, "the v1 art has no Leaf")
	assert_eq(_said("which has no sidecar record"), 2, "and two of its materials are not v2's")
	zone.free()


## Blender numbers its copies `Rug.001`; a Godot node name has no dot, so the import calls it `Rug_001`.
func test_blenders_dotted_names_find_their_nodes() -> void:
	var sidecar := FileAccess.get_file_as_string(FixtureZoneV2.SIDECAR_V2_PATH)
	var art := FileAccess.get_file_as_string(FixtureZoneV2.ART)
	FixtureZoneV2.sidecar = _written("user://dotted.json",
		sidecar.replace('"Rug"', '"Rug.001"').replace('"Bulb"', '"Bulb.001"'))
	FixtureZoneV2.art = _written("user://dotted.tscn", art.replace('Rug"', 'Rug_001"'))
	var zone := await _zone()
	_at_loop(zone, 5)
	assert_not_null(_lamp(zone, "Bulb_001"))
	assert_eq(_art(zone, "Rug_001").layers, 0, "gone by the plateau")
	DirAccess.remove_absolute(FixtureZoneV2.sidecar)
	DirAccess.remove_absolute(FixtureZoneV2.art)


func _written(path: String, text: String) -> String:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return path


## A place whose fade is defective must not play half of it: validate() reports the defect.
func test_a_defective_fade_builds_no_lamps_and_fades_nothing() -> void:
	var raw: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(FixtureZoneV2.SIDECAR_V2_PATH)
	)
	raw["fade"].erase("holes")
	var path := "user://defective_fade.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	FixtureZoneV2.sidecar = path
	var zone := await _zone()
	_at_loop(zone, 5)
	assert_push_error("missing \"holes\"", "the course reports its spec's defects")
	assert_null(zone.get_node_or_null("Lamps"))
	var worn := _materials(zone)
	for material_name in worn:
		assert_ne(worn[material_name].get_shader_parameter("fade_on"), true, material_name)
	assert_true(
		zone.course_spec().validate().any(func(e: String) -> bool: return e.contains("holes"))
	)
	DirAccess.remove_absolute(path)


## An area lamp's shadow is only right off faces that look small from it (`MeshSplit`).
func test_what_an_area_lamp_lights_is_cut_small_enough_to_cast_its_shadow() -> void:
	var zone := await _zone()
	var lamp := _lamp(zone, "BackLight").global_position
	for mesh: MeshInstance3D in _drawn(zone, "Backdrop") + _drawn(zone, "Slab"):
		var faces := mesh.mesh.get_faces()
		assert_gt(faces.size(), 36, "%s: 12 triangles is an uncut box" % mesh.name)
		for i in faces.size():
			var a := mesh.global_transform * faces[i]
			var b := mesh.global_transform * faces[i + 1 if i % 3 < 2 else i - 2]
			var near := Geometry3D.get_closest_point_to_segment(lamp, a, b).distance_to(lamp)
			if a.distance_to(b) > MeshSplit.WIDEST * maxf(near, MeshSplit.NEAREST) + 1e-3:
				fail_test("%s: edge %s-%s looks too wide from the lamp" % [mesh.name, a, b])
				return


func test_a_v1_zones_meshes_are_the_imported_ones() -> void:
	var zone := await _zone(FIXTURE)
	var imported := load("res://tests/fixtures/zone/art.tscn").instantiate() as Node
	var want := (imported.find_child("Wall", true, false) as MeshInstance3D).mesh
	assert_eq(_art(zone, "Wall").mesh, want)
	imported.free()


## Blender's place has no sun: the scene's stand-in light would wash out every lamp and dead corner.
func test_a_place_with_lamps_puts_the_scenes_stand_in_light_out() -> void:
	var lit := await _zone()
	assert_false((lit.get_node("KeyLight") as Light3D).visible)
	_at_loop(lit, 5)
	assert_false((lit.get_node("KeyLight") as Light3D).visible, "at every loop")


func test_a_place_without_lamps_keeps_the_scenes_light() -> void:
	assert_true(((await _zone(FIXTURE)).get_node("KeyLight") as Light3D).visible, "v1")
	var raw: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(FixtureZoneV2.SIDECAR_V2_PATH)
	)
	raw["lights"] = []
	var path := "user://no_lamps.json"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	FixtureZoneV2.sidecar = path
	var zone := await _zone()
	assert_true((zone.get_node("KeyLight") as Light3D).visible, "v2, no lamps")
	# Blender's exposure and tone curve are set for its lamps; under the stand-in sun they only darken.
	# No bounced light or bloom either: the ambient, the reflections and the glow stay the scene's.
	var own := zone.get_node("WorldEnvironment") as WorldEnvironment
	var fresh := (ResourceLoader.load(FIXTURE_V2, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		as PackedScene).instantiate()
	var shipped := (fresh.get_node("WorldEnvironment") as WorldEnvironment).environment
	fresh.free()
	assert_ne(own.environment, shipped, "a copy of its own to compare with")
	for loop in [0, 5]:
		_at_loop(zone, loop)
		assert_eq(own.environment.tonemap_mode, Environment.TONE_MAPPER_LINEAR)
		assert_eq(own.environment.tonemap_exposure, 1.0, "loop %d" % loop)
		get_viewport().size_changed.emit()
		assert_eq(_all_but_fog(own.environment), _all_but_fog(shipped), "loop %d" % loop)
		for material in _materials(zone).values():
			assert_eq(material.get_shader_parameter("bounce_count"), 0, "loop %d" % loop)
	assert_eq(_art(zone, "Wall").get_instance_shader_parameter("solid"), 0.0, "the fade still plays")
	# Only an area lamp's shadow needs the cuts.
	assert_eq(_art(zone, "Backdrop").mesh.get_faces().size(), 36, "an uncut box")
	assert_eq(_slab_mesh(zone).subdivide_width, 0)
	DirAccess.remove_absolute(path)


## The course itself sets the fog, loop by loop.
func _all_but_fog(env: Environment) -> Dictionary:
	var out := {}
	for property in env.get_property_list():
		if property["usage"] & PROPERTY_USAGE_STORAGE and not property["name"].begins_with("fog_"):
			out[property["name"]] = env.get(property["name"])
	return out


func _slab_mesh(zone: Zone) -> BoxMesh:
	return (zone.get_node("PLAY/Slab_1/Mesh") as MeshInstance3D).mesh as BoxMesh


## A scene may leave its WorldEnvironment empty.
func test_a_scene_with_no_environment_gets_one() -> void:
	var bare := ZoneFade.new(FadeSpec.new(), null, {}, {}, Vector3.ONE)
	var made := bare.own_environment(null)
	assert_not_null(made)
	assert_eq(made.tonemap_mode, Environment.TONE_MAPPER_AGX)
	bare.free()


## `*` and `?` are letters in a node's name and wildcards to find_child().
func test_a_name_with_a_wildcard_in_it_finds_its_own_node() -> void:
	var sidecar := FileAccess.get_file_as_string(FixtureZoneV2.SIDECAR_V2_PATH)
	var art := FileAccess.get_file_as_string(FixtureZoneV2.ART)
	FixtureZoneV2.sidecar = _written("user://wild.json",
		sidecar.replace('"Rug"', '"R*"').replace('"Leaf"', '"L?af"'))
	FixtureZoneV2.art = _written("user://wild.tscn", art.replace('Rug"', 'R*"').replace('Leaf"', 'L?af"')
		+ '\n[node name="Rest" type="Node3D" parent="Scene Collection/DRESS"]\n')
	var zone := await _zone()
	_at_loop(zone, 5)
	assert_eq((zone.find_child("DRESS", true, false).get_node("R*") as MeshInstance3D).layers, 0)
	DirAccess.remove_absolute(FixtureZoneV2.sidecar)
	DirAccess.remove_absolute(FixtureZoneV2.art)


# --- what a rider stands on -------------------------------------------------------------------


func _boxed(zone: Zone) -> Dictionary:
	var objects := {}
	for box in zone._zone.boxes:
		objects[box["object"]] = true
	return objects


## The shader keeps a face whole whose world normal points up more than `solid_above`; Zone sets it
## for what has a collider, whatever its `solid`. Loose scenery opens on top as well, as in Blender.
func test_only_what_has_a_collider_keeps_its_upward_faces_whole() -> void:
	var zone := await _zone()
	var boxed := _boxed(zone)
	assert_false(_spec().nodes.all(func(n: Dictionary) -> bool: return boxed.has(n["name"])))
	assert_true(boxed.has("Wall"), "the box that is not solid")
	for loop in [0, 5, 0]:
		_at_loop(zone, loop)
		for node in _spec().nodes:
			for mesh in _drawn(zone, node["name"]):
				assert_eq(
					mesh.get_instance_shader_parameter("solid_above"),
					WallrunLogic.RIDE_MAX_NORMAL_Y if boxed.has(node["name"]) else null,
					"%s at loop %d" % [node["name"], loop]
				)


## The look kitchen's window sill (WallL_3) is one jump off the worktop, and not solid.
func test_the_look_kitchen_stays_whole_wherever_a_rider_can_stand() -> void:
	var zone := await _zone(LOOK_KITCHEN)
	assert_true(_not_solid(zone).has("WallL"), "the sill's wall opens at the sides")
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		_at_loop(zone, loop)
		_assert_boxes_drawn_whole_on_top(zone, loop)


func test_the_greybox_stays_solid_at_every_loop() -> void:
	var zone := await _zone(GREYBOX)
	assert_eq(zone._zone.boxes.size(), 82)
	assert_eq(_not_solid(zone), {})
	var shipped := _snapshot(zone)
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		_at_loop(zone, loop)
		_assert_boxes_drawn_whole_on_top(zone, loop)
		for object: String in _boxed(zone):
			for mesh in _drawn(zone, object):
				assert_eq(mesh.get_instance_shader_parameter("solid"), 1.0, object)
	assert_ne(_snapshot(zone), shipped)
	_at_loop(zone, 0)
	assert_eq(_snapshot(zone), shipped, "loop 0 is the shipped place again")


func _not_solid(zone: Zone) -> Dictionary:
	var open := {}
	for box in zone._zone.boxes:
		if not box["solid"]:
			open[box["object"]] = true
	return open


func _assert_boxes_drawn_whole_on_top(zone: Zone, loop: int) -> void:
	for object: String in _boxed(zone):
		var drawn := _drawn(zone, object)
		assert_gt(drawn.size(), 0, object)
		for mesh in drawn:
			var where := "%s at loop %d" % [object, loop]
			assert_true(mesh.is_visible_in_tree() and mesh.layers != 0, where)
			assert_eq(
				mesh.get_instance_shader_parameter("solid_above"), WallrunLogic.RIDE_MAX_NORMAL_Y, where
			)


## How often an error with `text` in it was reported. Only those are expected: GUT fails the test on
## every error left, a script error above all.
func _said(text: String) -> int:
	var count := 0
	for e in get_errors():
		if e.contains_text(text):
			e.handled = true
			count += 1
	return count


func _with_art(change: Callable) -> void:
	var path := _written("user://changed_art.tscn", change.call(FileAccess.get_file_as_string(FixtureZoneV2.ART)))
	FixtureZoneV2.art = path


## The load error is the defect; a crash on top of it would hide what the course has to report.
func test_a_place_whose_art_is_missing_still_builds() -> void:
	FixtureZoneV2.art = "res://tests/fixtures/zone/absent.tscn"
	var zone := load(FIXTURE_V2).instantiate() as Zone
	assert_gt(_said("absent.tscn"), 0)
	assert_eq(_said("which the art lacks"), _spec().nodes.size() - 1, "all but the redrawn Slab")
	assert_not_null(zone.get_node_or_null("Lamps"))
	var slab := _slab_mesh(zone)
	assert_gt(slab.subdivide_width + slab.subdivide_depth, 0, "what is redrawn is still cut")
	zone.free()


func test_a_place_with_no_valid_box_still_builds() -> void:
	var raw: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(FixtureZoneV2.SIDECAR_V2_PATH)
	)
	raw["boxes"] = []
	FixtureZoneV2.sidecar = _written("user://no_boxes.json", JSON.stringify(raw))
	var zone := load(FIXTURE_V2).instantiate() as Zone
	assert_not_null(zone.get_node_or_null("Lamps"))
	zone.free()
	DirAccess.remove_absolute(FixtureZoneV2.sidecar)


## An empty may bear a fade record (a door's pivot), one that says nothing: asked to fade, it cannot.
func test_a_fading_object_that_is_no_mesh_is_reported() -> void:
	_with_art(func(art: String) -> String: return art.replace(
		'"Rug" type="MeshInstance3D" parent="Scene Collection/DRESS"]\nmesh = SubResource("rug_mesh")',
		'"Rug" type="Node3D" parent="Scene Collection/DRESS"]'))
	var zone := load(FIXTURE_V2).instantiate() as Zone
	assert_eq(_said("Rug, which the art has as a Node3D"), 1)
	zone.free()
	DirAccess.remove_absolute(FixtureZoneV2.art)


func test_two_art_nodes_of_one_name_are_reported() -> void:
	_with_art(func(art: String) -> String:
		return art + '\n[node name="Rug" type="Node3D" parent="Scene Collection/PLAY"]\n')
	var zone := load(FIXTURE_V2).instantiate() as Zone
	assert_eq(_said("Rug, which the art has 2 of"), 1)
	zone.free()
	DirAccess.remove_absolute(FixtureZoneV2.art)
