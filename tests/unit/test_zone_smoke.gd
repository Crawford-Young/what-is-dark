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


func _kitchen() -> Kitchen:
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	return kitchen


## Stretch 1 of the 100x kitchen (#26 step 3): a plain-box greybox of 82 boxes on a v2 sidecar. The
## two floor cracks are its only eroding boxes, so their art is stripped and redrawn; everything else
## keeps its glb mesh, drawn from its material record.
func test_the_kitchen_scene_builds_from_its_sidecar() -> void:
	var kitchen := await _kitchen()
	assert_eq(kitchen.course_spec().validate(), [] as Array[String])
	assert_eq(kitchen.get_node("PLAY").get_child_count(), 82)
	assert_eq(kitchen.erodable_count(), 2)
	for cracked in ["Rug1", "FloorD"]:
		assert_null(kitchen.get_node("Art").find_child(cracked, true, false), cracked)
	var records := ZoneSpec.load_files(Kitchen.SIDECAR_PATH, Kitchen.DECL_PATH).materials
	for case in [["ChairSeat", "ChairWood"], ["PedalBin", "PedalBin"], ["CerealBox", "CerealBox"]]:
		var mesh := kitchen.get_node("Art").find_child(case[0], true, false) as MeshInstance3D
		assert_not_null(mesh, case[0])
		if mesh:
			_assert_wears(mesh.get_active_material(0), records, case[1], case[0])
	assert_eq(CourseAudit.new(kitchen).assert_setup(), [] as Array[String])
	assert_push_error_count(0)


## The stretch-1 route: three legs (floor along the counter, floor to the chair and up its stair,
## seat up to the table), nine markers, the widest gap over the 76 m barrier, the
## door near the end of a ~775 m line.
func test_the_kitchen_route_is_stretch_one() -> void:
	var kitchen := await _kitchen()
	assert_eq(CourseAudit.new(kitchen).legs().size(), 3)
	assert_eq(kitchen.marker_progresses.size(), 9)
	for i in range(1, kitchen.marker_progresses.size()):
		var gap := kitchen.marker_progresses[i] - kitchen.marker_progresses[i - 1]
		assert_between(gap, 60.0, 125.0, "marker %d follows %d by %.1f m" % [i, i - 1, gap])
	var length := (kitchen.get_node("CoursePath") as Path3D).curve.get_baked_length()
	assert_between(length, 750.0, 830.0)
	assert_between(kitchen.door_progress, length - 15.0, length)


## #26 place control on the kitchen: the 6 m path-relative fall from its sidecar, its own fog
## (0.0025 /m), and a sheet sized to the 100x room. Only the cupboard doors carry a wall ride.
func test_the_kitchen_carries_its_place_control() -> void:
	var kitchen := await _kitchen()
	assert_eq(kitchen.course_spec().fall_depth, 6.0)
	assert_eq(
		kitchen.course_spec().fall_y, -10.0,
		"lowest ridden top (the kitchen floor, 4 m under the rug the spawn stands on) - 6 m"
	)
	kitchen.loop_logic.loop_count = PLATEAU
	kitchen.apply_erosion()
	var env := (kitchen.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_almost_eq(env.fog_density, 0.0025, 0.0000001)
	var sheet := kitchen.get_node("VoidWall/Sheet") as MeshInstance3D
	assert_eq((sheet.mesh as BoxMesh).size, Vector3(1000, 480, 500))
	var rideable: Array[String] = []
	for body in kitchen.get_node("PLAY").get_children():
		if not body.is_in_group(Player.NO_RIDE_GROUP):
			rideable.append(String(body.name))
	rideable.sort()
	assert_eq(rideable, ["Doors_0", "Doors_1", "Doors_2", "Doors_3", "Doors_4", "Doors_5"])


func test_the_kitchen_keeps_every_pinned_edge_bit_identical_at_every_loop() -> void:
	_assert_pinned_edges_hold(await _kitchen(), "kitchen")


func test_rays_on_every_kitchen_pinned_edge_hit_at_every_loop() -> void:
	await _assert_rays_on_pinned_edges_hit(await _kitchen(), "kitchen")


# --- the kitchen look lab ----------------------------------------------------------------------


func test_the_kitchen_look_scene_builds_from_its_sidecar() -> void:
	var kitchen := load(KitchenLook.SCENE_PATH).instantiate() as KitchenLook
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
	FixtureZoneV2.sidecar = FixtureZoneV2.SIDECAR_V2_PATH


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


## A mesh that wears the haze on one surface keeps its other surfaces drawn.
func test_a_v2_zone_hides_only_the_haze_surface_of_a_mixed_mesh() -> void:
	FixtureZoneV2.art = FixtureZoneV2.MIXED_HAZE_ART
	var zone := await _v2_zone()
	var mesh := _art_mesh(zone, "PLAY/Wall")
	assert_true(mesh.is_visible_in_tree() and mesh.layers != 0, "the mesh is still drawn")
	_assert_wears(mesh.get_active_material(0), _v2_materials(), "WallTile", "its other surface")
	var undrawn := mesh.get_active_material(1) as ShaderMaterial
	assert_not_null(undrawn)
	if undrawn != null:
		assert_eq(undrawn.shader.resource_path, "res://shaders/undrawn.gdshader")
	assert_push_error_count(0)


## A defective frame maps no record. The zone says so once, through `validate()`, keeps what the
## glb imported, and is still a v2 zone: the haze stays undrawn.
func test_a_v2_zone_with_defective_axes_reports_the_frame_and_keeps_its_imported_materials() -> void:
	FixtureZoneV2.sidecar = FixtureZoneV2.BAD_AXES_PATH
	var zone := await _v2_zone()
	var frame := get_errors().filter(func(e: Variant) -> bool: return e.contains_text("axes"))
	assert_eq(frame.size(), 1, "the frame's defect is reported")
	assert_push_error_count(1, "and not one more per surface")
	_assert_imported(_art_mesh(zone, "PLAY/Wall").get_active_material(0), "WallTile", "the wall")
	_assert_imported(_box_material(zone, "Slab_1"), "WallPaint", "a redrawn box")
	assert_false(_art_mesh(zone, "DRESS/Haze").is_visible_in_tree(), "the haze is not drawn")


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


## Built inside the test: GUT reads only the errors raised after `before_each`.
func test_a_v1_zone_keeps_its_imported_materials() -> void:
	_zone = load(FIXTURE).instantiate() as Zone
	add_child_autofree(_zone)
	await wait_physics_frames(2)
	_assert_imported(
		_art_mesh(_zone, "PLAY/Wall").get_active_material(0), "WallMat", "the wall's art"
	)
	var rug := _art_mesh(_zone, "DRESS/Rug")
	assert_true(rug.is_visible_in_tree())
	assert_null(rug.get_active_material(0), "an unmaterialed v1 mesh is left alone")
	for box_name in ["Slab_0", "Slab_1"]:
		_assert_imported(_box_material(_zone, box_name), "SlabMat", box_name)
	assert_push_error_count(0)


## The dressed 10x kitchen: each art surface is matched by node path and surface index to the material
## the glb imported there, and each redrawn box to its sidecar `material`.
func test_the_kitchen_look_draws_every_surface_with_its_pattern_material() -> void:
	var packed := load(KitchenLook.ART_PATH) as PackedScene
	var kitchen := load(KitchenLook.SCENE_PATH).instantiate() as KitchenLook
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	var sidecar := ZoneSpec.load_files(KitchenLook.SIDECAR_PATH, KitchenLook.DECL_PATH)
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
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(KitchenLook.SIDECAR_PATH))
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


func test_the_kitchen_look_keeps_every_pinned_edge_bit_identical_at_every_loop() -> void:
	var kitchen := load(KitchenLook.SCENE_PATH).instantiate() as KitchenLook
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	_assert_pinned_edges_hold(kitchen, "kitchen look")


func test_rays_on_every_slice_pinned_edge_hit_at_every_loop() -> void:
	var slice := load("res://scenes/slice.tscn").instantiate() as Slice
	add_child_autofree(slice)
	await wait_physics_frames(2)
	await _assert_rays_on_pinned_edges_hit(slice, "slice")


func test_rays_on_every_kitchen_look_pinned_edge_hit_at_every_loop() -> void:
	var kitchen := load(KitchenLook.SCENE_PATH).instantiate() as KitchenLook
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	await _assert_rays_on_pinned_edges_hit(kitchen, "kitchen look")


## #26 place control on the look lab: the 6 m path-relative fall from its sidecar, its own fog
## (0.0025 /m), a sheet sized to the 100x room, and out of wall rides its chasm and barrier lips and
## its room walls (scenery: the void opens holes in them at loops 3 to 5).
func test_the_kitchen_look_carries_its_place_control() -> void:
	var kitchen := load(KitchenLook.SCENE_PATH).instantiate() as KitchenLook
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
	var no_ride: Array[String] = []
	for body in kitchen.get_node("PLAY").get_children():
		if body.is_in_group(Player.NO_RIDE_GROUP):
			no_ride.append(String(body.name))
	no_ride.sort()
	assert_eq(no_ride, [
		"WallEnd_0", "WallL_0", "WallL_1", "WallL_2", "WallL_3", "WallL_4", "WallL_5", "WallL_6",
		"WallL_7", "WallNear_0", "WallR_0", "WallR_1", "WallR_2", "WallR_3", "WallR_4",
		"WorktopL0_1", "WorktopL1_1", "WorktopL1_4", "WorktopL2_0", "WorktopL2_1",
		"WorktopR0_0", "WorktopR0_1", "WorktopR1_0", "WorktopR1_1", "WorktopR2_0", "WorktopR2_1",
	] as Array[String])


# --- leg frames on built fixtures (#26) --------------------------------------------------------


## A level slab (top at `top`, `thick` m deep) built straight onto the zone, outside its sidecar:
## the collector walks every `StaticBody3D` under the course, so it is audited like any other box.
func _slab(box_name: String, x: Vector2, z: Vector2, top := 0.0, thick := 1.0) -> void:
	var body := StaticBody3D.new()
	body.name = box_name
	body.position = Vector3((x.x + x.y) * 0.5, top - thick * 0.5, (z.x + z.y) * 0.5)
	var col := CollisionShape3D.new()
	col.name = "Col"
	var shape := BoxShape3D.new()
	shape.size = Vector3(x.y - x.x, thick, z.y - z.x)
	col.shape = shape
	body.add_child(col)
	_zone.add_child(body)


func _line(points: Array) -> void:
	var curve := Curve3D.new()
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


# --- drops, decks beneath and above, and the zig-zag (#30) ----------------------------------------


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


## Straight on past leg 0's corner (z -30): leg 2 at the launch's height, and leg 6 running back
## beneath it 60 m lower. `slabs` is name -> [x, z, top, turn, thick, scale], from the turn
## (degrees) on optional; they are added in order, and the last layout's are freed first.
func _launch_past_a_corner(slabs: Dictionary, line: Array = []) -> CourseAudit:
	_zone._erodable.clear()
	for slab in _zone.get_children():
		if str(slab.name).begins_with("J_"):
			_zone.remove_child(slab)
			slab.free()
	_line(line if not line.is_empty() else [
		Vector3(3000, 60, 0), Vector3(3000, 60, -30), Vector3(3020, 60, -30),
		Vector3(3020, 60, -300), Vector3(3060, 60, -300), Vector3(3060, 0, -300),
		Vector3(3060, 0, 20), Vector3(3020, 0, 20), Vector3(3020, 0, -320)
	])
	for id: String in slabs:
		var slab: Array = slabs[id]
		_slab(id, slab[0], slab[1], slab[2], slab[4] if slab.size() > 4 else 1.0)
		if slab.size() > 3:
			(_zone.get_node(id) as Node3D).rotation_degrees = slab[3]
		if slab.size() > 5:
			(_zone.get_node(id) as Node3D).scale = slab[5]
	return CourseAudit.new(_zone)


## `J_A` launches into one span, `far` at `want` metres, and no other; `far` "" means none at all.
func _assert_launch_answers(spans: Dictionary, far: String, want: float, label: String) -> void:
	var ids: Array = spans.keys().filter(func(id: String) -> bool: return id.begins_with("J_A>"))
	assert_eq(ids, ["J_A>" + far] if far != "" else [], label)
	if far != "":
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


const LAUNCH := [Vector2(2995, 3005), Vector2(-35, 0), 60.0]
const AHEAD := Vector2(3004, 3036)
## Its top lip is at z -34.1, and the foot of its end face sticks out to -34.88.
const KICKER := [Vector2(2995, 3005), Vector2(-35, -5), 60.0, Vector3(15, 0, 0), 3.0]
## Its top lip is at z -61.41, and the foot of its near end sticks out to -60.63.
const TILTED_DECK := [AHEAD, Vector2(-120, -60), 0.0, Vector3(-15, 0, 0), 3.0]


## Straight on past the corner the only floor is 60 m down, on a later leg of the same heading. It
## is one span at every loop, a finding until it is declared, and judged once it is: the deck
## erodes 5 m back from the launch, so a bare run makes it at loop 0 and not at the plateau.
func test_a_drop_past_a_corner_is_surveyed_and_judged() -> void:
	var audit := _launch_past_a_corner({"J_A": LAUNCH, "J_L": [AHEAD, Vector2(-100, -42), 0.0]})
	_erode_along_z("J_L", 53.0, -1)
	var id := "J_A>J_L"
	var declared := {id: {"decl": "bare_run"}}
	var samples := {}
	var surveys: Array[Dictionary] = []
	for loop in PLATEAU + 1:
		var spans := await _spans_under_both_methods(audit, loop)
		var want := 7.0 + 5.0 * ErosionLogic.world_scale(loop)
		_assert_launch_answers(spans, "J_L", want, "loop %d" % loop)
		for survey: Dictionary in [audit.survey_boxes(loop), await audit.survey_rays(loop)]:
			var label := "%s loop %d" % [survey["method"], loop]
			surveys.append(survey)
			var rows := (survey["spans"] as Array).filter(
				func(span: Dictionary) -> bool: return span["id"] == id
			)
			assert_eq(rows.size(), 1, label)
			if rows.is_empty():
				continue
			var row: Dictionary = rows[0]
			assert_eq(row["drop"], 60.0, label)
			assert_almost_eq(float(row["landing_width"]), 32.0, 0.001, label)
			assert_true(bool(row["void_punished"]), label)
			assert_eq(survey["sample_count"], samples.get_or_add(
				survey["method"], survey["sample_count"]
			), label)
			assert_true(_finding_keys(survey, {}).has("declaration:" + id), label)
			var keys := _finding_keys(survey, declared)
			assert_false(keys.has("declaration:" + id), label)
			assert_eq(keys.has("bare_run_reach:" + id), want > CourseLaw.FLAT_REACH, label)
	assert_eq(CourseSweep.unsurveyed(surveys, declared), [] as Array[Dictionary])


func _finding_keys(survey: Dictionary, declarations: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	for f in CourseSweep.sweep(survey, declarations):
		keys.append("%s:%s" % [f["law"], f["subject"]])
	return keys


## Nothing else lies ahead, and still no span: the deck starts under the launch's own leg, or lies
## on a leg of another heading, or the floors meet so the course goes on by foot.
func test_no_drop_from_a_deck_beneath_a_turned_leg_or_a_handoff() -> void:
	var deck := [AHEAD, Vector2(-120, -60), 0.0]
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": [Vector2(2995, 3005), Vector2(-20, 0), 60.0],
		"J_L": [AHEAD, Vector2(-100, -29), 0.0],
	})), "", 0.0, "a deck beneath the launch's leg")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": LAUNCH, "J_L": deck,
	}, [
		Vector3(3000, 60, 0), Vector3(3000, 60, -30), Vector3(3060, 60, -30),
		Vector3(3060, 60, -200), Vector3(3060, 0, -200), Vector3(3020, 0, -200),
		Vector3(3020, 0, -40)
	])), "", 0.0, "a return leg's deck")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": LAUNCH, "J_L": deck,
	}, [
		Vector3(3000, 60, 0), Vector3(3000, 60, -30), Vector3(3100, 60, -30),
		Vector3(3100, 0, -30), Vector3(3100, 0, -90), Vector3(2950, 0, -90)
	])), "", 0.0, "a crossing leg's deck")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": LAUNCH, "J_B": [Vector2(2995, 3015), Vector2(-45, -35), 60.0], "J_L": deck,
	})), "", 0.0, "the course hands off to J_B")


## A deck below never takes the answer from the floor the search finds without it, wherever either
## lies: nearer, farther, beneath, beside, or cut into tiles (long floors are built that way).
func test_a_deck_below_never_hides_another_floor_past_the_corner() -> void:
	var wide := [Vector2(2985, 3012), Vector2(-35, 0), 60.0]
	var level := [AHEAD, Vector2(-90, -54), 60.0]
	var short_lane := [Vector2(3004, 3008), Vector2(-50, -40), 0.0]
	var long_lane := [Vector2(3008, 3012), Vector2(-100, -40), 0.0]
	var layouts := {
		"the deck nearer": {"J_L": [AHEAD, Vector2(-100, -40), 0.0]},
		"the deck farther": {"J_L": [AHEAD, Vector2(-140, -95), 0.0]},
		"the deck nearer and ending short": {"J_L": [AHEAD, Vector2(-45, -40), 0.0]},
		"two tiles": {
			"J_L1": [AHEAD, Vector2(-50, -40), 0.0], "J_L2": [AHEAD, Vector2(-100, -50), 0.0]
		},
		"a seam at the level floor's edge": {
			"J_L1": [AHEAD, Vector2(-54, -40), 0.0], "J_L2": [AHEAD, Vector2(-100, -54), 0.0]
		},
		"tied lanes, short first": {"J_L1": short_lane, "J_L2": long_lane},
		"tied lanes, long first": {"J_L1": long_lane, "J_L2": short_lane},
	}
	for label: String in layouts:
		var slabs := {"J_A": wide, "J_N": level}
		slabs.merge(layouts[label])
		_assert_launch_answers(
			await _spans_under_both_methods(_launch_past_a_corner(slabs)), "J_N", 19.0, label
		)
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": LAUNCH, "J_L": [AHEAD, Vector2(-210, -40), 0.0],
		"J_N": [AHEAD, Vector2(-290, -200), 60.0],
	})), "J_N", 165.0, "160 m of open deck first")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": LAUNCH, "J_L": [AHEAD, Vector2(-42, -40), 0.0],
		"J_O": [Vector2(2990, 3005), Vector2(-56, -43), 60.0],
	})), "J_O", 8.0, "the launch leg's own floor")


## The nearest deck answers. A tie goes to the higher top, then to the first name, so the order the
## boxes are read in never picks; 3 m farther out is no tie. A deck under the launch's lip, or 3 cm
## past it, has no gap to it and is passed over.
func test_the_nearest_deck_below_answers_whatever_the_order() -> void:
	var near_lane := [Vector2(3000, 3004), Vector2(-60, -40), 0.0]
	var side_lane := [Vector2(3004, 3036), Vector2(-60, -40), 0.0]
	var high_lane := [Vector2(3004, 3036), Vector2(-60, -40), 20.0]
	var next := [AHEAD, Vector2(-100, -65), 0.0]
	var layouts := [
		["J_L1", 5.0, {"J_L1": near_lane, "J_L2": next}],
		["J_L1", 5.0, {"J_L2": next, "J_L1": near_lane}],
		["J_L1", 5.0, {"J_L1": near_lane, "J_L2": [AHEAD, Vector2(-100, -65), 20.0]}],
		["J_L1", 5.0, {"J_L1": near_lane, "J_L2": side_lane}],
		["J_L1", 5.0, {"J_L2": side_lane, "J_L1": near_lane}],
		["J_L2", 5.0, {"J_L1": near_lane, "J_L2": high_lane}],
		["J_L2", 5.0, {"J_L2": high_lane, "J_L1": near_lane}],
		["J_L2", 30.0, {"J_L1": [AHEAD, Vector2(-50, -33), -5.0], "J_L2": next}],
		["J_L2", 30.0, {"J_L1": [AHEAD, Vector2(-50, -35), -5.0], "J_L2": next}],
		["J_L2", 30.0, {"J_L1": [AHEAD, Vector2(-50, -35.03), -5.0], "J_L2": next}],
		["J_L2", 5.0, {"J_L1": [AHEAD, Vector2(-60, -43), 20.0], "J_L2": near_lane}],
	]
	for i in layouts.size():
		var slabs := {"J_A": LAUNCH}
		slabs.merge(layouts[i][2])
		var spans := await _spans_under_both_methods(_launch_past_a_corner(slabs))
		_assert_launch_answers(spans, layouts[i][0], layouts[i][1], "layout %d" % i)


## A floor standing in the gap ends the drop search (owner's "no false span"): the deck beyond it is
## not where the rider lands. `J_N` is the floor in question, `J_L` the deck 25 m out.
func test_a_floor_in_the_gap_blocks_the_drop() -> void:
	var deck := [AHEAD, Vector2(-120, -60), 0.0]
	var ramp := [Vector2(2995, 3005), Vector2(-36, 0), 55.0, Vector3(-20, 0, 0)]
	var layouts := {
		"a step up at the lip": {"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, -35), 61.0]},
		"a step down at the lip": {"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, -35), 59.0]},
		"the deck's own tile under the lip":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-60, -20), 0.0]},
		"a ramp's lip on a deck": {"J_A": ramp, "J_N": [AHEAD, Vector2(-45, -30), 49.0]},
		"a floor from behind": {"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, 10), 60.0]},
		"a handoff beside the measured line":
			{"J_A": LAUNCH, "J_N": [Vector2(2995, 3000), Vector2(-45, -35), 60.0]},
		"a farther deck above the blocker": {
			"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-50, -20), 5.0],
			"J_Far": [AHEAD, Vector2(-160, -130), 20.0]
		},
		"a floor falling through the landing's height":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-50, -20), 0.5, Vector3(-5, 0, 0)]},
		"a thin deck falling into a jump's reach":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, -35), 62.8, Vector3(-5, 0, 0), 0.4]},
		"a thick floor, 64 down to 56":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, -35), 64.0, Vector3.ZERO, 8.0]},
		"a thick floor, 62.6 down to 59.6":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, -35), 62.6, Vector3.ZERO, 3.0]},
		"an underside 1.7 m over the lip":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, -35), 65.0, Vector3.ZERO, 3.3]},
		"an underside falling to 1.55 m over the lip":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, -35), 65.0, Vector3(-5, 0, 0), 3.0]},
		"a deck climbing out of the gap, its underside 1.71 m over the lip":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-45, -25), 64.804, Vector3(20, 0, 0), 3.0]},
		"a floor whose side runs along the line":
			{"J_A": LAUNCH, "J_N": [Vector2(2995, 3004.5), Vector2(-45, -35), 64.0, Vector3.ZERO, 8.0]},
		"a floor whose other side runs along the line":
			{"J_A": LAUNCH, "J_N": [Vector2(3004.5, 3014), Vector2(-45, -35), 64.0, Vector3.ZERO, 8.0]},
		"a floor climbing to the landing's height only as it reaches it":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-90, -20), -0.04, Vector3(5, 0, 0)]},
		"only a rolled block's side on the line": {
			"J_A": LAUNCH, "J_N": [Vector2(3004.5, 3024.5), Vector2(-45, -35), 60.0, Vector3(0, 0, -20), 8.0]
		},
		"only a tilted block's end over the gap":
			{"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-36, -16), 60.0, Vector3(-20, 0, 0), 8.0]},
		"a block turned 45 degrees": {
			"J_A": LAUNCH, "J_N": [Vector2(2999.5, 3009.5), Vector2(-46, -36), 64.0, Vector3(0, 45, 0), 8.0]
		},
		"a slab scaled twice as thick, 67 down to 61": {
			"J_A": LAUNCH,
			"J_N": [AHEAD, Vector2(-45, -35), 65.5, Vector3.ZERO, 3.0, Vector3(1, 2, 1)]
		},
		"a slab squashed to a tenth, 62.3 down to 62": {
			"J_A": LAUNCH,
			"J_N": [AHEAD, Vector2(-45, -35), 63.65, Vector3.ZERO, 3.0, Vector3(1, 0.1, 1)]
		},
		"a sill between a kicker's lip and the foot of its end":
			{"J_A": KICKER, "J_N": [AHEAD, Vector2(-34.8, -34.2), 64.4, Vector3.ZERO, 0.5]},
		"a rolled block's side reaching the landing's height over a bottom below it": {
			"J_A": LAUNCH, "J_N": [Vector2(3004.5, 3024.5), Vector2(-45, -35), 3.5, Vector3(0, 0, -20), 8.0]
		},
		"a sill between a tilted landing's lip and the foot of its end": {
			"J_A": LAUNCH, "J_N": [AHEAD, Vector2(-61.3, -60.7), 8.5, Vector3.ZERO, 0.5],
			"J_L": TILTED_DECK
		},
	}
	for label: String in layouts:
		var slabs: Dictionary = layouts[label]
		slabs.merge({"J_L": deck})
		var spans := await _spans_under_both_methods(_launch_past_a_corner(slabs))
		_assert_launch_answers(spans, "", 0.0, label)


## The other side of each bound: none of these is a floor the rider meets before `J_L`. The rider
## stands 1.8 m tall, and runs under anything that clears that.
func test_a_floor_out_of_the_way_never_blocks_the_drop() -> void:
	var layouts := {
		"a ledge beside the line": [Vector2(3005.5, 3036), Vector2(-45, -36), 60.0],
		"a deck overhead": [AHEAD, Vector2(-45, -35), 63.0],
		"a deck lower than the landing": [AHEAD, Vector2(-50, -20), -10.0],
		"a floor beside the launch": [AHEAD, Vector2(-35, 10), 59.5],
		"a turned ledge past the lip only off the line":
			[Vector2(3006.86, 3012.86), Vector2(-38, -28), 58.5, Vector3(0, 45, 0)],
		"a turned ledge over the gap only off the line":
			[Vector2(2993.5, 3053.5), Vector2(-49, -43), 20.0, Vector3(0, -45, 0)],
		"a thick deck, its underside 1.9 m over the lip":
			[AHEAD, Vector2(-45, -35), 65.0, Vector3.ZERO, 3.1],
		"a thick tilted deck, its lowest corner 1.98 m over the lip":
			[AHEAD, Vector2(-45, -35), 66.6, Vector3(-20, 0, 0), 3.0],
		"a deck overhead that is low only behind the lip":
			[AHEAD, Vector2(-45, 15), 63.0, Vector3(5, 0, 0)],
		"a deck overhead that is low only past the landing":
			[AHEAD, Vector2(-75, -35), 63.33, Vector3(-3.8, 0, 0), 0.4],
		"a thick deck whose lowest corner is behind the lip, 2.85 m over it past the lip":
			[AHEAD, Vector2(-35.29, -25.29), 66.0, Vector3(-20, 0, 0), 3.0],
		"a thin deck overhead with only its end past the lip":
			[AHEAD, Vector2(-35, -32), 62.3, Vector3(5, 0, 0), 0.3],
		"a thin deck overhead tilted 2 degrees, only its end past the lip":
			[AHEAD, Vector2(-35, -32), 62.45, Vector3(2, 0, 0), 0.6],
		"a slab scaled 10 times as thick, 62.9 down to 61.9":
			[AHEAD, Vector2(-45, -35), 62.45, Vector3.ZERO, 0.1, Vector3(1, 10, 1)],
		"a block overhead turned on all three axes, only its side past the lip": [
			Vector2(2981.392, 3004.931), Vector2(-38.4281, -10.67185), 62.4172,
			Vector3(26.6, 3.93, 25.74), 8.169
		],
	}
	for label: String in layouts:
		var slabs := {
			"J_A": LAUNCH, "J_N": layouts[label], "J_L": [AHEAD, Vector2(-120, -60), 0.0]
		}
		var spans := await _spans_under_both_methods(_launch_past_a_corner(slabs))
		_assert_launch_answers(spans, "J_L", 25.0, label)


## The end of a thick tilted floor sticks out past its lip, and is no floor in the way of a drop
## from it or onto it.
func test_a_drops_own_floors_never_block_it() -> void:
	var deck := [AHEAD, Vector2(-120, -60), 0.0]
	var spans := await _spans_under_both_methods(
		_launch_past_a_corner({"J_A": KICKER, "J_L": deck})
	)
	_assert_launch_answers(spans, "J_L", 25.899, "from a kicker")
	spans = await _spans_under_both_methods(
		_launch_past_a_corner({"J_A": LAUNCH, "J_L": TILTED_DECK})
	)
	_assert_launch_answers(spans, "J_L", 26.411, "onto a tilted deck")


## The return leg's level deck may not answer the outbound leg, and blocks the drop at every loop
## however far it erodes; a deck beyond it is never reported in its place.
func test_an_eroding_return_leg_deck_blocks_the_drop_at_every_loop() -> void:
	var line := [
		Vector3(3000, 60, 0), Vector3(3000, 60, -30), Vector3(3100, 60, -30),
		Vector3(3100, 60, -100), Vector3(3020, 60, -100), Vector3(3020, 60, 10),
		Vector3(2940, 60, 10), Vector3(2940, 0, 10), Vector3(2940, 0, -60),
		Vector3(3020, 0, -60), Vector3(3020, 0, -140)
	]
	_launch_past_a_corner({
		"J_A": [Vector2(2992, 3015), Vector2(-35, 0), 60.0],
		"J_N": [Vector2(3012, 3030), Vector2(-70, -48), 60.0],
		"J_L": [Vector2(3013, 3036), Vector2(-160, -80), 0.0],
		"J_Far": [Vector2(3013, 3036), Vector2(-190, -170), 0.0],
	}, line)
	_erode_along_z("J_N", 4.0, 0)
	var audit := CourseAudit.new(_zone)
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		for survey: Dictionary in [audit.survey_boxes(loop, 0), await audit.survey_rays(loop, 0)]:
			var spans := {}
			for row in survey["spans"] as Array:
				spans[str(row["id"])] = float(row["span"])
			_assert_launch_answers(spans, "", 0.0, "loop %d" % loop)


## Erosion never swaps the level floor's span for the deck's: not when `J_N` erodes back past the
## deck's end, not while `J_N` still meets the launch (no span at loop 0), and not when the deck
## itself erodes back from under it.
func test_erosion_never_hands_the_level_floors_span_to_the_deck_below() -> void:
	var layouts := [
		["J_N", 72.0, -1, 6.0, 7.0, {
			"J_N": [AHEAD, Vector2(-120, -41), 60.0], "J_L": [AHEAD, Vector2(-42, -36), 0.0]
		}],
		["J_N", 75.0, -1, 0.0, 10.0, {
			"J_N": [AHEAD, Vector2(-120, -35), 60.0], "J_L": [AHEAD, Vector2(-140, -36), 0.0]
		}],
		["J_L", 20.0, 1, 30.0, 0.0, {
			"J_N": [AHEAD, Vector2(-120, -65), 60.0], "J_L": [AHEAD, Vector2(-68, -40), 0.0]
		}],
	]
	for i in layouts.size():
		var layout: Array = layouts[i]
		var slabs := {"J_A": LAUNCH}
		slabs.merge(layout[5])
		var audit := _launch_past_a_corner(slabs)
		_erode_along_z(layout[0], layout[1], layout[2])
		for loop in PLATEAU + 1:
			var want: float = layout[3] + layout[4] * ErosionLogic.world_scale(loop)
			_assert_launch_answers(
				await _spans_under_both_methods(audit, loop), "J_N" if want > 0.0 else "", want,
				"layout %d loop %d" % [i, loop]
			)


## A drop's depth is measured lip to lip, not between box tops: this ramp's box tops out at 61.1, but
## its lip is the low end, at 48.8. A deck above the lip, or within a jump's height of it, is no
## drop, however slightly the launch falls. A deck past the box top that starts low is one. A launch
## and a deck whose boxes share a strip of x their tilted faces don't have no line to measure on, so
## nothing is reported.
func test_a_drop_is_as_deep_as_its_lips_are_apart() -> void:
	var ramp := [Vector2(2995, 3005), Vector2(-36, 0), 55.0, Vector3(-20, 0, 0)]
	var rolled := [Vector2(2995, 3005), Vector2(-36, 0), 60.0, Vector3(0, 0, -25)]
	var gentle := [Vector2(2995, 3005), Vector2(-36, -6), 60.0, Vector3(-2.5, 0, 0)]
	var long := [Vector2(2995, 3005), Vector2(-36, 264), 60.0, Vector3(-0.2, 0, 0)]
	var beyond := Vector2(-90, -50)
	var layouts := [
		["", ramp, [AHEAD, beyond, 55.0], "a deck above the lip's reach"],
		["", ramp, [AHEAD, beyond, 50.0], "a deck just above the lip"],
		["", ramp, [AHEAD, beyond, 47.0], "a deck just below the lip"],
		["J_L", ramp, [AHEAD, beyond, 45.0], "a deck deep below the lip"],
		["J_L", LAUNCH, [AHEAD, beyond, 60.0, Vector3(20, 0, 0)], "a deck climbing from a low lip"],
		["", gentle, [AHEAD, beyond, 57.5], "1.8 m under the lip, 3.1 m under the box top"],
		["J_L", gentle, [AHEAD, beyond, 56.5], "2.8 m under a nearly level lip"],
		["", long, [AHEAD, beyond, 57.6], "300 m falling 0.2 degrees, 1.9 m under the lip"],
		["", rolled, [Vector2(2964, 2995.5), Vector2(-90, -42), 0.0], "no face on the line"],
	]
	for layout: Array in layouts:
		var spans := await _spans_under_both_methods(
			_launch_past_a_corner({"J_A": layout[1], "J_L": layout[2]})
		)
		var ids: Array = spans.keys().filter(
			func(id: String) -> bool: return id.begins_with("J_A>")
		)
		assert_eq(ids, ["J_A>J_L"] if layout[0] != "" else [], layout[3])


## A span carries two falls. `drop` is top to top. `barrier_drop` is the most a rider can fall on
## the way over: from the highest place on the near floor, wherever that is, to the lip of the far
## one, wherever its top is. 60 m of deck rising 2.5 degrees tops out 2.6 m over the lip a rider
## reaches.
func test_a_spans_barrier_drop_is_the_near_floors_top_to_the_far_lip() -> void:
	var level := [AHEAD, Vector2(-120, -60), 56.0]
	var short := [LAUNCH[0], Vector2(-35, -30), 60.0]
	var as_high := [AHEAD, Vector2(-120, -60), 60.0]
	for case: Array in [
		[LAUNCH, level, "level floors"],
		[_tilted(LAUNCH, -2.5), level, "a launch that falls to its lip"],
		[_tilted(short, -37.0), as_high, "a launch that falls at almost the floor limit"],
		[KICKER, level, "a launch that climbs to its lip"],
		[LAUNCH, _tilted(level, 2.5), "a landing that climbs from its lip"],
		[LAUNCH, _tilted(level, -2.5), "a landing that falls away from its lip"],
		[_tilted(LAUNCH, -2.5), _tilted(level, 2.5), "a falling launch, a climbing landing"],
	]:
		var audit := _launch_past_a_corner({"J_A": case[0], "J_N": case[1]})
		var near_top := maxf(_lip_y("J_A", -1.0), _lip_y("J_A", 1.0))
		var far_lip := _lip_y("J_N", 1.0)
		var far_top := maxf(far_lip, _lip_y("J_N", -1.0))
		for survey: Dictionary in [audit.survey_boxes(0, 0), await audit.survey_rays(0, 0)]:
			var label := "%s, %s" % [case[2], survey["method"]]
			var rows := (survey["spans"] as Array).filter(
				func(span: Dictionary) -> bool: return span["id"] == "J_A>J_N"
			)
			assert_eq(rows.size(), 1, label)
			if rows.size() == 1:
				var got := float(rows[0].get("barrier_drop", NAN))
				assert_almost_eq(got, near_top - far_lip, 0.001, label)
				assert_almost_eq(float(rows[0]["drop"]), near_top - far_top, 0.001, label)


## A slab turned `degrees` about x: positive climbs toward −z, negative falls toward it.
func _tilted(slab: Array, degrees: float) -> Array:
	return slab.slice(0, 3) + [Vector3(degrees, 0, 0)]


## The height of a slab's top face at its −z end (`end` −1) or its +z end (1).
func _lip_y(slab_name: String, end: float) -> float:
	var slab := _zone.get_node(slab_name) as Node3D
	var size := ((slab.get_node("Col") as CollisionShape3D).shape as BoxShape3D).size
	return (slab.transform * Vector3(0.0, size.y * 0.5, end * size.z * 0.5)).y


## A tilted floor's height is its AABB's top, so a deck at its low lip can still count as deep. That
## deck has no gap to the lip and changes nothing: `J_N` answers as it did without it. With only a
## deck past a clear gap ahead, a tilted launch drops onto it, lip to lip.
func test_a_tilted_launch_past_a_corner() -> void:
	var line := [
		Vector3(3000, 60, 10), Vector3(3000, 60, -2), Vector3(3030, 60, -2),
		Vector3(3030, 48, -2), Vector3(3030, 48, -300)
	]
	var across := Vector2(3000, 3060)
	var pitch := deg_to_rad(20.0)
	var lip := -18.0 - 18.0 * cos(pitch) - 0.5 * sin(pitch)
	var lip_top := 54.5 + 0.5 * cos(pitch) - 18.0 * sin(pitch)
	var ramp := [Vector2(2990, 3002), Vector2(-36, 0), 55.0, Vector3(-20, 0, 0)]
	var rolled := [Vector2(2990, 3002), Vector2(-36, 0), 55.0, Vector3(0, 0, -25)]
	var level := [across, Vector2(-90, -54), 60.0]
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": ramp, "J_L": [across, Vector2(-50, lip), lip_top], "J_N": level,
	}, line)), "J_N", 54.0 + lip, "the lip meets the deck")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": rolled, "J_L": [across, Vector2(-50, -36), 52.5],
		"J_N": [across, Vector2(-90, -54), 58.0],
	}, line)), "J_N", 18.0, "the lip's heights cross the deck's")
	_assert_launch_answers(await _spans_under_both_methods(_launch_past_a_corner({
		"J_A": [Vector2(2995, 3005), Vector2(-36, 0), 55.0, Vector3(-20, 0, 0)],
		"J_L": [AHEAD, Vector2(-90, -42), 0.0],
	})), "J_L", 42.0 + lip, "a clear gap to the deck")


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
