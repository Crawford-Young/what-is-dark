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


## Stretch 1 of the 100x kitchen (#26 step 3): a plain-box greybox of 68 boxes. The two floor
## cracks are its only eroding boxes, so their art is stripped and redrawn; everything else keeps
## its glb mesh.
func test_the_kitchen_scene_builds_from_its_sidecar() -> void:
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	assert_eq(kitchen.course_spec().validate(), [] as Array[String])
	assert_eq(kitchen.get_node("PLAY").get_child_count(), 68)
	assert_eq(kitchen.erodable_count(), 2)
	for cracked in ["Rug1", "FloorD"]:
		assert_null(kitchen.get_node("Art").find_child(cracked, true, false), cracked)
	assert_not_null(kitchen.get_node("Art").find_child("ChairSeat", true, false))
	assert_eq(CourseAudit.new(kitchen).assert_setup(), [] as Array[String])


## The stretch-1 route: three legs (floor along the counter, floor to the chair and up its stair,
## seat up to the table), nine markers about 75 m apart, the door near the end of a ~730 m line.
func test_the_kitchen_route_is_stretch_one() -> void:
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
	assert_eq(CourseAudit.new(kitchen).legs().size(), 3)
	assert_eq(kitchen.marker_progresses.size(), 9)
	for i in range(1, kitchen.marker_progresses.size()):
		var gap := kitchen.marker_progresses[i] - kitchen.marker_progresses[i - 1]
		assert_between(gap, 60.0, 115.0, "marker %d follows %d by %.1f m" % [i, i - 1, gap])
	var length := (kitchen.get_node("CoursePath") as Path3D).curve.get_baked_length()
	assert_between(length, 650.0, 800.0)
	assert_between(kitchen.door_progress, length - 15.0, length)


## #26 place control on the kitchen: the 6 m path-relative fall from its sidecar, its own fog
## (0.0025 /m), a sheet sized to the 100x room, and its crack and barrier lips out of wall rides.
func test_the_kitchen_carries_its_place_control() -> void:
	var kitchen := load(Kitchen.SCENE_PATH).instantiate() as Kitchen
	add_child_autofree(kitchen)
	await wait_physics_frames(2)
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
	var lips: Array[String] = []
	for body in kitchen.get_node("PLAY").get_children():
		if body.is_in_group(Player.NO_RIDE_GROUP):
			lips.append(String(body.name))
	lips.sort()
	assert_eq(lips, [
		"FloorB_0", "FloorD_0", "FloorE_0", "Rug1_0", "Rug2_0", "RugEnd_0", "RugEnd_1",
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
