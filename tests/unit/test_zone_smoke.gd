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


# --- drops, decks beneath and the zig-zag (#30) --------------------------------------------------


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


## Straight on past the corner lies a deck of leg 2, 60 m lower: a drop the player can take, so
## it is a span, and the nearest deck answers. Both decks are on leg 2 alone — on leg 0 or 1 they
## would answer without the rule.
func test_a_drop_past_a_corner_onto_a_same_heading_deck_is_a_span() -> void:
	_line([
		Vector3(3000, 60, 0), Vector3(3000, 60, -50), Vector3(3040, 60, -50),
		Vector3(3040, 0, -50), Vector3(3040, 0, -130)
	])
	_slab("D_A", Vector2(2995, 3005), Vector2(-55, 0), 60.0)
	_slab("D_C", Vector2(2990, 3050), Vector2(-90, -70))
	_slab("D_D", Vector2(2990, 3050), Vector2(-130, -100))
	var audit := CourseAudit.new(_zone)
	assert_eq(audit.legs().size(), 3)
	var spans := await _spans_under_both_methods(audit)
	assert_almost_eq(float(spans.get("D_A>D_C", -1.0)), 15.0, 0.001, str(spans))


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


## Straight on past leg 0's corner: leg 2 at the launch's height, and leg 6 running back beneath it
## 60 m lower. `slabs` is name -> [x, z, top], added in order; the last layout's are freed first.
func _launch_past_a_corner(slabs: Dictionary, line: Array = []) -> CourseAudit:
	for slab in _zone.get_children():
		if str(slab.name).begins_with("J_"):
			_zone.remove_child(slab)
			slab.free()
	_line(line if not line.is_empty() else [
		Vector3(3000, 60, 0), Vector3(3000, 60, -30), Vector3(3020, 60, -30),
		Vector3(3020, 60, -300), Vector3(3060, 60, -300), Vector3(3060, 0, -300),
		Vector3(3060, 0, 20), Vector3(3020, 0, 20), Vector3(3020, 0, -320)
	])
	for id in slabs:
		_slab(id, slabs[id][0], slabs[id][1], slabs[id][2])
	return CourseAudit.new(_zone)


## `J_A` launches into one span, `far` at `want` metres, and no other.
func _assert_launch_answers(spans: Dictionary, far: String, want: float, label: String) -> void:
	var ids: Array = spans.keys().filter(func(id: String) -> bool: return id.begins_with("J_A>"))
	assert_eq(ids, ["J_A>" + far], label)
	assert_almost_eq(float(spans.get("J_A>" + far, -1.0)), want, 0.001, label)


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


## A deck below never takes the answer from a floor no deep drop away, wherever it lies: running on
## under it, cut into tiles (long floors are built that way), beside it, or ending short of it.
func test_a_deck_below_never_hides_another_floor_past_the_corner() -> void:
	var wide := Vector2(3004, 3036)
	var launch := [Vector2(2985, 3012), Vector2(-35, 0), 60.0]
	var level := [wide, Vector2(-90, -54), 60.0]
	var short_lane := [Vector2(3004, 3008), Vector2(-50, -40), 0.0]
	var long_lane := [Vector2(3008, 3012), Vector2(-100, -40), 0.0]
	var layouts := {
		"one deck beneath": {"J_L": [wide, Vector2(-100, -40), 0.0]},
		"two tiles": {
			"J_L1": [wide, Vector2(-50, -40), 0.0], "J_L2": [wide, Vector2(-100, -50), 0.0]
		},
		"a seam at the level floor's edge": {
			"J_L1": [wide, Vector2(-54, -40), 0.0], "J_L2": [wide, Vector2(-100, -54), 0.0]
		},
		"a short deck above a long one": {
			"J_L": [wide, Vector2(-100, -40), 0.0], "J_M": [wide, Vector2(-52, -42), 20.0]
		},
		"a long deck above a short one": {
			"J_L": [wide, Vector2(-50, -40), 0.0], "J_M": [wide, Vector2(-100, -42), 20.0]
		},
		"tied lanes, short first": {"J_L1": short_lane, "J_L2": long_lane},
		"tied lanes, long first": {"J_L1": long_lane, "J_L2": short_lane},
	}
	for label: String in layouts:
		var slabs := {"J_A": launch, "J_N": level}
		slabs.merge(layouts[label])
		var spans := await _spans_under_both_methods(_launch_past_a_corner(slabs))
		_assert_launch_answers(spans, "J_N", 19.0, label)


func test_a_deck_below_never_hides_a_far_floor_or_the_launch_legs_own() -> void:
	var wide := Vector2(3004, 3036)
	var launch := [Vector2(2995, 3005), Vector2(-35, 0), 60.0]
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": [Vector2(2985, 3012), Vector2(-35, 0), 60.0],
		"J_N": [Vector2(3008, 3036), Vector2(-90, -54), 60.0],
		"J_L": [Vector2(3004, 3008), Vector2(-100, -40), 0.0],
	})), "J_N", 19.0, "the deck beside the level floor")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": launch,
		"J_N": [wide, Vector2(-290, -200), 60.0],
		"J_L": [wide, Vector2(-210, -40), 0.0],
	})), "J_N", 165.0, "160 m of open deck first")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": launch,
		"J_N": [wide, Vector2(-120, -65), 60.0],
		"J_L": [wide, Vector2(-60, -40), 0.0],
	})), "J_N", 30.0, "a barrier over a deck that ends short")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": launch,
		"J_O": [Vector2(2990, 3005), Vector2(-56, -43), 60.0],
		"J_L": [wide, Vector2(-42, -40), 0.0],
	})), "J_O", 8.0, "the launch leg's own floor")
	# The next leg drops 60 m, so its floor lies below the later leg's deck; it still answers.
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": [Vector2(2990, 3012), Vector2(-35, 0), 60.0],
		"J_B": [Vector2(3000, 3055), Vector2(-60, -42), 0.0],
		"J_L": [Vector2(3008, 3032), Vector2(-120, -40), 40.0],
	}, [
		Vector3(3000, 60, 0), Vector3(3000, 60, -30), Vector3(3045, 60, -30),
		Vector3(3045, 0, -30), Vector3(3060, 0, -30), Vector3(3060, 0, -10),
		Vector3(3060, 40, -10), Vector3(3060, 40, 20), Vector3(3020, 40, 20),
		Vector3(3020, 40, -120)
	])), "J_B", 7.0, "the next leg's floor")


## With no other floor to answer, the nearest deck does. In the second layout a return leg's level
## deck roofs it: that is no successor, so the drop is still reported, though nobody can take it.
func test_the_nearest_deck_answers_when_no_other_floor_does() -> void:
	var wide := Vector2(3004, 3036)
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": [Vector2(2995, 3005), Vector2(-35, 0), 60.0],
		"J_L": [wide, Vector2(-100, -40), 0.0],
		"J_M": [wide, Vector2(-100, -41), 20.0],
	})), "J_L", 5.0, "two decks")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": [Vector2(2990, 3012), Vector2(-35, 0), 60.0],
		"J_R": [Vector2(2985, 3012), Vector2(-140, -48), 60.0],
		"J_L": [Vector2(3005, 3030), Vector2(-120, -60), 0.0],
	}, [
		Vector3(3000, 60, 0), Vector3(3000, 60, -30), Vector3(3040, 60, -30),
		Vector3(3040, 60, -150), Vector3(3000, 60, -150), Vector3(3000, 60, -50),
		Vector3(3000, 0, -50), Vector3(3000, 0, 20), Vector3(3020, 0, 20), Vector3(3020, 0, -160)
	])), "J_L", 25.0, "roofed by a return leg")


## The answer must not switch between loops, or the plateau's gap, the widest one, goes unmeasured.
## Here `J_N` erodes back past the deck's end; below, the deck back from under `J_N`.
func test_an_eroding_floor_never_hands_its_span_to_the_deck_below() -> void:
	var wide := Vector2(3004, 3036)
	var audit := _launch_past_a_corner({
		"J_A": [Vector2(2995, 3005), Vector2(-35, 0), 60.0],
		"J_N": [wide, Vector2(-120, -41), 60.0],
		"J_L": [wide, Vector2(-42, -36), 0.0],
	})
	_erode_along_z("J_N", 72.0, -1)
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		var want := 6.0 + 7.0 * ErosionLogic.world_scale(loop)
		var spans := await _spans_under_both_methods(audit, loop)
		_assert_launch_answers(spans, "J_N", want, "loop %d" % loop)


func test_an_eroding_deck_below_never_takes_the_span() -> void:
	var wide := Vector2(3004, 3036)
	var audit := _launch_past_a_corner({
		"J_A": [Vector2(2995, 3005), Vector2(-35, 0), 60.0],
		"J_N": [wide, Vector2(-120, -65), 60.0],
		"J_L": [wide, Vector2(-68, -40), 0.0],
	})
	_erode_along_z("J_L", 20.0, 1)
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		var spans := await _spans_under_both_methods(audit, loop)
		_assert_launch_answers(spans, "J_N", 30.0, "loop %d" % loop)


## The drop's mirror: the deck past the corner is 60 m UP, out of any jump's reach.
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
