extends GutTest
## Leg frames (#26, user ruling "Leg frames"): the route is straight legs joined by turns, and
## the audit rotates each leg into a −z frame so the existing −z machinery runs per leg. All of
## it is pure arithmetic on the course polyline and on box rows, so it is pinned here exactly.

const L_PATH: Array[Vector3] = [
	Vector3(0, 0, 0), Vector3(0, 0, -10), Vector3(0, 0, -30), Vector3(20, 0, -30)
]


func _row(
	row_name: String, x: Vector2, z: Vector2, top := 0.0, bottom := -1.0, basis := Basis.IDENTITY
) -> Dictionary:
	return {
		"name": row_name,
		"x_min": x.x, "x_max": x.y, "z_min": z.x, "z_max": z.y,
		"top": top, "bottom": bottom,
		"size": Vector3(x.y - x.x, top - bottom, z.y - z.x),
		"basis": basis,
		"level": true,
	}


# --- headings --------------------------------------------------------------------------------


func test_each_cardinal_heading_has_its_quarter_turn_count() -> void:
	assert_eq(CourseLegs.heading_turns(Vector3(0, 0, -5)), 0, "-z")
	assert_eq(CourseLegs.heading_turns(Vector3(3, 0, 0)), 1, "+x")
	assert_eq(CourseLegs.heading_turns(Vector3(0, 0, 2)), 2, "+z")
	assert_eq(CourseLegs.heading_turns(Vector3(-1, 0, 0)), 3, "-x")


## The 10× kitchen line wanders: a segment takes its DOMINANT plan axis, height ignored.
func test_a_diagonal_segment_takes_its_dominant_plan_axis() -> void:
	assert_eq(CourseLegs.heading_turns(Vector3(0.75, 0, -6)), 0)
	assert_eq(CourseLegs.heading_turns(Vector3(-2.3, 1.8, -2)), 3)
	assert_eq(CourseLegs.heading_turns(Vector3(1, 0, -1)), 0, "a tie goes to the z axis")


func test_a_vertical_segment_has_no_heading() -> void:
	assert_eq(CourseLegs.heading_turns(Vector3(0, 5, 0)), -1)


# --- derivation ------------------------------------------------------------------------------


## The slice: one straight −z segment is one identity leg, whose frame changes nothing.
func test_a_straight_minus_z_line_is_one_identity_leg() -> void:
	var legs := CourseLegs.derive([Vector3.ZERO, Vector3(0, 0, -1810)] as Array[Vector3])
	assert_eq(legs.size(), 1)
	var leg: Dictionary = legs[0]
	assert_eq(int(leg["turns"]), 0)
	assert_eq(float(leg["from"]), 0.0)
	assert_eq(float(leg["to"]), 1810.0)
	assert_eq(float(leg["lateral"]), 0.0)


func test_same_heading_segments_merge_and_a_turn_starts_a_leg() -> void:
	var legs := CourseLegs.derive(L_PATH)
	assert_eq(legs.size(), 2)
	assert_eq([int(legs[0]["turns"]), int(legs[1]["turns"])], [0, 1])
	assert_eq([float(legs[0]["from"]), float(legs[0]["to"])], [0.0, 30.0])
	assert_eq([float(legs[1]["from"]), float(legs[1]["to"])], [30.0, 50.0])
	assert_eq(legs[0]["end"], Vector3(0, 0, -30), "the corner closes leg 0")
	assert_eq(legs[1]["start"], Vector3(0, 0, -30), "and opens leg 1")
	assert_eq([int(legs[0]["index"]), int(legs[1]["index"])], [0, 1])


## A climb straight up has no plan heading; it belongs to the leg it interrupts, and its height
## still counts toward the arc length the curve's offsets are measured in.
func test_a_vertical_segment_joins_the_leg_it_interrupts() -> void:
	var legs := CourseLegs.derive(
		[Vector3.ZERO, Vector3(0, 0, -10), Vector3(0, 6, -10), Vector3(0, 6, -20)] as Array[Vector3]
	)
	assert_eq(legs.size(), 1)
	assert_eq(float(legs[0]["to"]), 26.0)


func test_a_leading_vertical_segment_takes_the_first_real_heading() -> void:
	var legs := CourseLegs.derive(
		[Vector3.ZERO, Vector3(0, 5, 0), Vector3(4, 5, 0)] as Array[Vector3]
	)
	assert_eq(legs.size(), 1)
	assert_eq(int(legs[0]["turns"]), 1)


func test_a_line_with_no_plan_length_is_one_minus_z_leg() -> void:
	var legs := CourseLegs.derive([Vector3.ZERO, Vector3(0, 9, 0)] as Array[Vector3])
	assert_eq(legs.size(), 1)
	assert_eq(int(legs[0]["turns"]), 0)
	var single := CourseLegs.derive([Vector3(1, 0, 2)] as Array[Vector3])
	assert_eq(single.size(), 1, "a one-point line still yields a leg")
	assert_eq(float(single[0]["to"]), 0.0)


# --- frames ----------------------------------------------------------------------------------


## Every heading lands on −z, and the leg's own line lands on frame x = 0 — that is what makes
## "±x relative to the leg" and "lateral to the tangent" mean the same thing on every leg.
func test_every_heading_runs_down_minus_z_along_frame_x_zero() -> void:
	var start := Vector3(7, 0, -3)
	for heading in [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)]:
		var leg: Dictionary = CourseLegs.derive([start, start + heading * 10.0] as Array[Vector3])[0]
		var a := CourseLegs.frame_xz(leg, start.x, start.z)
		var b := CourseLegs.frame_xz(leg, start.x + heading.x * 10.0, start.z + heading.z * 10.0)
		assert_almost_eq(a[0], 0.0, CourseLaw.EPS, "start on the line, %s" % str(heading))
		assert_almost_eq(b[0], 0.0, CourseLaw.EPS, "end on the line, %s" % str(heading))
		assert_almost_eq(a[1] - b[1], 10.0, CourseLaw.EPS, "runs −z, %s" % str(heading))


## The ray grid is laid out in the frame and queried in the world, so the round trip must be
## exact — quarter turns are component swaps, never trigonometry.
func test_frame_and_world_are_exact_inverses_for_every_quarter_turn() -> void:
	var start := Vector3(7, 0, -3)
	for heading in [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)]:
		var leg: Dictionary = CourseLegs.derive([start, start + heading * 10.0] as Array[Vector3])[0]
		var f := CourseLegs.frame_xz(leg, 2.25, -41.5)
		var w := CourseLegs.world_xz(leg, f[0], f[1])
		assert_eq(w, [2.25, -41.5] as Array[float], str(heading))


## The slice regression rides on this: the identity leg must hand back the very numbers it was
## given, so a single −z leg cannot move one byte of the audit output.
func test_the_identity_frame_returns_the_row_unchanged() -> void:
	var leg: Dictionary = CourseLegs.derive([Vector3.ZERO, Vector3(0, 0, -50)] as Array[Vector3])[0]
	var tilted := Basis(Vector3.RIGHT, 0.3)
	var row := _row("A", Vector2(-1.234567, 3.5), Vector2(-20.1, -4.9), 0.25, -0.75, tilted)
	row["node"] = null
	var framed := CourseLegs.frame_row(leg, row)
	assert_eq(framed, row)


func test_a_plus_x_leg_rotates_the_aabb_and_basis_into_minus_z() -> void:
	var leg: Dictionary = CourseLegs.derive([Vector3.ZERO, Vector3(30, 0, 0)] as Array[Vector3])[0]
	var framed := CourseLegs.frame_row(leg, _row("A", Vector2(2, 6), Vector2(-3, -1), 0.5, -0.5))
	# +x → −z and +z → +x: world x 2..6 runs to frame z −6..−2, world z −3..−1 to frame x −3..−1.
	assert_eq([framed["x_min"], framed["x_max"]], [-3.0, -1.0])
	assert_eq([framed["z_min"], framed["z_max"]], [-6.0, -2.0])
	assert_eq([framed["top"], framed["bottom"]], [0.5, -0.5], "height is untouched")
	var basis: Basis = framed["basis"]
	assert_eq(basis.x, Vector3(0, 0, -1), "the box's local x now points down the leg")
	assert_eq(basis.z, Vector3(1, 0, 0))
	assert_eq(basis.y, Vector3.UP)


func test_the_frame_is_lateral_to_the_legs_own_line() -> void:
	# A −x leg running along world z = 12: its line becomes frame x = 0.
	var leg: Dictionary = CourseLegs.derive(
		[Vector3(40, 0, 12), Vector3(0, 0, 12)] as Array[Vector3]
	)[0]
	var framed := CourseLegs.frame_row(leg, _row("A", Vector2(10, 20), Vector2(13, 15)))
	assert_eq([framed["x_min"], framed["x_max"]], [-3.0, -1.0])
	assert_eq([framed["z_min"], framed["z_max"]], [10.0, 20.0])


## A rounded turn (#26) hands over to the next leg halfway round its arc, off the straight line the
## leg then runs along. Frame x = 0 is that straight line, or every law measured "off the leg's
## line" (the shell sides, the marker ring, the spans' lanes) would be measured off the arc.
func test_a_rounded_turn_leaves_the_frame_on_the_legs_straight_line() -> void:
	var line: Array[Vector3] = [Vector3(0, 0, 0), Vector3(0, 0, -30)]
	for i in range(1, 9):
		var t := (PI * 0.5) * i / 8.0
		line.append(Vector3(20.0 - 20.0 * cos(t), 0, -30.0 - 20.0 * sin(t)))
	line.append(Vector3(80, 0, -50))
	var legs := CourseLegs.derive(line)
	assert_eq(legs.size(), 2)
	assert_almost_eq((legs[1]["start"] as Vector3).x, 20.0 - 20.0 * sqrt(0.5), 0.001, "mid-arc")
	assert_almost_eq(CourseLegs.frame_xz(legs[0], 0, -10)[0], 0.0, CourseLaw.EPS)
	assert_almost_eq(CourseLegs.frame_xz(legs[1], 60, -50)[0], 0.0, CourseLaw.EPS)


## Two segments of a leg can be equally long and stand off different lines: the earlier one gives
## the leg its frame x = 0.
func test_a_tie_for_the_longest_segment_takes_the_earlier_lateral() -> void:
	var legs := CourseLegs.derive(
		[Vector3.ZERO, Vector3(0, 0, -10), Vector3(3, 0, -14), Vector3(3, 0, -24)] as Array[Vector3]
	)
	assert_eq(legs.size(), 1)
	assert_eq(float(legs[0]["lateral"]), 0.0)


# --- membership ------------------------------------------------------------------------------


func test_closest_offset_is_arc_length_to_the_nearest_point() -> void:
	assert_almost_eq(CourseLegs.closest_offset(L_PATH, Vector3(-3, 0, -5)), 5.0, CourseLaw.EPS)
	assert_almost_eq(CourseLegs.closest_offset(L_PATH, Vector3(5, 0, -31)), 35.0, CourseLaw.EPS)
	assert_almost_eq(CourseLegs.closest_offset(L_PATH, Vector3(0, 0, 9)), 0.0, CourseLaw.EPS)
	assert_almost_eq(CourseLegs.closest_offset(L_PATH, Vector3(99, 0, -30)), 50.0, CourseLaw.EPS)


## Every point has a nearest place on the line, so every box lands in at least one leg — nothing
## goes unaudited — and a box spanning a corner lands in both.
func test_a_box_belongs_to_every_leg_its_footprint_projects_onto() -> void:
	var legs := CourseLegs.derive(L_PATH)
	assert_eq(CourseLegs.row_legs(legs, L_PATH, _row("A", Vector2(-1, 1), Vector2(-8, -2))), [0])
	assert_eq(
		CourseLegs.row_legs(legs, L_PATH, _row("B", Vector2(-2, 8), Vector2(-34, -26))), [0, 1]
	)
	assert_eq(CourseLegs.row_legs(legs, L_PATH, _row("C", Vector2(10, 16), Vector2(-31, -29))), [1])


func test_on_a_single_leg_every_box_belongs_to_it() -> void:
	var line: Array[Vector3] = [Vector3.ZERO, Vector3(0, 0, -100)]
	var legs := CourseLegs.derive(line)
	var far := _row("Far", Vector2(500, 600), Vector2(300, 400))
	for row in [far, _row("Behind", Vector2(-1, 1), Vector2(5, 9))]:
		assert_eq(CourseLegs.row_legs(legs, line, row), [0], str(row["name"]))


## A marker is a curve offset already; one standing on the corner is checked in both legs.
func test_an_offset_belongs_to_the_legs_whose_range_holds_it() -> void:
	var legs := CourseLegs.derive(L_PATH)
	assert_eq(CourseLegs.offset_legs(legs, 10.0, 0.1), [0])
	assert_eq(CourseLegs.offset_legs(legs, 30.05, 0.1), [0, 1])
	assert_eq(CourseLegs.offset_legs(legs, 40.0, 0.1), [1])
	assert_eq(CourseLegs.offset_legs(legs, -5.0, 0.1), [0], "the first leg is open behind")
	assert_eq(CourseLegs.offset_legs(legs, 70.0, 0.1), [1], "the last leg is open ahead")


# --- corners ---------------------------------------------------------------------------------


## A junction is keyed by the surface its turn stands on: the highest box under the corner whose
## top sits within the band of the line's height. A ceiling overhead is not it.
func test_the_corner_surface_is_the_highest_top_in_the_band_under_the_corner() -> void:
	var at := Vector3(0, 0, -30)
	var rows: Array[Dictionary] = [
		_row("Low", Vector2(-5, 5), Vector2(-35, -25), -0.5, -1.5),
		_row("Deck", Vector2(-2, 2), Vector2(-32, -28), 0.0, -1.0),
		_row("Ceiling", Vector2(-5, 5), Vector2(-35, -25), 6.0, 5.0),
		_row("Aside", Vector2(3, 9), Vector2(-35, -25), 0.0, -1.0),
	]
	assert_eq(CourseLegs.corner_surface(rows, at), "Deck")


func test_a_corner_over_void_has_no_surface() -> void:
	var rows: Array[Dictionary] = [_row("Deep", Vector2(-5, 5), Vector2(-35, -25), -9.0, -10.0)]
	assert_eq(CourseLegs.corner_surface(rows, Vector3(0, 0, -30)), "")


# --- fix round: coverage and tightness ---------------------------------------------------------


func test_a_line_with_no_points_is_one_identity_leg_at_the_origin() -> void:
	var legs := CourseLegs.derive([] as Array[Vector3])
	assert_eq(legs.size(), 1)
	assert_eq(int(legs[0]["turns"]), 0)
	assert_eq(legs[0]["start"], Vector3.ZERO)
	assert_eq([float(legs[0]["from"]), float(legs[0]["to"])], [0.0, 0.0])


func test_a_plus_z_leg_turns_the_aabb_and_basis_half_round() -> void:
	var leg: Dictionary = CourseLegs.derive([Vector3.ZERO, Vector3(0, 0, 30)] as Array[Vector3])[0]
	assert_eq(int(leg["turns"]), 2)
	var framed := CourseLegs.frame_row(leg, _row("A", Vector2(2, 6), Vector2(1, 3)))
	assert_eq([framed["x_min"], framed["x_max"]], [-6.0, -2.0])
	assert_eq([framed["z_min"], framed["z_max"]], [-3.0, -1.0])
	var basis: Basis = framed["basis"]
	assert_eq(basis.x, Vector3(-1, 0, 0))
	assert_eq(basis.z, Vector3(0, 0, -1))


func test_a_zero_length_segment_adds_no_arc_length() -> void:
	var line: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3(0, 0, -10)]
	assert_almost_eq(CourseLegs.closest_offset(line, Vector3(1, 0, -4)), 4.0, CourseLaw.EPS)
	assert_almost_eq(CourseLegs.closest_offset(line, Vector3(0, 0, 3)), 0.0, CourseLaw.EPS)


func test_a_corner_inside_the_footprint_on_x_only_has_no_surface() -> void:
	var rows: Array[Dictionary] = [_row("Beside", Vector2(-5, 5), Vector2(-20, -10))]
	assert_eq(CourseLegs.corner_surface(rows, Vector3(0, 0, -30)), "")


## A drop off a leg's end (#30), pinned at each bound; leg 1 ends at x 10, its frame's z -10.
func test_a_drop_past_a_corner_is_deep_past_the_end_and_on_a_later_same_heading_leg() -> void:
	var line: Array[Vector3] = [
		Vector3.ZERO, Vector3(0, 0, -30), Vector3(10, 0, -30), Vector3(10, 0, -60),
		Vector3(20, 0, -60), Vector3(20, 0, 0)
	]
	var legs := CourseLegs.derive(line)
	var apex := CourseLaw.JUMP_APEX
	var cases := [
		[0, [2], -20.0, -30.0, true, "at the corner"],
		[0, [2], -20.0, -29.9, false, "starts before the corner"],
		[0, [2], -apex - 0.01, -40.0, true, "just past the window"],
		[0, [2], -apex, -40.0, false, "the window's own edge"],
		[0, [2], 20.0, -40.0, false, "above"],
		[0, [0, 2], -20.0, -40.0, false, "the leg's own floor"],
		[0, [1, 2], -20.0, -40.0, false, "the next leg's floor"],
		[0, [3], -20.0, -40.0, false, "a crossing leg"],
		[0, [4], -20.0, -40.0, false, "the return leg"],
		[2, [0], -20.0, -90.0, false, "an earlier leg"],
		[1, [3], -20.0, -10.0, true, "a sideways leg's corner"],
		[1, [3], -20.0, -9.9, false, "beneath a sideways leg"],
	]
	for case: Array in cases:
		var far_legs: Array[int] = []
		far_legs.assign(case[1])
		assert_eq(
			CourseLegs.is_drop_past_corner(legs, case[0], far_legs, 0.0, case[2], case[3]),
			case[4], case[5]
		)


## Membership is the SET of legs a box's samples land on, never the interval between them: at
## 100× a room-sized box would otherwise join every leg its corners happen to bracket.
func test_a_box_joins_only_the_legs_its_samples_land_on() -> void:
	var u_path: Array[Vector3] = [
		Vector3.ZERO, Vector3(0, 0, -30), Vector3(10, 0, -30), Vector3(10, 0, 0)
	]
	var legs := CourseLegs.derive(u_path)
	assert_eq(legs.size(), 3)
	var straddle := _row("Straddle", Vector2(-2, 12), Vector2(-10, -5))
	assert_eq(CourseLegs.row_legs(legs, u_path, straddle), [0, 2], "never the U's base between")


## 3D projection keeps a leg stacked above another out of it.
func test_a_box_on_a_stacked_leg_belongs_to_that_leg_alone() -> void:
	var stacked: Array[Vector3] = [
		Vector3.ZERO, Vector3(0, 0, -20), Vector3(0, 10, -20), Vector3(0, 10, 0)
	]
	var legs := CourseLegs.derive(stacked)
	assert_eq(legs.size(), 2)
	var upper := _row("Upper", Vector2(-1, 1), Vector2(-15, -5), 10.0, 9.0)
	var lower := _row("Lower", Vector2(-1, 1), Vector2(-15, -5), 0.0, -1.0)
	assert_eq(CourseLegs.row_legs(legs, stacked, upper), [1])
	assert_eq(CourseLegs.row_legs(legs, stacked, lower), [0])


## A span's far end: this leg's own floors, the next leg's (the corner hand-off), and — so the
## floor straight on past a corner (a barrier) is still found — a later leg running the same
## heading at a height a jump can reach. A parallel return leg or a stacked leg never answers.
func test_the_successor_of_a_leg_is_its_own_the_next_or_a_straight_on_same_level_leg() -> void:
	var line: Array[Vector3] = [
		Vector3.ZERO, Vector3(0, 0, -30), Vector3(10, 0, -30), Vector3(10, 0, -60),
		Vector3(20, 0, -60), Vector3(20, 0, 0)
	]
	var legs := CourseLegs.derive(line)
	assert_eq(legs.size(), 5, "−z, +x, −z, +x, +z")
	assert_true(CourseLegs.successor_allowed(legs, 0, [0] as Array[int], 0.0, 0.0), "own")
	assert_true(CourseLegs.successor_allowed(legs, 0, [1] as Array[int], 0.0, 9.0), "next leg")
	assert_true(CourseLegs.successor_allowed(legs, 0, [2] as Array[int], 0.0, 2.0), "straight on")
	assert_false(
		CourseLegs.successor_allowed(legs, 0, [2] as Array[int], 0.0, 20.0), "straight on, stacked"
	)
	assert_false(
		CourseLegs.successor_allowed(legs, 0, [4] as Array[int], 0.0, 0.0), "the return leg"
	)
	assert_false(CourseLegs.successor_allowed(legs, 0, [3] as Array[int], 0.0, 0.0), "a far +x leg")
	assert_false(CourseLegs.successor_allowed(legs, 2, [1] as Array[int], 0.0, 0.0), "behind")
