extends GutTest
## A Blender-exported zone, built from a tiny fixture sidecar (`tests/fixtures/zone/`): one
## marker-floor slab, one eroding slab 2 m past it (z, anchor −1, 8 -> 4 m), one ride wall. The
## art stand-in mimics the glb's `PLAY/<object>` layout. Smoke-grade by the domain rule, but this
## is also the non-slice `Course` the audit and the gameplay wiring are proven against.

const FIXTURE := "res://tests/fixtures/zone/fixture_zone.tscn"
const PLATEAU := ErosionLogic.PLATEAU_LOOP

var _zone: Zone


func before_each() -> void:
	_zone = load(FIXTURE).instantiate() as Zone
	add_child_autofree(_zone)
	await wait_physics_frames(2)


func _body(box_name: String) -> StaticBody3D:
	return _zone.get_node("PLAY/%s" % box_name) as StaticBody3D


func test_every_sidecar_box_becomes_a_play_body_at_its_centre() -> void:
	var play := _zone.get_node("PLAY")
	assert_eq(play.get_child_count(), 3)
	var slab := _body("Slab_0")
	assert_eq(slab.position, Vector3(0, -0.2, -4))
	var shape := (slab.get_node("Col") as CollisionShape3D).shape as BoxShape3D
	assert_eq(shape.size, Vector3(4, 0.4, 12))


## The erodable-platform contract, exactly: group, `Col` + `Mesh`, and the three meta keys.
func test_an_eroding_box_carries_the_erodable_contract() -> void:
	var body := _body("Slab_1")
	assert_true(body.is_in_group(Course.EROSION_GROUP))
	assert_eq(body.get_meta("erode_axis"), 2)
	assert_eq(body.get_meta("erode_min"), 4.0)
	assert_eq(body.get_meta("erode_anchor"), -1.0)
	assert_true(body.get_node("Col").shape is BoxShape3D)
	assert_true((body.get_node("Mesh") as MeshInstance3D).mesh is BoxMesh)
	assert_false(_body("Slab_0").is_in_group(Course.EROSION_GROUP))
	assert_false(_body("Wall_0").is_in_group(Course.EROSION_GROUP))


## The glb mesh of an eroding object would show its loop-0 shape forever, so it goes, and every
## box of that object is drawn from its record. A non-eroding object keeps its (bevelled) art.
func test_an_eroding_objects_art_is_stripped_and_redrawn_from_its_boxes() -> void:
	assert_null(_zone.find_child("Slab", true, false), "the eroding object's art mesh is gone")
	assert_not_null(_zone.find_child("Wall", true, false), "the ride wall keeps its art")
	assert_true((_body("Slab_0").get_node("Mesh") as MeshInstance3D).mesh is BoxMesh)
	assert_null(_body("Wall_0").get_node_or_null("Mesh"), "art draws the wall; no second mesh")


func test_the_redrawn_boxes_wear_the_stripped_objects_material() -> void:
	var mesh := (_body("Slab_0").get_node("Mesh") as MeshInstance3D).mesh as BoxMesh
	assert_not_null(mesh.material)
	assert_eq(mesh.material.resource_name, "SlabMat")


func test_the_course_path_is_the_sidecar_line() -> void:
	var curve := (_zone.get_node("CoursePath") as Path3D).curve
	assert_eq(curve.point_count, 2)
	assert_eq(curve.get_point_position(1), Vector3(0, 0, -20))
	assert_almost_eq(curve.get_baked_length(), 20.0, 0.01)
	assert_almost_eq(_zone.respawn_position(1), Vector3(0, 1, -5), Vector3.ONE * 0.01)


func test_the_course_spec_comes_from_the_sidecar() -> void:
	assert_eq(_zone.marker_progresses, [0.0, 5.0] as Array[float])
	assert_eq(_zone.door_progress, 18.0)
	assert_eq(_zone.fall_y, -6.0)
	assert_eq(_zone.course_spec().validate(), [] as Array[String])


func test_the_player_starts_at_the_sidecar_spawn() -> void:
	var player := _zone.get_node("Player") as Player
	assert_almost_eq(player.global_position, Vector3(0, 1, 0), Vector3.ONE * 0.05)


func test_erosion_shrinks_the_eroding_box_toward_its_pinned_edge() -> void:
	assert_eq(_zone.erodable_count(), 1)
	_zone.loop_logic.loop_count = PLATEAU
	_zone.apply_erosion()
	var body := _body("Slab_1")
	var shape := (body.get_node("Col") as CollisionShape3D).shape as BoxShape3D
	assert_almost_eq(shape.size.z, 4.0, 0.001)
	assert_almost_eq(((body.get_node("Mesh") as MeshInstance3D).mesh as BoxMesh).size.z, 4.0, 0.001)
	# anchor −1 pins the low-z edge (−20), so the centre moves from −16 to −18.
	assert_almost_eq(body.position.z, -18.0, 0.001)


# --- place control at scale (#26) --------------------------------------------------------------


func _director() -> SwallowDirector:
	return _zone.get_node("SwallowDirector") as SwallowDirector


func _player() -> Player:
	return _zone.get_node("Player") as Player


func _void_wall() -> Node3D:
	return _zone.get_node("VoidWall") as Node3D


## A 100 m straight line with the progress window parked at 50 m: a teleport to a marker that
## did not reseed would leave the window at 40..60, and the next frame would read 40.
func _parked_at_50() -> void:
	_line([Vector3(0, 0, 0), Vector3(0, 0, -100)])
	_zone.reseed_progress(50.0)


func test_a_fall_respawn_reseeds_progress_at_its_marker() -> void:
	_parked_at_50()
	_director()._fall_respawn(_zone, _player())
	await wait_physics_frames(1)
	assert_almost_eq(_zone.player_progress(), 5.0, 0.05)


func test_a_swallow_respawn_reseeds_progress_at_its_setback_marker() -> void:
	_parked_at_50()
	_director()._respawn(_zone, _player())
	await wait_physics_frames(1)
	assert_almost_eq(_zone.player_progress(), 0.0, 0.05)


func test_the_loop_restart_reseeds_progress_at_marker_0() -> void:
	_parked_at_50()
	_director()._loop_respawn(_zone, _player())
	await wait_physics_frames(1)
	assert_almost_eq(_zone.player_progress(), 0.0, 0.05)


## The zone's fall rule (#26, user ruling "6 m below line"): on a line 30 m up, 5 m under it is
## still riding and 6.5 m under it is a fall, though both are far above the fall plane.
func test_more_than_the_fall_depth_under_the_line_resets() -> void:
	_line([Vector3(0, 30, 0), Vector3(0, 30, -20)])
	_player().teleport(Vector3(0, 25, -10), Vector3.FORWARD)
	await wait_physics_frames(2)
	assert_false(_player().frozen, "5 m under the line is no fall")
	_player().teleport(Vector3(0, 23.5, -10), Vector3.FORWARD)
	await wait_physics_frames(2)
	assert_true(_player().frozen, "6.5 m under the line is")


## A climb straight up has no plan tangent: the sheet keeps the heading of the leg before it and
## stands upright — `look_at` along a vertical tangent errors and leaves the sheet lying down.
func test_the_void_sheet_stands_upright_on_a_vertical_leg() -> void:
	_line([Vector3(0, 0, 0), Vector3(0, 0, -10), Vector3(0, 20, -10), Vector3(0, 20, -30)])
	_zone.void_logic.progress = 15.0
	_zone.sync_void_wall()
	assert_almost_eq(_void_wall().global_position, Vector3(0, 5, -10), Vector3.ONE * 0.01)
	assert_almost_eq(_void_wall().global_basis.y, Vector3.UP, Vector3.ONE * 0.001)
	assert_almost_eq(-_void_wall().global_basis.z, Vector3(0, 0, -1), Vector3.ONE * 0.001)


## The head start behind the line's start runs back along its first PLAN heading: a line that
## opens on a ramp must not sink the sheet underground or tip it over.
func test_the_void_head_start_extends_the_first_plan_heading() -> void:
	_line([Vector3(0, 0, 0), Vector3(0, 3, -4)])
	_zone.void_logic.progress = -20.0
	_zone.sync_void_wall()
	assert_almost_eq(_void_wall().global_position, Vector3(0, 0, 20), Vector3.ONE * 0.01)
	assert_almost_eq(_void_wall().global_basis.y, Vector3.UP, Vector3.ONE * 0.001)


## The sheet is sized from the place's spec, on a private mesh: the shared `void_wall.tscn` sheet
## (the slice's 40 x 24 x 60 m) is never resized under another course.
func test_the_void_sheet_is_sized_by_the_place() -> void:
	var sheet := _zone.get_node("VoidWall/Sheet") as MeshInstance3D
	assert_eq((sheet.mesh as BoxMesh).size, Vector3(30, 20, 50))
	assert_almost_eq(sheet.position, Vector3(0, 6, 25), Vector3.ONE * 0.001, "4 m under the line")
	var template := (load("res://scenes/void_wall.tscn") as PackedScene).instantiate()
	add_child_autofree(template)
	var shared := template.get_node("Sheet") as MeshInstance3D
	assert_eq((shared.mesh as BoxMesh).size, Vector3(40, 24, 60))


func test_the_fog_ramps_to_the_places_own_maximum() -> void:
	_zone.loop_logic.loop_count = PLATEAU
	_zone.apply_erosion()
	var env := (_zone.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_almost_eq(env.fog_density, 0.005, 0.0000001)


## A lip box (`"ride": false` in the sidecar) joins the `no_ride` group; nothing else does.
func test_a_lip_box_joins_the_no_ride_group() -> void:
	assert_true(_body("Slab_1").is_in_group(Player.NO_RIDE_GROUP))
	assert_false(_body("Slab_0").is_in_group(Player.NO_RIDE_GROUP))
	assert_false(_body("Wall_0").is_in_group(Player.NO_RIDE_GROUP))


# --- the audit on a non-slice course ------------------------------------------------------------


func test_the_audit_sets_up_clean_on_a_zone() -> void:
	assert_eq(CourseAudit.new(_zone).assert_setup(), [] as Array[String])


## Roles live in the sidecar, spans in the declarations file — the audit sees both.
func test_the_audit_reads_sidecar_roles_and_declared_spans() -> void:
	var audit := CourseAudit.new(_zone)
	assert_eq(audit.declarations(), {"Slab_0>Slab_1": {"decl": "chasm", "per_loop": 0.8}})
	var roles := {}
	for surface in audit.survey_boxes(0)["surfaces"] as Array:
		roles[surface["name"]] = surface.get("role", "")
	assert_eq(roles["Slab_0"], "marker_floor")
	assert_eq(roles["Slab_1"], "floor")
	assert_eq(roles["Wall_0"], "ride_wall")


func test_the_audit_sees_the_gap_grow_from_2_to_6_metres() -> void:
	var audit := CourseAudit.new(_zone)
	for case in [[0, 2.0], [PLATEAU, 6.0]]:
		var spans := {}
		for row in audit.survey_boxes(int(case[0]))["spans"] as Array:
			spans[row["id"]] = row["span"]
		assert_almost_eq(float(spans.get("Slab_0>Slab_1", -1.0)), float(case[1]), 0.001)


# --- the kitchen -------------------------------------------------------------------------------


func test_the_kitchen_scene_builds_from_its_sidecar() -> void:
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	assert_eq(kitchen.course_spec().validate(), [] as Array[String])
	assert_eq(kitchen.get_node("PLAY").get_child_count(), 80)
	assert_eq(kitchen.erodable_count(), 6)
	for worktop in ["WorktopL0", "WorktopL1", "WorktopL2", "WorktopR0", "WorktopR1", "WorktopR2"]:
		assert_null(kitchen.get_node("Art").find_child(worktop, true, false), worktop)
	assert_not_null(kitchen.get_node("Art").find_child("Fridge", true, false))
	assert_eq(CourseAudit.new(kitchen).assert_setup(), [] as Array[String])


# --- sidecar v2 materials (issue #24) -----------------------------------------------------------

const FixtureZoneV2 := preload("res://tests/fixtures/zone/fixture_zone_v2.gd")
const FIXTURE_V2 := "res://tests/fixtures/zone/fixture_zone_v2.tscn"
## The volumetric haze material: exempt from the schema, never drawn in a v2 zone.
const HAZE := "Smoke"


func after_each() -> void:
	FixtureZoneV2.art = FixtureZoneV2.ART


func _v2_zone() -> Zone:
	var zone := load(FIXTURE_V2).instantiate() as Zone
	add_child_autofree(zone)
	await wait_physics_frames(2)
	return zone


func _v2_materials() -> MaterialSpec:
	return ZoneSpec.load_files(
		FixtureZoneV2.SIDECAR_V2_PATH, "res://tests/fixtures/zone/declarations.json"
	).materials


func _art_mesh(zone: Zone, path: String) -> MeshInstance3D:
	return zone.get_node("Art/Scene Collection/%s" % path) as MeshInstance3D


func _box_material(zone: Zone, box_name: String) -> Material:
	return (zone.get_node("PLAY/%s/Mesh" % box_name) as MeshInstance3D).get_active_material(0)


## "" when `material` draws as `PatternMaterial.build(records[name])` would, else what differs.
func _pattern_mismatch(material: Material, records: MaterialSpec, name: String) -> String:
	if not records.has(name):
		return "no record \"%s\"" % name
	var actual := material as ShaderMaterial
	if actual == null:
		return "not a ShaderMaterial (%s)" % (material.get_class() if material else "no material")
	var expected := PatternMaterial.build(records.materials[name], records)
	if actual.shader != expected.shader:
		return "not the course pattern shader"
	var differing := []
	for uniform in PatternMaterial.uniforms(records.materials[name], records):
		var got: Variant = actual.get_shader_parameter(uniform)
		var want: Variant = expected.get_shader_parameter(uniform)
		if typeof(got) != typeof(want) or got != want:
			differing.append(uniform)
	return "" if differing.is_empty() else "uniforms differ: %s" % str(differing)


func _assert_wears(material: Material, records: MaterialSpec, name: String, label: String) -> void:
	assert_eq(_pattern_mismatch(material, records, name), "", "%s wears %s" % [label, name])


func _assert_imported(material: Material, name: String, label: String) -> void:
	assert_true(material is StandardMaterial3D, "%s keeps a StandardMaterial3D" % label)
	assert_eq(material.resource_name if material else "<none>", name, label)


func test_a_v2_zone_draws_every_art_surface_with_the_record_named_by_its_material() -> void:
	var zone := await _v2_zone()
	assert_eq(zone.course_spec().validate(), [] as Array[String])
	var records := _v2_materials()
	for case in [
		["PLAY/Wall", 0, "WallTile"], ["PLAY/Wall", 1, "TeaTowel"],
		["DRESS/Rug", 0, "TeaTowel"], ["DRESS/Offcut", 0, "Worktop"],
	]:
		var mesh := _art_mesh(zone, case[0])
		assert_true(mesh.is_visible_in_tree(), "%s is drawn" % case[0])
		_assert_wears(
			mesh.get_active_material(case[1]), records, case[2],
			"%s surface %s" % [case[0], case[1]]
		)


func test_a_v2_zone_shares_one_material_instance_per_name() -> void:
	var zone := await _v2_zone()
	var towel := _art_mesh(zone, "PLAY/Wall").get_active_material(1)
	assert_true(towel is ShaderMaterial, "TeaTowel is replaced")
	assert_same(_art_mesh(zone, "DRESS/Rug").get_active_material(0), towel, "two art meshes")
	var worktop := _art_mesh(zone, "DRESS/Offcut").get_active_material(0)
	assert_true(worktop is ShaderMaterial, "Worktop is replaced")
	assert_same(_box_material(zone, "Slab_1"), worktop, "art mesh and redrawn box")
	assert_ne(_art_mesh(zone, "PLAY/Wall").get_active_material(0), towel, "one per NAME")


## The stripped `Slab` mesh wears WallPaint on slot 0; neither of its boxes names that.
func test_a_v2_redrawn_box_wears_its_own_record_at_every_loop() -> void:
	var zone := await _v2_zone()
	var records := _v2_materials()
	for loop in range(PLATEAU + 1):
		zone.loop_logic.loop_count = loop
		zone.apply_erosion()
		_assert_wears(
			_box_material(zone, "Slab_0"), records, "FloorVinyl", "Slab_0 at loop %s" % loop
		)
		_assert_wears(
			_box_material(zone, "Slab_1"), records, "Worktop", "Slab_1 at loop %s" % loop
		)


func test_a_v2_zone_reports_each_unknown_or_missing_material_once_and_still_builds() -> void:
	FixtureZoneV2.art = FixtureZoneV2.UNKNOWN_ART
	var zone := await _v2_zone()
	var unknown := 0
	var bare := 0
	for error in get_errors():
		if not error.is_push_error():
			continue
		if error.contains_text("MysteryJar") and error.contains_text("Unobtanium"):
			unknown += 1
		if error.contains_text("UnpaintedCrate"):
			bare += 1
	assert_eq(unknown, 1, "one push_error naming MysteryJar and Unobtanium")
	assert_eq(bare, 1, "one push_error naming UnpaintedCrate, which has no material")
	assert_push_error_count(2, "nothing else is reported")
	assert_eq(zone.get_node("PLAY").get_child_count(), 4, "the zone still builds its boxes")
	assert_not_null(zone.get_node_or_null("CoursePath"), "and its line")
	_assert_wears(
		_art_mesh(zone, "PLAY/Wall").get_active_material(0), _v2_materials(), "WallTile",
		"a known surface beside the bad ones"
	)


func test_a_v2_zone_does_not_draw_the_haze_and_reports_no_error_for_it() -> void:
	var zone := await _v2_zone()
	var haze := zone.find_child("Haze", true, false) as MeshInstance3D
	assert_false(haze != null and haze.is_visible_in_tree(), "the Smoke mesh is not drawn")
	assert_push_error_count(0)


func test_a_v2_zone_leaves_the_imported_art_resource_unmodified() -> void:
	# Held across the build, so the zone and the second instance read the same cached resource.
	var packed := load(FixtureZoneV2.ART) as PackedScene
	var zone := await _v2_zone()
	assert_true(
		_art_mesh(zone, "PLAY/Wall").get_active_material(0) is ShaderMaterial,
		"the zone did replace the material"
	)
	var fresh := packed.instantiate()
	for case in [
		["PLAY/Wall", 0, "WallTile"], ["PLAY/Wall", 1, "TeaTowel"],
		["DRESS/Rug", 0, "TeaTowel"], ["DRESS/Offcut", 0, "Worktop"], ["DRESS/Haze", 0, HAZE],
	]:
		var mesh := fresh.get_node("Scene Collection/%s" % case[0]) as MeshInstance3D
		_assert_imported(mesh.get_active_material(case[1]), case[2], "fresh %s" % case[0])
		_assert_imported(
			mesh.mesh.surface_get_material(case[1]), case[2], "mesh resource %s" % case[0]
		)
		assert_true(mesh.visible, "fresh %s is visible" % case[0])
	fresh.free()


func test_a_v1_zone_keeps_its_imported_materials() -> void:
	_assert_imported(
		_art_mesh(_zone, "PLAY/Wall").get_active_material(0), "WallMat", "the wall's art"
	)
	var rug := _art_mesh(_zone, "DRESS/Rug")
	assert_true(rug.is_visible_in_tree())
	assert_null(rug.get_active_material(0), "an unmaterialed v1 mesh is left alone")
	for box_name in ["Slab_0", "Slab_1"]:
		_assert_imported(_box_material(_zone, box_name), "SlabMat", box_name)
	assert_push_error_count(0)


## The real kitchen: each art surface is matched by node path and surface index to the material
## the glb imported there, and each redrawn box to its sidecar `material`.
func test_the_kitchen_draws_every_surface_with_its_pattern_material() -> void:
	var packed := load(Kitchen.ART_PATH) as PackedScene
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	var sidecar := ZoneSpec.load_files(Kitchen.SIDECAR_PATH, Kitchen.DECL_PATH)
	var stripped := sidecar.eroding_objects()
	var imported := packed.instantiate()
	var art := kitchen.get_node("Art")
	var surfaces := 0
	var haze := 0
	var drawn_haze := []
	var wrong := []
	for node in imported.find_children("*", "MeshInstance3D", true, false):
		var source := node as MeshInstance3D
		if stripped.has(str(source.name)):
			continue
		var path := imported.get_path_to(source)
		var drawn := art.get_node_or_null(path) as MeshInstance3D
		for i in source.mesh.get_surface_count():
			var material := source.get_active_material(i)
			var name := material.resource_name if material else "<none>"
			if name == HAZE:
				haze += 1
				if drawn != null and drawn.is_visible_in_tree():
					drawn_haze.append(str(path))
				continue
			surfaces += 1
			if drawn == null or not drawn.is_visible_in_tree():
				wrong.append("%s: not drawn" % path)
				continue
			var mismatch := _pattern_mismatch(drawn.get_active_material(i), sidecar.materials, name)
			if mismatch != "":
				wrong.append("%s[%s] %s: %s" % [path, i, name, mismatch])
	imported.free()

	var records := {}
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Kitchen.SIDECAR_PATH))
	for entry in raw["boxes"]:
		records[entry["name"]] = str(entry["material"])
	var boxes := 0
	var wrong_boxes := []
	for box in sidecar.boxes:
		var mesh := kitchen.get_node_or_null("PLAY/%s/Mesh" % box["name"]) as MeshInstance3D
		if mesh == null:
			continue
		boxes += 1
		var record: String = records[box["name"]]
		var mismatch := _pattern_mismatch(mesh.get_active_material(0), sidecar.materials, record)
		if mismatch != "":
			wrong_boxes.append("%s %s: %s" % [box["name"], record, mismatch])

	assert_gt(surfaces, 0, "kitchen art surfaces checked: %s" % surfaces)
	assert_gt(boxes, 0, "kitchen redrawn boxes checked: %s" % boxes)
	assert_gt(haze, 0, "kitchen haze surfaces seen: %s" % haze)
	assert_eq(drawn_haze, [], "drawn haze surfaces, of %s" % haze)
	assert_eq(
		wrong.size(), 0,
		"%s wrong of %s art surfaces; first: %s" % [wrong.size(), surfaces, str(wrong.slice(0, 3))]
	)
	assert_eq(
		wrong_boxes.size(), 0,
		"%s wrong of %s redrawn boxes; first: %s"
		% [wrong_boxes.size(), boxes, str(wrong_boxes.slice(0, 3))]
	)
	gut.p("kitchen: %s art surfaces, %s redrawn boxes, %s haze" % [surfaces, boxes, haze])

	var fresh := packed.instantiate()
	var replaced := 0
	var checked := 0
	for node in fresh.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		for i in mesh.mesh.get_surface_count():
			checked += 1
			if mesh.mesh.surface_get_material(i) is ShaderMaterial:
				replaced += 1
	fresh.free()
	assert_gt(checked, 0)
	assert_eq(replaced, 0, "imported glb surfaces modified, of %s" % checked)


# --- pinned edges stay bit-identical under erosion (issue #29) ------------------------------------

const RAY_ALONG_SAMPLES := 5
const RAY_ABOVE := 0.02
const RAY_BELOW := 0.1


func _f32(v: float) -> float:
	return PackedFloat32Array([v])[0]


## Pinned edge of an erodable body on its erode axis, read from the live float32 fields.
func _pinned_edge(body: StaticBody3D) -> float:
	var axis := int(body.get_meta("erode_axis"))
	var shape := (body.get_node("Col") as CollisionShape3D).shape as BoxShape3D
	return body.position[axis] + float(body.get_meta("erode_anchor")) * shape.size[axis] * 0.5


## Every erodable body of `course` with a pinned (anchor +-1) edge.
func _pinned_bodies(course: Course) -> Array[StaticBody3D]:
	var bodies: Array[StaticBody3D] = []
	for node in get_tree().get_nodes_in_group("erodable"):
		var body := node as StaticBody3D
		if body != null and course.is_ancestor_of(body) and float(body.get_meta("erode_anchor")) != 0.0:
			bodies.append(body)
	return bodies


## Every pinned edge, pinned against a neighbour or not, equals its loop-0 value at every loop.
func _assert_pinned_edges_hold(course: Course, label: String) -> void:
	course.loop_logic.loop_count = 0
	course.apply_erosion()
	var bodies := _pinned_bodies(course)
	assert_gt(bodies.size(), 0, "%s: no pinned erodable found" % label)
	var loop0 := []
	for body in bodies:
		loop0.append(_pinned_edge(body))
	var moved := []
	var checked := 0
	for loop in range(PLATEAU + 1):
		course.loop_logic.loop_count = loop
		course.apply_erosion()
		for i in bodies.size():
			checked += 1
			if _pinned_edge(bodies[i]) != loop0[i]:
				moved.append("%s@%s" % [bodies[i].name, loop])
	assert_eq(
		moved, [],
		"%s: pinned edge moved off loop 0 in %s of %s checks (%s pinned bodies)"
		% [label, moved.size(), checked, bodies.size()]
	)


## Independent METHOD: physics rays cast straight down exactly ON each pinned edge must hit some
## collider at every loop - a sub-micron sliver at the seam lets them fall through. Edges whose
## loop-0 value is not float32-representable cannot be addressed by a ray and are skipped.
func _assert_rays_on_pinned_edges_hit(course: Course, label: String) -> void:
	course.loop_logic.loop_count = 0
	course.apply_erosion()
	await wait_physics_frames(2)
	var bodies: Array[StaticBody3D] = []
	var skipped := 0
	var edges := {}
	for body in _pinned_bodies(course):
		var edge := _pinned_edge(body)
		if _f32(edge) != edge or body.global_transform.basis != Basis.IDENTITY:
			skipped += 1
			continue
		bodies.append(body)
		edges[body] = edge
	var space := course.get_world_3d().direct_space_state
	var rays := 0
	var misses := []
	for loop in range(PLATEAU + 1):
		course.loop_logic.loop_count = loop
		course.apply_erosion()
		await wait_physics_frames(2)
		for body in bodies:
			var axis := int(body.get_meta("erode_axis"))
			var other := 2 if axis == 0 else 0
			var shape := (body.get_node("Col") as CollisionShape3D).shape as BoxShape3D
			var centre := body.global_position
			var lo := centre[other] - shape.size[other] * 0.5 + 0.01
			var hi := centre[other] + shape.size[other] * 0.5 - 0.01
			var top := centre.y + shape.size.y * 0.5
			for i in RAY_ALONG_SAMPLES:
				var from := Vector3.ZERO
				from[axis] = float(edges[body])
				from[other] = lo + (hi - lo) * float(i) / float(RAY_ALONG_SAMPLES - 1)
				from.y = top + RAY_ABOVE
				var to := from
				to.y = top - RAY_BELOW
				rays += 1
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to)).is_empty():
					misses.append("%s@%s" % [body.name, loop])
	assert_gt(rays, 0, "%s: no rays cast" % label)
	assert_eq(
		misses, [],
		"%s: %s of %s rays on pinned edges fell through (%s bodies, %s skipped as not float32-exact)"
		% [label, misses.size(), rays, bodies.size(), skipped]
	)
	gut.p("%s: %s rays, %s bodies, %s skipped" % [label, rays, bodies.size(), skipped])


func test_the_slice_keeps_every_pinned_edge_bit_identical_at_every_loop() -> void:
	var slice := load("res://scenes/slice.tscn").instantiate() as Slice
	add_child_autofree(slice)
	await wait_physics_frames(2)
	_assert_pinned_edges_hold(slice, "slice")


func test_the_kitchen_keeps_every_pinned_edge_bit_identical_at_every_loop() -> void:
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	_assert_pinned_edges_hold(kitchen, "kitchen")


func test_rays_on_every_slice_pinned_edge_hit_at_every_loop() -> void:
	var slice := load("res://scenes/slice.tscn").instantiate() as Slice
	add_child_autofree(slice)
	await wait_physics_frames(2)
	await _assert_rays_on_pinned_edges_hit(slice, "slice")


func test_rays_on_every_kitchen_pinned_edge_hit_at_every_loop() -> void:
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	await _assert_rays_on_pinned_edges_hit(kitchen, "kitchen")


## #26 place control on the kitchen: the 6 m path-relative fall from its sidecar, its own fog
## (0.0025 /m), a sheet sized to the 100x room, and its chasm and barrier lips out of wall rides.
func test_the_kitchen_carries_its_place_control() -> void:
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	assert_eq(kitchen.course_spec().fall_depth, 6.0)
	assert_eq(kitchen.course_spec().fall_y, -6.0, "lowest ridden top (the worktops, y 0) - 6 m")
	kitchen.loop_logic.loop_count = PLATEAU
	kitchen.apply_erosion()
	var env := (kitchen.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_almost_eq(env.fog_density, 0.0025, 0.0000001)
	var sheet := kitchen.get_node("VoidWall/Sheet") as MeshInstance3D
	assert_eq((sheet.mesh as BoxMesh).size, Vector3(1000, 480, 500))
	var lips: Array[String] = []
	for body in kitchen.get_node("PLAY").get_children():
		if body.is_in_group(Player.NO_RIDE_GROUP):
			lips.append(String(body.name))
	lips.sort()
	assert_eq(lips, [
		"WorktopL0_1", "WorktopL1_1", "WorktopL1_4", "WorktopL2_0", "WorktopL2_1",
		"WorktopR0_0", "WorktopR0_1", "WorktopR1_0", "WorktopR1_1", "WorktopR2_0", "WorktopR2_1",
	] as Array[String])


# --- leg frames on built fixtures (#26) --------------------------------------------------------


## A level slab (top at `top`, 1 m thick) built straight onto the zone, outside its sidecar: the
## collector walks every `StaticBody3D` under the course, so it is audited like any other box.
func _slab(box_name: String, x: Vector2, z: Vector2, top := 0.0) -> void:
	var body := StaticBody3D.new()
	body.name = box_name
	body.position = Vector3((x.x + x.y) * 0.5, top - 0.5, (z.x + z.y) * 0.5)
	var col := CollisionShape3D.new()
	col.name = "Col"
	var shape := BoxShape3D.new()
	shape.size = Vector3(x.y - x.x, 1.0, z.y - z.x)
	col.shape = shape
	body.add_child(col)
	_zone.add_child(body)


func _line(points: Array) -> void:
	var curve := Curve3D.new()
	# Nothing reads the line's up vectors, and Godot errors baking them on some vertical turns.
	curve.up_vector_enabled = false
	for point in points:
		curve.add_point(point)
	(_zone.get_node("CoursePath") as Path3D).curve = curve


func _all_span_ids(audit: CourseAudit) -> Array[String]:
	var ids: Array[String] = []
	for leg in audit.legs().size():
		for row in audit.survey_boxes(0, leg)["spans"] as Array:
			ids.append(str((row as Dictionary)["id"]))
	return ids


func _assert_no_span_between(ids: Array[String], one: Array, other: Array) -> void:
	for a in one:
		for b in other:
			for id in ["%s>%s" % [a, b], "%s>%s" % [b, a]]:
				assert_false(ids.has(id), "cross-leg span %s" % id)


## A U-turn whose return leg runs beside the outbound one. `U_A` is wide enough to reach into the
## return leg, so it belongs to both; `U_E` lies on the return leg only, ahead of `U_A` in leg 0's
## frame and overlapping it. Each floor offers one successor, so `U_E` answering leg 0 would be a
## false span hiding the real `U_A>U_B`.
func test_a_parallel_return_leg_never_answers_the_outbound_leg() -> void:
	_line([Vector3(1000, 0, 0), Vector3(1000, 0, -60), Vector3(1040, 0, -60), Vector3(1040, 0, 10)])
	_slab("U_A", Vector2(985, 1030), Vector2(-20, 0))
	_slab("U_B", Vector2(985, 1015), Vector2(-50, -40))
	_slab("U_E", Vector2(1025, 1055), Vector2(-35, -25))
	_slab("U_F", Vector2(1032, 1055), Vector2(-23, -15))
	var audit := CourseAudit.new(_zone)
	assert_eq(audit.legs().size(), 3)
	var ids := _all_span_ids(audit)
	assert_true(ids.has("U_A>U_B"), str(ids))
	assert_true(ids.has("U_E>U_F"), "the return leg keeps its own span: %s" % str(ids))
	_assert_no_span_between(ids, ["U_A", "U_B"], ["U_E", "U_F"])


## A leg stacked 20 m above leg 0, running the same heading: `S_U` hangs over the `S_A>S_B` gap.
## Neither level may answer the other's successor search.
func test_a_stacked_leg_never_answers_the_leg_below_or_above() -> void:
	_line([
		Vector3(2000, 0, 0), Vector3(2000, 0, -50), Vector3(2020, 0, -50), Vector3(2020, 0, 20),
		Vector3(2020, 20, 20), Vector3(2000, 20, 20), Vector3(2000, 20, -50)
	])
	_slab("S_A", Vector2(1997, 2003), Vector2(-20, 0))
	_slab("S_B", Vector2(1997, 2003), Vector2(-45, -30))
	_slab("S_U", Vector2(1997, 2003), Vector2(-28, -22), 20.0)
	_slab("S_V", Vector2(1997, 2003), Vector2(-45, -35), 20.0)
	var audit := CourseAudit.new(_zone)
	assert_eq(audit.legs().size(), 5)
	var ids := _all_span_ids(audit)
	assert_true(ids.has("S_A>S_B"), str(ids))
	assert_true(ids.has("S_U>S_V"), str(ids))
	_assert_no_span_between(ids, ["S_A", "S_B"], ["S_U", "S_V"])


## A turn with nothing under it has no surface to name, so its junction reports as `corner <n>`
## — undeclarable by construction, a FAIL until a ruling or a deck under the turn.
func test_a_turn_over_void_reports_as_a_numbered_corner() -> void:
	_line([Vector3(2000, 0, 0), Vector3(2000, 0, -50), Vector3(2020, 0, -50)])
	_slab("S_A", Vector2(1997, 2003), Vector2(-20, 0))
	var survey := CourseAudit.new(_zone).survey_boxes(0, 0)
	assert_eq(str(((survey["junctions"] as Array)[0] as Dictionary)["id"]), "corner 0")
	var keys: Array[String] = []
	for f in CourseSweep.sweep(survey, {}):
		keys.append("%s:%s" % [f["law"], f["subject"]])
	assert_true(keys.has("junction:corner 0"), str(keys))


# --- decks beneath and above, and the zig-zag (#30) ----------------------------------------------


## The union of every leg's spans at one loop, id -> length, under one method; the two methods must
## agree on every leg, so either survey stands for both.
func _spans_under_both_methods(audit: CourseAudit, loop := 0) -> Dictionary:
	var box_spans := {}
	var ray_spans := {}
	for leg in audit.legs().size():
		var box := audit.survey_boxes(loop, leg)
		var ray: Dictionary = await audit.survey_rays(loop, leg)
		assert_eq(audit.disagreements(box, ray), [] as Array[Dictionary], "leg %d" % leg)
		for row in box["spans"] as Array:
			box_spans[str(row["id"])] = float(row["span"])
		for row in ray["spans"] as Array:
			ray_spans[str(row["id"])] = float(row["span"])
	assert_eq(ray_spans.keys(), box_spans.keys())
	return box_spans


func _assert_no_far_end(spans: Dictionary, far: String) -> void:
	for id in spans:
		assert_ne(str(id).get_slice(">", 1), far, "false span %s" % id)


## The route comes back and runs BENEATH leg 0, same heading, 60 m down. `B_L` starts inside the
## `B_A>B_B` gap, so it sorts ahead of `B_B`: answering would invent a span and hide the real one.
func test_a_later_leg_running_beneath_never_answers_the_leg_above() -> void:
	_line([
		Vector3(3000, 60, 0), Vector3(3000, 60, -60), Vector3(3040, 60, -60),
		Vector3(3040, 0, -60), Vector3(3040, 0, 20), Vector3(3000, 0, 20), Vector3(3000, 0, -100)
	])
	_slab("B_A", Vector2(2995, 3005), Vector2(-20, 0), 60.0)
	_slab("B_B", Vector2(2995, 3005), Vector2(-65, -30), 60.0)
	_slab("B_L", Vector2(2995, 3005), Vector2(-100, -24))
	var audit := CourseAudit.new(_zone)
	assert_eq(audit.legs().size(), 5)
	var spans := await _spans_under_both_methods(audit)
	assert_almost_eq(float(spans.get("B_A>B_B", -1.0)), 10.0, 0.001, str(spans))
	_assert_no_far_end(spans, "B_L")


## The deck straight on past the corner is 60 m UP, out of any jump's reach.
func test_a_deck_above_the_launch_past_a_corner_never_answers() -> void:
	_line([
		Vector3(3000, 0, 0), Vector3(3000, 0, -50), Vector3(3040, 0, -50),
		Vector3(3040, 60, -50), Vector3(3040, 60, -90)
	])
	_slab("H_A", Vector2(2995, 3005), Vector2(-55, 0))
	_slab("H_C", Vector2(2990, 3050), Vector2(-90, -70), 60.0)
	var audit := CourseAudit.new(_zone)
	assert_eq(audit.legs().size(), 3)
	_assert_no_far_end(await _spans_under_both_methods(audit), "H_C")


## A level zig-zag (−z, +x, −z) under boxes wide enough to reach across both −z legs. Every gap
## between neighbouring decks is one span, the middle leg's along +x included, and none is skipped.
func test_a_zig_zag_of_wide_boxes_yields_each_neighbouring_gap_and_no_other() -> void:
	_line([
		Vector3(3000, 0, 0), Vector3(3000, 0, -40), Vector3(3030, 0, -40), Vector3(3030, 0, -100)
	])
	_slab("Z_A", Vector2(2985, 3045), Vector2(-20, 0))
	_slab("Z_B1", Vector2(2985, 3010), Vector2(-50, -30))
	_slab("Z_B2", Vector2(3020, 3045), Vector2(-52, -32))
	_slab("Z_C", Vector2(2985, 3045), Vector2(-80, -60))
	_slab("Z_D", Vector2(2985, 3045), Vector2(-110, -90))
	var audit := CourseAudit.new(_zone)
	assert_eq(audit.legs().size(), 3)
	var spans := await _spans_under_both_methods(audit)
	var want := {
		"Z_A>Z_B1": 10.0, "Z_A>Z_B2": 12.0, "Z_B1>Z_B2": 10.0, "Z_B1>Z_C": 10.0,
		"Z_B2>Z_C": 8.0, "Z_C>Z_D": 10.0,
	}
	var zig_zag: Array = spans.keys().filter(func(id: String) -> bool: return id.begins_with("Z_"))
	zig_zag.sort()
	assert_eq(zig_zag, want.keys())
	for id in want:
		assert_almost_eq(float(spans.get(id, -1.0)), float(want[id]), 0.001, id)


# --- landings made of abutting floors (#25) ------------------------------------------------------

const LANDING := "J_N>J_F"


func _clear_slabs() -> void:
	_zone._erodable = _zone._erodable.filter(func(entry: Dictionary) -> bool:
		return not str((entry["body"] as Node).name).begins_with("J_")
	)
	for slab in _zone.get_children():
		if str(slab.name).begins_with("J_"):
			_zone.remove_child(slab)
			slab.free()


func _erode_along_z(box_name: String, erode_min: float, anchor: int) -> void:
	var body := _zone.get_node(box_name) as StaticBody3D
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	var box := BoxMesh.new()
	box.size = ((body.get_node("Col") as CollisionShape3D).shape as BoxShape3D).size
	mesh.mesh = box
	body.add_child(mesh)
	body.set_meta("erode_axis", 2)
	body.set_meta("erode_min", erode_min)
	body.set_meta("erode_anchor", anchor)
	body.add_to_group("erodable")
	_zone._cache_erodable()


## The jump every landing case shares, down −z over an 8 m gap: launch `J_N` onto `J_F`, 2.5 m
## wide with its near lip at z −28. `J_N` is exactly as wide as `J_F`, so a landing wider than it
## also shows the launch floor does not bound the width.
func _landing_jump() -> void:
	_clear_slabs()
	_line([Vector3(3000, 0, 0), Vector3(3000, 0, -60)])
	_slab("J_N", Vector2(3000, 3002.5), Vector2(-20, 0))
	_slab("J_F", Vector2(3000, 3002.5), Vector2(-50, -28))


## Surveyed with every `J_` slab a floor unless `roles` says otherwise: each method reads `width`
## on its own, and the two agree.
func _assert_landing(width: float, roles := {}, loop := 0, label := "") -> void:
	var surfaces := {}
	for body in _zone.find_children("J_*", "PhysicsBody3D", true, false):
		surfaces[str(body.name)] = {"role": roles.get(str(body.name), "floor")}
	surfaces.merge({"J_Part1": {"role": "floor"}, "J_Part2": {"role": "floor"}})
	var audit := CourseAudit.new(_zone, {"surfaces": surfaces})
	var box := audit.survey_boxes(loop)
	var ray: Dictionary = await audit.survey_rays(loop)
	assert_eq(audit.disagreements(box, ray), [] as Array[Dictionary], label)
	for survey in [box, ray]:
		assert_almost_eq(
			_landing_width(survey), width, 0.005, "%s %s" % [survey["method"], label]
		)


func _landing_width(survey: Dictionary) -> float:
	for row in survey["spans"] as Array:
		if str(row["id"]) == LANDING:
			return float(row["landing_width"])
	return -1.0


## The kitchen's worktop: a strip eroding toward the fixed slab it abuts (2.5 -> 0.25 m).
func test_a_landing_is_the_eroding_strip_plus_the_slab_it_abuts_at_every_loop() -> void:
	_landing_jump()
	_slab("J_S", Vector2(3002.5, 3008), Vector2(-50, -28))
	var strip := _zone.get_node("J_F") as StaticBody3D
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.mesh = BoxMesh.new()
	strip.add_child(mesh)
	strip.set_meta("erode_axis", 0)
	strip.set_meta("erode_min", 0.25)
	strip.set_meta("erode_anchor", 1.0)
	strip.add_to_group(Course.EROSION_GROUP)
	_zone._cache_erodable()
	for loop in PLATEAU + 1:
		await _assert_landing(8.0 - 0.45 * loop, {}, loop, "loop %d" % loop)


func test_a_slot_ends_the_landing() -> void:
	_landing_jump()
	_slab("J_S", Vector2(3002.6, 3008), Vector2(-50, -28))
	await _assert_landing(2.5)


## The capsule (radius 0.35 m) climbs a lip only while it touches it below the floor limit:
## 0.35 x (1 − cos 38°) = 0.074 m. Player.gd walks over 0.076 m and stops dead at 0.080 m.
func test_a_lip_the_rider_walks_over_does_not_end_the_landing() -> void:
	_landing_jump()
	_slab("J_S", Vector2(3002.5, 3008), Vector2(-50, -28), 0.06)
	_slab("J_T", Vector2(2996, 3000), Vector2(-50, -28), -0.06)
	await _assert_landing(12.0)


func test_a_height_step_ends_the_landing() -> void:
	_landing_jump()
	_slab("J_S", Vector2(3002.5, 3008), Vector2(-50, -28), 0.09)
	_slab("J_T", Vector2(2996, 3000), Vector2(-50, -28), -0.09)
	await _assert_landing(2.5)


func test_only_a_floor_role_widens_the_landing() -> void:
	_landing_jump()
	_slab("J_S", Vector2(3002.5, 3008), Vector2(-50, -28))
	for role in CourseDecl.ROLES + ([""] as Array[String]):
		var width := 8.0 if CourseDecl.FLOOR_ROLES.has(role) else 2.5
		await _assert_landing(width, {"J_S": role}, 0, "role '%s'" % role)


## Neither neighbour is under the player who just makes the jump: one starts 0.3 m past the lip,
## the other stops 0.3 m past it.
func test_a_neighbour_must_be_there_at_the_lip_and_past_it() -> void:
	_landing_jump()
	_slab("J_S", Vector2(3002.5, 3008), Vector2(-50, -28.3))
	_slab("J_T", Vector2(2996, 3000), Vector2(-28.3, -21))
	await _assert_landing(2.5)


func test_a_neighbour_starting_metres_deeper_does_not_widen_the_landing() -> void:
	_landing_jump()
	_slab("J_S", Vector2(3002.5, 3008), Vector2(-50, -32))
	await _assert_landing(2.5)


func test_abutting_floors_chain_and_stop_at_the_first_slot() -> void:
	_landing_jump()
	_slab("J_U", Vector2(3006, 3011), Vector2(-50, -28))
	_slab("J_S", Vector2(3002.5, 3006), Vector2(-50, -28))
	_slab("J_T", Vector2(2996, 3000), Vector2(-50, -28))
	_slab("J_V", Vector2(3011.5, 3020), Vector2(-50, -28))
	await _assert_landing(15.0)


## A floor that meets the landing's edge and then falls away at 10° is not level ground.
func test_a_floor_sloping_away_from_the_landing_does_not_widen_it() -> void:
	_landing_jump()
	_slab("J_S", Vector2(3002.5, 3007.5), Vector2(-50, -28))
	var slope := _zone.get_node("J_S") as StaticBody3D
	slope.rotation.z = deg_to_rad(-10.0)
	slope.position = Vector3(3002.5, 0, -39) + slope.basis * Vector3(2.5, -0.5, 0)
	await wait_physics_frames(1)
	await _assert_landing(2.5)


## The same reading on a leg turned a quarter: along +x, `J_S` lies beside the landing and starts
## with it; `J_T` abuts the other side but starts 4 m deeper.
func test_a_landing_on_a_turned_leg_is_read_at_its_own_lip() -> void:
	_line([Vector3(3000, 0, 0), Vector3(3060, 0, 0)])
	_slab("J_N", Vector2(3000, 3020), Vector2(0, 2.5))
	_slab("J_F", Vector2(3028, 3050), Vector2(0, 2.5))
	_slab("J_S", Vector2(3028, 3050), Vector2(2.5, 8))
	_slab("J_T", Vector2(3032, 3050), Vector2(-4, 0))
	await _assert_landing(8.0)


# --- only floor a rider can land and run on (#25) -------------------------------------------------

const SEAM := 3002.5  ## the landing's +x edge in `_landing_jump`
const LIP := -28.0
const TALL := 1.8  ## the player's capsule, m


## A box given by its extents, so a case reads as "this stands from here to there".
func _block(box_name: String, x: Vector2, y: Vector2, z := Vector2(-50, -28)) -> StaticBody3D:
	_slab(box_name, x, z, y.y)
	var body := _zone.get_node(box_name) as StaticBody3D
	var shape := (body.get_node("Col") as CollisionShape3D).shape as BoxShape3D
	shape.size.y = y.y - y.x
	body.position.y = (y.x + y.y) * 0.5
	return body


## The landing with the 5.5 m slab `J_S` abutting it: 8 m, less whatever the case takes away.
func _landing_and_slab() -> void:
	_landing_jump()
	_slab("J_S", Vector2(SEAM, 3008), Vector2(-50, LIP))


func test_anything_in_the_riders_height_ends_the_landing_whatever_its_role() -> void:
	for role in CourseDecl.ROLES + ([""] as Array[String]):
		_landing_and_slab()
		_block("J_C", Vector2(3004, 3004.3), Vector2(0, 1))
		await _assert_landing(4.0, {"J_C": role}, 0, "role '%s'" % role)


func test_a_wall_or_curb_at_the_seam_keeps_the_landing_to_its_own_width() -> void:
	for height in [0.1, 1.0, 5.0]:
		_landing_and_slab()
		_block("J_C", Vector2(SEAM, SEAM + 0.3), Vector2(0, height))
		await _assert_landing(2.5, {"J_C": "prop"}, 0, "%.1f m tall" % height)
	_landing_and_slab()
	_block("J_C", Vector2(SEAM, 3008), Vector2(0, 1))
	await _assert_landing(2.5, {"J_C": "prop"}, 0, "a prop over the whole slab")


## The same on the landing's other side.
func test_an_obstacle_or_a_hole_on_the_left_ends_the_landing_there() -> void:
	_landing_jump()
	_slab("J_S", Vector2(2990, 3000), Vector2(-50, LIP))
	await _assert_landing(12.5, {}, 0, "clear")
	_block("J_C", Vector2(2996, 2996.04), Vector2(0, 1))
	await _assert_landing(6.46, {"J_C": "prop"}, 0, "fence")
	_landing_jump()
	_slab("J_S", Vector2(2990, 3000), Vector2(-30, LIP))
	await _assert_landing(2.5, {}, 0, "2 m deep")


## 4 cm thick: between the two floors, on the slab, or running across the lane.
func test_a_fence_thinner_than_a_seam_ends_the_landing() -> void:
	_landing_jump()
	_block("J_C", Vector2(SEAM, SEAM + 0.04), Vector2(-2, 2))
	_slab("J_S", Vector2(SEAM + 0.04, 3008), Vector2(-50, LIP))
	await _assert_landing(2.5, {"J_C": "ride_wall"}, 0, "between the floors")
	_landing_and_slab()
	_block("J_C", Vector2(3004, 3004.04), Vector2(0, 2))
	await _assert_landing(4.0, {"J_C": "ride_wall"}, 0, "along the slab")
	for at: float in [-28.02, -29.53, -30.98]:
		_landing_and_slab()
		_block("J_C", Vector2(3004, 3008), Vector2(0, 2), Vector2(at - 0.01, at + 0.01))
		await _assert_landing(4.0, {"J_C": "ride_wall"}, 0, "across the slab at %.2f" % at)
	_landing_and_slab()
	_block("J_C", Vector2(3004, 3008), Vector2(0, 2), Vector2(-31.05, -31.01))
	await _assert_landing(8.0, {"J_C": "ride_wall"}, 0, "past the runout")


## Hanging into the rider's height counts; clearing it, by however little, does not.
func test_an_overhang_ends_the_landing_only_within_the_riders_height() -> void:
	for y: Vector2 in [Vector2(0.5, 1.5), Vector2(1.0, 1.01), Vector2(TALL - 0.02, 3)]:
		_landing_and_slab()
		_block("J_C", Vector2(3004, 3008), y)
		await _assert_landing(4.0, {"J_C": "ceiling"}, 0, "hanging at %s" % y)
	_landing_and_slab()
	_block("J_C", Vector2(3004, 3008), Vector2(TALL, 3))
	await _assert_landing(8.0, {"J_C": "ceiling"}, 0, "clear of the rider")


## A walk-over lip is no obstacle, but it is floor only if its role says so.
func test_a_low_kerb_ends_the_landing_unless_it_is_floor() -> void:
	for role: String in ["prop", "floor"]:
		_landing_and_slab()
		_block("J_C", Vector2(3004, 3004.3), Vector2(0, 0.06))
		await _assert_landing(4.0 if role == "prop" else 8.0, {"J_C": role}, 0, role)


## The run is walked from the landing's middle: past a fence on the landing itself nothing counts,
## while its own width stands (an obstacle there is older debt, and never narrowed a landing).
func test_a_fence_on_the_landing_cuts_off_the_floor_behind_it() -> void:
	_landing_and_slab()
	_block("J_C", Vector2(3002.3, 3002.34), Vector2(0, 1))
	await _assert_landing(2.5, {"J_C": "prop"}, 0, "on the slab's side")
	_landing_and_slab()
	_block("J_C", Vector2(3000.3, 3000.34), Vector2(0, 1))
	await _assert_landing(8.0, {"J_C": "prop"}, 0, "on the far side")


func test_a_yawed_obstacle_ends_the_landing_at_its_own_corner() -> void:
	_landing_and_slab()
	var crate := _block("J_C", Vector2(3004.5, 3005.5), Vector2(0, 1), Vector2(-30, -29))
	crate.rotation.y = deg_to_rad(45.0)
	await _assert_landing(5.0 - sqrt(0.5), {"J_C": "prop"})


## Its foot stands past the runout, and it leans back over the last half metre.
func test_a_leaning_obstacle_ends_the_landing_where_it_leans_in() -> void:
	_landing_and_slab()
	var plank := _block("J_C", Vector2(3004, 3006), Vector2(0, 4), Vector2(-31.7, -31.5))
	await _assert_landing(8.0, {"J_C": "prop"}, 0, "upright")
	plank.rotation.x = deg_to_rad(30.0)
	plank.position = Vector3(3005, 0, -31.6) + plank.basis.y * 2.0
	await _assert_landing(4.0, {"J_C": "prop"}, 0, "leaning")
	plank.rotation.x = deg_to_rad(45.0)
	plank.position = Vector3(3005, 0, -33.2) + plank.basis.y * 2.0
	await _assert_landing(8.0, {"J_C": "prop"}, 0, "leaning in overhead, past the rider's height")


## The boxes know nothing of a cylinder; only the physics space does. The two methods must split.
func test_the_ray_pass_finds_an_obstacle_the_box_metadata_lacks() -> void:
	_landing_and_slab()
	var post := StaticBody3D.new()
	post.name = "J_C"
	post.position = Vector3(3005, 1, -29.53)
	var col := CollisionShape3D.new()
	col.shape = CylinderShape3D.new()
	(col.shape as CylinderShape3D).radius = 0.02
	post.add_child(col)
	_zone.add_child(post)
	var surfaces := {}
	for box_name in ["J_N", "J_F", "J_S"]:
		surfaces[box_name] = {"role": "floor"}
	var audit := CourseAudit.new(_zone, {"surfaces": surfaces})
	var box := audit.survey_boxes(0)
	var ray: Dictionary = await audit.survey_rays(0)
	assert_eq(_landing_width(box), 8.0)
	assert_almost_eq(_landing_width(ray), 4.98, 0.005)
	assert_eq(audit.disagreements(box, ray).size(), 1)


func test_a_neighbour_counts_only_when_it_runs_the_whole_runout() -> void:
	for depth: float in [0.55, 1.5, 2.9]:
		_landing_jump()
		_slab("J_S", Vector2(SEAM, 3008), Vector2(LIP - depth, LIP))
		await _assert_landing(2.5, {}, 0, "%.2f m deep" % depth)
	_landing_jump()
	_slab("J_S", Vector2(SEAM, 3008), Vector2(LIP - CourseLaw.CHASM_RUNOUT_MIN, LIP))
	await _assert_landing(8.0, {}, 0, "the whole runout")


## Anywhere along the runout; under `MIN_SPAN` two floors abut, along the leg as across it.
func test_a_hole_in_the_neighbour_ends_the_landing() -> void:
	for hole: Vector2 in [
		Vector2(28.06, 28.48), Vector2(28.51, 28.57), Vector2(29.47, 29.53), Vector2(30.9, 30.96)
	]:
		_landing_jump()
		_slab("J_S", Vector2(SEAM, 3008), Vector2(-hole.x, LIP))
		_slab("J_T", Vector2(SEAM, 3008), Vector2(-50, -hole.y))
		await _assert_landing(2.5, {}, 0, "hole %s" % hole)
	for hole: Vector2 in [Vector2(28.0, 28.04), Vector2(29.48, 29.52)]:
		_landing_jump()
		_slab("J_S", Vector2(SEAM, 3008), Vector2(-hole.x, LIP + 1.0))
		_slab("J_T", Vector2(SEAM, 3008), Vector2(-50, -hole.y))
		await _assert_landing(8.0, {}, 0, "seam %s" % hole)


## Each is rolled over on its own, so two 0.04 m seams never add up to a hole.
func test_seams_apart_along_the_runout_do_not_add_up() -> void:
	_landing_jump()
	_slab("J_S", Vector2(SEAM, 3008), Vector2(-28.5, LIP))
	_slab("J_T", Vector2(SEAM, 3008), Vector2(-29.5, -28.54))
	_slab("J_U", Vector2(SEAM, 3008), Vector2(-50, -29.54))
	await _assert_landing(8.0)


## The floor behind a landing shallower than the runout is not this law's business.
func test_a_shallow_landing_asks_its_neighbour_for_its_own_depth_only() -> void:
	for depth: float in [1.0, 0.9]:
		_landing_jump()
		_slab("J_S", Vector2(SEAM, 3008), Vector2(LIP - depth, LIP))
		var landing := _zone.get_node("J_F") as StaticBody3D
		((landing.get_node("Col") as CollisionShape3D).shape as BoxShape3D).size.z = 1.0
		landing.position.z = LIP - 0.5
		await _assert_landing(8.0 if depth == 1.0 else 2.5, {}, 0, "%.1f m deep" % depth)


## Two floors share the depth: the narrower one bounds the run, and they must meet each other, in
## plan and in height, as each meets the landing.
func test_two_neighbours_sharing_the_depth_count_only_as_one_floor() -> void:
	var cases := {
		"flush": [-29.5, 0.0, 0.0, 5.0],
		"a hole between them": [-29.8, 0.0, 0.0, 2.5],
		"a walk-over lip between them": [-29.5, 0.03, -0.03, 5.0],
		"a step between them": [-29.5, 0.06, -0.06, 2.5],
	}
	for label: String in cases:
		var case: Array = cases[label]
		_landing_jump()
		_slab("J_S", Vector2(SEAM, 3008), Vector2(-29.5, LIP), case[1])
		_slab("J_T", Vector2(SEAM, 3005), Vector2(-50, case[0]), case[2])
		await _assert_landing(case[3], {}, 0, label)


func test_a_hole_opening_in_the_neighbour_at_a_later_loop_ends_the_landing() -> void:
	_landing_jump()
	_slab("J_S", Vector2(SEAM, 3008), Vector2(-32, LIP))
	_erode_along_z("J_S", 2.0, 1)
	for loop in PLATEAU + 1:
		var deep := 4.0 - 2.0 * ErosionLogic.world_scale(loop) >= CourseLaw.CHASM_RUNOUT_MIN
		await _assert_landing(8.0 if deep else 2.5, {}, loop, "far end, loop %d" % loop)
	_landing_jump()
	_slab("J_S", Vector2(SEAM, 3008), Vector2(-29, LIP))
	_slab("J_T", Vector2(SEAM, 3008), Vector2(-50, -29))
	_erode_along_z("J_T", 16.0, -1)
	for loop in PLATEAU + 1:
		await _assert_landing(8.0 if loop == 0 else 2.5, {}, loop, "the seam, loop %d" % loop)


func test_a_neighbour_narrower_than_the_player_adds_only_its_own_width() -> void:
	_landing_jump()
	_slab("J_S", Vector2(SEAM, SEAM + 0.3), Vector2(-50, LIP))
	await _assert_landing(2.8, {}, 0, "0.3 m")
	_block("J_C", Vector2(SEAM + 0.3, SEAM + 0.34), Vector2(-1, 1))
	_slab("J_T", Vector2(SEAM + 0.34, 3008), Vector2(-50, LIP))
	await _assert_landing(2.8, {"J_C": "ride_wall"}, 0, "0.3 m, then a fence")
	_landing_jump()
	_slab("J_S", Vector2(SEAM, SEAM + 0.04), Vector2(-50, LIP))
	await _assert_landing(2.54, {}, 0, "0.04 m")


func test_a_seam_abuts_and_a_slot_does_not() -> void:
	for gap: float in [0.04, 0.06]:
		_landing_jump()
		_slab("J_S", Vector2(SEAM + gap, 3008), Vector2(-50, LIP))
		await _assert_landing(8.0 if gap == 0.04 else 2.5, {}, 0, "%.2f m" % gap)


## The capsule meets a lip at a floor angle up to r·(1 − cos 38°) = 0.0742 m, up or down.
func test_the_lip_ends_at_the_height_the_capsule_rolls_over() -> void:
	for lip: float in [0.074, -0.074, 0.0745, -0.0745]:
		_landing_jump()
		_slab("J_S", Vector2(SEAM, 3008), Vector2(-50, LIP), lip)
		await _assert_landing(8.0 if absf(lip) == 0.074 else 2.5, {}, 0, "%.4f m" % lip)


## The audit looks at the course, not at whoever stands on it.
func test_the_player_on_the_neighbour_is_no_obstacle() -> void:
	_landing_and_slab()
	var player := _zone.get_node("Player") as CharacterBody3D
	player.disable_mode = CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.position = Vector3(3005, 0.01, -29)
	await _assert_landing(8.0)


## The rider steps onto the plate and down again; past the plate the slab runs on bare.
func test_a_plate_lying_on_the_neighbour_carries_the_run_over_it() -> void:
	for z: Vector2 in [Vector2(-29, LIP), Vector2(-30, -29)]:
		for high: float in [0.05, 0.01]:
			_landing_and_slab()
			_block("J_C", Vector2(3004, 3006), Vector2(-0.1, high), z)
			await _assert_landing(8.0, {}, 0, "%s m floor plate %s" % [high, z])
			await _assert_landing(4.0, {"J_C": "prop"}, 0, "%s m prop plate %s" % [high, z])


## Behind the square slab at the lip a level one lies askew: its far edge draws in with depth, so
## the run ends where that edge stands at the runout's end.
func test_a_neighbour_lying_askew_counts_to_its_narrowest() -> void:
	_landing_jump()
	_slab("J_S", Vector2(SEAM, 3008), Vector2(-29.2, LIP))
	_slab("J_T", Vector2(SEAM, 3003), Vector2(-50, -29.2))
	_slab("J_U", Vector2(3002, 3005), Vector2(-48.5, -28.5))
	(_zone.get_node("J_U") as Node3D).rotation.y = deg_to_rad(3.0)
	var edge := 3003.5 + 1.5 / cos(deg_to_rad(3.0)) + (-31.0 + 38.5) * tan(deg_to_rad(3.0))
	await _assert_landing(edge - 3000.0)


## Each link is measured from the floor before it, not from the landing.
func test_a_chain_climbs_or_drops_one_lip_at_a_time() -> void:
	for top: float in [0.12, -0.06]:
		_landing_jump()
		_slab("J_S", Vector2(SEAM, 3005), Vector2(-50, LIP), 0.06)
		_slab("J_T", Vector2(3005, 3008), Vector2(-50, LIP), top)
		await _assert_landing(8.0 if top > 0.0 else 5.0, {}, 0, "next at %.2f" % top)


## The rider stands on the upper of two overlapping floors, whichever was collected first.
func test_the_upper_of_two_overlapping_floors_carries_the_run() -> void:
	for order: Array in [["J_S", "J_T"], ["J_T", "J_S"]]:
		_landing_jump()
		_slab(order[0], Vector2(SEAM, 3005), Vector2(-50, LIP), 0.06)
		_slab(order[1], Vector2(SEAM, 3005), Vector2(-50, LIP))
		_slab("J_U", Vector2(3005, 3008), Vector2(-50, LIP), 0.12)
		await _assert_landing(8.0, {}, 0, "upper %s" % order[0])
	_landing_jump()
	_slab("J_S", Vector2(SEAM, 3005), Vector2(-50, LIP))
	_slab("J_T", Vector2(SEAM, 3005), Vector2(-50, LIP), 0.12)
	await _assert_landing(2.5, {}, 0, "the upper one is a step")


## Askew or tilted, a landing keeps its own width: it has no one edge or height for a neighbour to
## meet. The yawed one swings 1.7 m clear of the slab at its lip; the tilted ones meet it only there.
func test_a_landing_askew_or_tilted_is_never_widened() -> void:
	_landing_jump()
	var landing := _zone.get_node("J_F") as StaticBody3D
	landing.rotation.y = deg_to_rad(-10.0)
	var own := 2.5 / cos(deg_to_rad(10.0))
	_slab("J_S", Vector2(3001.25 + own * 0.5 + 0.01, 3008), Vector2(-32, LIP))
	await _assert_landing(own, {}, 0, "yawed 10°")
	for tilt: float in [1.0, 5.0]:
		_landing_and_slab()
		landing = _zone.get_node("J_F") as StaticBody3D
		landing.rotation.x = deg_to_rad(-tilt)
		landing.position = Vector3(3001.25, 0, LIP) - landing.basis * Vector3(0, 0.5, 11)
		await _assert_landing(2.5, {}, 0, "tilted %d°" % tilt)


## 2° is inside `level`'s tolerance, yet over 5.5 m it falls 0.19 m.
func test_a_neighbour_tilted_a_little_is_not_level_floor() -> void:
	_landing_and_slab()
	var slab := _zone.get_node("J_S") as StaticBody3D
	slab.rotation.z = deg_to_rad(-2.0)
	slab.position = Vector3(SEAM, 0, -39) + slab.basis * Vector3(2.75, -0.5, 0)
	await _assert_landing(2.5)


## A body of several colliders has no role of its own (issue #9), so neither pass calls it floor.
func test_a_multi_shape_body_never_widens_the_landing() -> void:
	_landing_and_slab()
	var body := _zone.get_node("J_S") as StaticBody3D
	var part := body.get_node("Col") as CollisionShape3D
	var twin := part.duplicate() as CollisionShape3D
	part.name = "J_Part1"
	twin.name = "J_Part2"
	twin.position.x = 5.5
	body.add_child(twin)
	await _assert_landing(2.5)


## Turned legs, down +x and −x: the same slab, clear, then fenced, then holed.
func test_obstacles_and_holes_are_found_on_turned_legs() -> void:
	for heading: float in [1.0, -1.0]:
		for case: String in ["clear", "fence", "hole"]:
			_clear_slabs()
			_line([Vector3(3000, 0, 0), Vector3(3000 + 60 * heading, 0, 0)])
			var x := func(from: float, to: float) -> Vector2:
				var a := 3000 + from * heading
				var b := 3000 + to * heading
				return Vector2(minf(a, b), maxf(a, b))
			_slab("J_N", x.call(0, 20), Vector2(0, 2.5))
			_slab("J_F", x.call(28, 50), Vector2(0, 2.5))
			_slab("J_S", x.call(28, 30.5 if case == "hole" else 50.0), Vector2(2.5, 8))
			if case == "fence":
				_block("J_C", x.call(29.51, 29.55), Vector2(0, 1), Vector2(4, 8))
			var want: float = {"clear": 8.0, "fence": 4.0, "hole": 2.5}[case]
			await _assert_landing(want, {"J_C": "prop"}, 0, "%s along %+.0f" % [case, heading])


## The look beside a landing grows with whatever lies there, so it is counted apart and the
## survey's own sample count stays comparable between loops.
func test_the_ray_pass_counts_the_floor_beside_a_landing_apart() -> void:
	var manifest := {"surfaces": {"J_S": {"role": "floor"}}}
	_landing_jump()
	await wait_physics_frames(1)
	var alone: Dictionary = await CourseAudit.new(_zone, manifest).survey_rays(0)
	_slab("J_S", Vector2(SEAM, 3008), Vector2(-50, LIP))
	var beside: Dictionary = await CourseAudit.new(_zone, manifest).survey_rays(0)
	assert_almost_eq(_landing_width(beside), 8.0, 0.005)
	assert_eq(beside["sample_count"], alone["sample_count"])
	assert_gt(int(beside["width_casts"]), int(alone["width_casts"]))
