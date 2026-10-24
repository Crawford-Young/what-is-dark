extends GutTest
## Windowed progress (#26, user ruling "Reseed + ±10 m"): each frame the rider's progress is the
## nearest offset on the line within ±WINDOW of the last one, every teleport reseeds it, and only
## the first frame searches the whole line. The fixtures fold and stack the line so that a global
## nearest-point search jumps legs — the windowed track must not.

const EPS := 0.001

## A U-turn: −z for 20 m, 1.5 m across, back +z for 20 m. Offsets: leg A 0..20, the turn
## 20..21.5, leg B 21.5..41.5.
var _folded := PackedVector3Array([
	Vector3(0, 0, 0), Vector3(0, 0, -20), Vector3(1.5, 0, -20), Vector3(1.5, 0, 0)
])
## Leg B 3 m straight over leg A, running back: offsets A 0..30, the climb 30..33, B 33..63.
var _stacked := PackedVector3Array([
	Vector3(0, 0, 0), Vector3(0, 0, -30), Vector3(0, 3, -30), Vector3(0, 3, 0)
])


func _seeded(points: PackedVector3Array, offset: float) -> CourseProgress:
	var track := CourseProgress.new(points)
	track.reseed(offset)
	return track


# --- the fixtures trap a global search ---------------------------------------------------------


## The rider on leg A, 0.8 m off its line and 1 m up (standing): leg B is nearer in 3D.
func test_a_global_search_on_the_folded_line_jumps_to_the_return_leg() -> void:
	var track := CourseProgress.new(_folded)
	assert_almost_eq(track.nearest(Vector3(0.8, 1, -10)), 31.5, EPS)


func test_a_global_search_on_the_stacked_line_jumps_to_the_leg_overhead() -> void:
	var track := CourseProgress.new(_stacked)
	assert_almost_eq(track.nearest(Vector3(0, 1.6, -10)), 53.0, EPS)


# --- the window ---------------------------------------------------------------------------------


func test_the_windowed_track_stays_on_the_folded_lines_own_leg() -> void:
	var track := _seeded(_folded, 9.5)
	assert_almost_eq(track.track(Vector3(0.8, 1, -10)), 10.0, EPS)
	assert_almost_eq(track.progress(), 10.0, EPS)


func test_the_windowed_track_stays_under_the_leg_overhead() -> void:
	var track := _seeded(_stacked, 9.6)
	assert_almost_eq(track.track(Vector3(0, 1.6, -10)), 10.0, EPS)


## Legit motion is ≤ ~0.6 m a frame at 35 m/s: riding the line itself round the U-turn, the track
## follows every step, through the turn and onto leg B.
func test_the_track_follows_the_line_round_a_corner() -> void:
	var track := CourseProgress.new(_folded)
	var offset := 0.0
	while offset <= 41.5:
		assert_almost_eq(track.track(track.point_at(offset) + Vector3.UP), offset, EPS, str(offset))
		offset += 0.5


## Climbing the stacked line's vertical leg is motion along the line, not a jump between legs.
func test_the_track_follows_a_vertical_climb() -> void:
	var track := _seeded(_stacked, 29.5)
	var offset := 29.5
	while offset <= 40.0:
		assert_almost_eq(track.track(track.point_at(offset)), offset, EPS, str(offset))
		offset += 0.5


## Whatever the rider does between two frames, progress moves at most WINDOW: a jump that skips
## past it lands on the window's edge, never on the far leg.
func test_progress_never_moves_more_than_the_window_in_one_frame() -> void:
	var track := _seeded(_folded, 0.0)
	var got := track.track(Vector3(1.5, 1, 0))
	assert_true(got <= CourseProgress.WINDOW + EPS, str(got))


func test_the_window_is_ten_metres() -> void:
	assert_eq(CourseProgress.WINDOW, 10.0)


# --- seeding ------------------------------------------------------------------------------------


func test_an_unseeded_track_seeds_from_the_first_global_search() -> void:
	var track := CourseProgress.new(_folded)
	assert_false(track.is_seeded())
	assert_almost_eq(track.track(Vector3(1.4, 1, -5)), 36.5, EPS)
	assert_true(track.is_seeded())
	assert_almost_eq(track.track(Vector3(0.8, 1, -10)), 31.5, EPS, "now windowed round leg B")


## A teleport reseeds at the marker: the next frame searches round the marker, not the old spot.
func test_a_reseed_moves_the_window_to_the_marker() -> void:
	var track := _seeded(_folded, 2.0)
	track.reseed(31.5)
	assert_true(track.is_seeded())
	assert_almost_eq(track.progress(), 31.5, EPS)
	assert_almost_eq(track.track(Vector3(0.8, 1, -10)), 31.5, EPS)


func test_a_reseed_clamps_onto_the_line() -> void:
	var track := CourseProgress.new(_folded)
	track.reseed(-5.0)
	assert_eq(track.progress(), 0.0)
	track.reseed(99.0)
	assert_almost_eq(track.progress(), 41.5, EPS)


func test_a_line_of_one_point_faces_forward() -> void:
	var track := CourseProgress.new(PackedVector3Array([Vector3(1, 2, 3)]))
	assert_eq(track.horizontal_tangent(0.0), Vector3.FORWARD)


func test_an_untracked_course_reads_zero_progress() -> void:
	assert_eq(CourseProgress.new(_folded).progress(), 0.0)


## Ties go to the earlier offset, as `CourseLegs.closest_offset` does.
func test_a_tie_goes_to_the_earlier_offset() -> void:
	var track := CourseProgress.new(_folded)
	assert_almost_eq(track.nearest(Vector3(0.75, 0, -10)), 10.0, EPS)


func test_repeated_points_do_not_break_the_search() -> void:
	var line := PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, -10)])
	var track := CourseProgress.new(line)
	assert_almost_eq(track.length(), 10.0, EPS)
	assert_almost_eq(track.nearest(Vector3(0, 0, -4)), 4.0, EPS)


# --- the line -----------------------------------------------------------------------------------


func test_length_is_the_polylines_arc_length() -> void:
	assert_almost_eq(CourseProgress.new(_folded).length(), 41.5, EPS)
	assert_almost_eq(CourseProgress.new(_stacked).length(), 63.0, EPS)


func test_point_at_walks_the_line_and_clamps_at_its_ends() -> void:
	var track := CourseProgress.new(_stacked)
	assert_almost_eq(track.point_at(10.0), Vector3(0, 0, -10), Vector3.ONE * EPS)
	assert_almost_eq(track.point_at(31.0), Vector3(0, 1, -30), Vector3.ONE * EPS)
	assert_almost_eq(track.point_at(-4.0), Vector3(0, 0, 0), Vector3.ONE * EPS)
	assert_almost_eq(track.point_at(80.0), Vector3(0, 3, 0), Vector3.ONE * EPS)


# --- the horizontal tangent (VoidWall, respawn facing) -------------------------------------------


## A climb straight up has no plan heading: the vertical segment keeps the heading of the leg it
## interrupts, so `look_at` never gets an up-parallel direction.
func test_the_horizontal_tangent_of_a_vertical_segment_is_the_leg_before_it() -> void:
	var line := PackedVector3Array([
		Vector3(0, 0, 0), Vector3(0, 0, -10), Vector3(0, 5, -10), Vector3(4, 5, -10)
	])
	var track := CourseProgress.new(line)
	assert_almost_eq(track.horizontal_tangent(5.0), Vector3(0, 0, -1), Vector3.ONE * EPS)
	assert_almost_eq(track.horizontal_tangent(12.0), Vector3(0, 0, -1), Vector3.ONE * EPS)
	assert_almost_eq(track.horizontal_tangent(17.0), Vector3(1, 0, 0), Vector3.ONE * EPS)


func test_a_line_that_opens_with_a_climb_takes_the_first_leg_after_it() -> void:
	var line := PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 5, 0), Vector3(0, 5, -10)])
	var track := CourseProgress.new(line)
	assert_almost_eq(track.horizontal_tangent(2.0), Vector3(0, 0, -1), Vector3.ONE * EPS)
	assert_almost_eq(track.horizontal_tangent(0.0), Vector3(0, 0, -1), Vector3.ONE * EPS)


## A marker exported onto a corner lands a hair before it in float (the kitchen's marker 2 sits
## 3e-7 m short of its vertex). The heading looks `LOOK_AHEAD` on, as the respawn facing always
## did, so it faces down the NEXT segment rather than the one it is leaving.
func test_the_horizontal_tangent_on_a_corner_looks_down_the_next_segment() -> void:
	var track := CourseProgress.new(_folded)
	assert_almost_eq(track.horizontal_tangent(19.9999), Vector3(1, 0, 0), Vector3.ONE * EPS)
	var mid := track.horizontal_tangent(19.5)
	assert_almost_eq(mid, Vector3(1, 0, -1).normalized(), Vector3.ONE * EPS, "the 1 m chord")
	assert_eq(CourseProgress.LOOK_AHEAD, 1.0)


## A ramp's tangent is flattened: the sheet stands upright on a slope.
func test_the_horizontal_tangent_drops_the_slope() -> void:
	var track := CourseProgress.new(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 3, -4)]))
	var tangent := track.horizontal_tangent(2.0)
	assert_almost_eq(tangent, Vector3(0, 0, -1), Vector3.ONE * EPS)


## Past the last vertex the tangent is the last segment's, so the end of the line still faces on.
func test_the_horizontal_tangent_at_the_end_is_the_last_segments() -> void:
	var track := CourseProgress.new(_folded)
	assert_almost_eq(track.horizontal_tangent(41.5), Vector3(0, 0, 1), Vector3.ONE * EPS)
	assert_almost_eq(track.horizontal_tangent(90.0), Vector3(0, 0, 1), Vector3.ONE * EPS)


func test_a_line_with_no_plan_length_faces_forward() -> void:
	var track := CourseProgress.new(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 9, 0)]))
	assert_eq(track.horizontal_tangent(3.0), Vector3.FORWARD)


## The void's head start lies behind the line's start, along its first PLAN heading: a line that
## opens on a ramp must not push the sheet underground.
func test_a_point_behind_the_start_extends_the_first_plan_heading() -> void:
	var track := CourseProgress.new(PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 3, -4)]))
	assert_almost_eq(track.sheet_point(-20.0), Vector3(0, 0, 20), Vector3.ONE * EPS)
	assert_almost_eq(track.sheet_point(2.5), Vector3(0, 1.5, -2), Vector3.ONE * EPS)
	assert_almost_eq(track.sheet_point(9.0), Vector3(0, 3, -4), Vector3.ONE * EPS)


# --- the fall rule (#26, user ruling "6 m below line") ------------------------------------------


func test_below_the_fall_plane_is_always_a_fall() -> void:
	assert_true(CourseProgress.has_fallen(-6.5, -6.0, 0.0, 0.0))
	assert_true(CourseProgress.has_fallen(-6.5, -6.0, -100.0, 6.0), "the plane is a backstop")
	assert_false(CourseProgress.has_fallen(-5.5, -6.0, 0.0, 0.0))


## Opt-in: a fall depth of 0 is the slice — its plane only, however far under the line it rides.
func test_a_zero_fall_depth_keeps_the_plane_only() -> void:
	assert_false(CourseProgress.has_fallen(50.0, -6.0, 90.0, 0.0))


func test_more_than_the_fall_depth_below_the_line_is_a_fall() -> void:
	assert_true(CourseProgress.has_fallen(83.9, -6.0, 90.0, 6.0))
	assert_false(CourseProgress.has_fallen(84.1, -6.0, 90.0, 6.0))
	assert_false(CourseProgress.has_fallen(95.0, -6.0, 90.0, 6.0), "above the line")
