extends GutTest
## What a course recording says happened (issue #26): the resets and how each ended, derived from
## the rows. The rides here are made row by row; `test_ride_report_live.gd` rides the real course.

const Maker := preload("res://tests/fixtures/ride_maker.gd")


## 400 m straight down −z at y 0, door at 390, fall 6 m under the line.
func _place(fall_depth := 6.0) -> RidePlace:
	var place := RidePlace.new()
	place.door_progress = 390.0
	place.fall_y = -50.0
	place.fall_depth = fall_depth
	place.line = CourseProgress.new(PackedVector3Array([Vector3.ZERO, Vector3(0, 0, -400)]))
	place.boxes = [
		_box("Floor_0", Vector3(0, -1, -50), Vector3(20, 2, 120)),
		_box("Step_0", Vector3(0, 0, -120), Vector3(20, 4, 20)),
		_box("Step_1", Vector3(0, 0, -125), Vector3(20, 8, 10)),
		_box("Even_0", Vector3(0, -1, -160), Vector3(20, 2, 20)),
		_box("Even_1", Vector3(0, -1, -180), Vector3(20, 2, 20)),
	]
	place.boxes[-1]["erode"] = {"axis": 2, "min": 10.0, "anchor": -1}
	return place


func _box(box_name: String, center: Vector3, size: Vector3) -> Dictionary:
	return {"name": box_name, "object": box_name.get_slice("_", 0), "center": center, "size": size}


func _ride(place := _place()) -> Maker:
	return Maker.new(place, Vector3.ZERO)


func test_a_plain_ride_has_no_resets() -> void:
	assert_eq(_ride().go(Vector3(0, 0, -300), 35.0).trail().resets.size(), 0)


## The fastest legal motion is a move, not a reset: 80 m/s, and a wall kick's jolt.
func test_speed_alone_is_never_a_reset() -> void:
	assert_eq(_ride().go(Vector3(5, 3, -300), 80.0).trail().resets.size(), 0)


func test_a_fall_is_a_reset_from_under_the_line() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -120), 20.0).go(Vector3(0, -6.2, -130), 20.0)
	var fell_at: int = ride.rows - 1
	ride.fall_to(Vector3(0, 1, -100))
	var back_at: int = ride.rows - roundi(0.18 * 120)
	ride.stay(0.5).go(Vector3(0, 0, -150), 11.0)
	var trail: RideTrail = ride.trail()
	assert_eq(trail.resets.size(), 1)
	var reset := trail.resets[0]
	assert_eq(reset["kind"], RideTrail.FALL)
	assert_eq(reset["row"], fell_at + 1, "the row the course holds them on, where they fell")
	assert_eq(reset["at"], back_at, "the first row back")
	assert_almost_eq(trail.seconds_to_moving(reset), 0.12 + 0.18 + 0.5, 0.03)


func test_a_fall_through_the_plane_needs_no_line() -> void:
	var place := _place(0.0)
	place.line = null
	var ride: Maker = _ride(place).go(Vector3(0, 0, -120), 20.0).go(Vector3(0, -50.1, -130), 40.0)
	var trail: RideTrail = ride.fall_to(Vector3(0, 1, -100)).trail()
	assert_eq(trail.resets[0]["kind"], RideTrail.FALL)


func test_a_catch_is_a_reset_with_the_dark_on_the_rider() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -230), 20.0, {"on_floor": 1})
	var caught_at: int = ride.rows
	var trail: RideTrail = ride.catch_to(Vector3(0, 1, -100)).go(Vector3(0, 0, -150), 11.0).trail()
	assert_eq(trail.resets.size(), 1)
	assert_eq(trail.resets[0]["kind"], RideTrail.CATCH)
	assert_eq(trail.resets[0]["row"], caught_at)
	assert_almost_eq(trail.seconds_to_moving(trail.resets[0]), 3.9, 0.03)


## Caught standing on the first marker: the respawn moves them 1 m up, too little for a jump.
func test_a_catch_on_the_first_marker_still_counts() -> void:
	var ride: Maker = _ride().stay(1.0, Vector3.ZERO, {"on_floor": 1}).catch_to(Vector3(0, 0.9, 0))
	assert_eq(ride.trail().resets.size(), 1)
	assert_eq(ride.trail().resets[0]["kind"], RideTrail.CATCH)


## Under the line AND touched by the dark: the hold says which, 0.12 s for a fall, 3.1 s for a catch.
func test_both_signs_at_once_are_told_apart_by_the_hold() -> void:
	var fallen: Maker = _ride().go(Vector3(0, -6.5, -120), 20.0)
	fallen.gap = -1.0
	assert_eq(fallen.fall_to(Vector3(0, 1, -100)).trail().resets[0]["kind"], RideTrail.FALL)
	var caught: Maker = _ride().go(Vector3(0, -6.5, -120), 20.0).catch_to(Vector3(0, 1, 0))
	assert_eq(caught.trail().resets[0]["kind"], RideTrail.CATCH)


func test_a_loop_counts_its_door_or_the_key() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -392), 30.0)
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	ride.go(Vector3(0, 0, -50), 30.0)
	ride.at = Vector3(0, 1, 0)
	ride.loop = 2
	var trail: RideTrail = ride.stay(0.1).trail()
	assert_eq(trail.resets.size(), 2)
	assert_eq(trail.resets[0]["kind"], RideTrail.DOOR)
	assert_eq(trail.resets[1]["kind"], RideTrail.SKIP)


func test_a_jump_nothing_explains_is_unclear_with_its_reason() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -120), 20.0)
	ride.at = Vector3(0, 1, -10)
	var reset: Dictionary = ride.stay(0.1).trail().resets[0]
	assert_eq(reset["kind"], RideTrail.UNCLEAR)
	assert_string_contains(reset["why"], "110 m")
	assert_string_contains(reset["why"], "40.0 m behind")


func test_a_recording_that_stops_mid_catch_or_mid_fall_still_counts_it() -> void:
	var caught: Maker = _ride().go(Vector3(0, 0, -50), 20.0)
	caught.gap = 0.0
	var reset: Dictionary = caught.stay(1.0, Vector3(0, 0, -1)).trail().resets[0]
	assert_eq(reset["kind"], RideTrail.CATCH)
	assert_eq(reset["at"], caught.rows, "never back")
	var fallen: Maker = _ride().go(Vector3(0, -6.5, -50), 20.0)
	assert_eq(fallen.trail().resets[0]["kind"], RideTrail.FALL)
	assert_eq(fallen.trail().seconds_to_moving(fallen.trail().resets[0]), -1.0)


## New files say when the course holds the rider (never for a loop); the answers must be the same
## without it.
func test_the_new_columns_give_the_same_resets() -> void:
	for ride: Maker in [_ride(), _ride().with_new_columns()]:
		ride.go(Vector3(0, -6.2, -130), 20.0).fall_to(Vector3(0, 1, -100))
		ride.go(Vector3(0, 0, -180), 20.0).catch_to(Vector3(0, 1, 0)).go(Vector3(0, 0, -391), 20.0)
		ride.at = Vector3(0, 1, 0)
		ride.loop = 1
		ride.stay(0.1, Vector3(0, 0, -20))
		var kinds: Array = ride.trail().resets.map(func(r: Dictionary) -> String: return r["kind"])
		assert_eq(kinds, [RideTrail.FALL, RideTrail.CATCH, RideTrail.DOOR])


## With `held`, a rider who already stood still when the dark arrived is not held from then on.
func test_held_dates_the_catch_of_a_standing_rider() -> void:
	var ride: Maker = _ride().with_new_columns().go(Vector3(0, 0, -50), 20.0)
	ride.gap = 0.0
	ride.stay(1.0, Vector3.ZERO, {"on_floor": 1})
	var held_from: int = ride.rows
	var trail: RideTrail = ride.catch_to(Vector3(0, 1, 0)).trail()
	assert_eq(trail.resets[0]["row"], held_from)


func test_each_touch_of_the_floor_is_a_landing_on_its_box() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -100), 20.0, {"on_floor": 1})
	ride.go(Vector3(0, 3, -110), 20.0).go(Vector3(0, 2, -112), 20.0).stay(0.02, Vector3.ZERO, {"on_floor": 1})
	ride.go(Vector3(0, 5, -118), 20.0).go(Vector3(0, 4, -121), 20.0).stay(0.02, Vector3.ZERO, {"on_floor": 1})
	var trail: RideTrail = ride.trail()
	var boxes := trail.landings.map(func(l: Dictionary) -> String: return l["box"])
	assert_eq(boxes, ["Floor_0", "Step_0", "Step_1"])
	assert_eq(trail.box_before(trail.landings[2]["row"] - 1), "Step_0")
	assert_eq(trail.box_before(0), "Floor_0")


func test_ticks_are_the_clock_when_slow_frames_bunch_the_rows() -> void:
	var trail: RideTrail = _ride().stay(2.0).trail()
	assert_almost_eq(trail.seconds(0, 120), 1.0, 0.0001)


func test_a_place_is_built_from_the_course_s_own_data() -> void:
	var kitchen := RidePlace.for_ride("kitchen")
	assert_eq(kitchen.door_progress, Kitchen.spec().door_progress)
	assert_eq(kitchen.fall_depth, 6.0)
	assert_eq(RidePlace.for_ride("kitchen-dressed").boxes.is_empty(), false)
	var first := RidePlace.for_ride("first-course")
	assert_eq(first.fall_y, Slice.FALL_Y)
	assert_null(RidePlace.for_ride("surf-lab"))


func test_the_door_still_counts_when_the_loop_comes_0_15_s_later() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -392), 30.0).stay(0.15)
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	assert_eq(ride.stay(0.1).trail().resets[0]["kind"], RideTrail.DOOR)


## The flash holds nobody: a rider can bounce back over the door's line before the loop's jump.
func test_the_door_counts_when_they_are_back_before_it_at_the_jump() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -390.5), 30.0).go(Vector3(0, 0, -388.5), 15.0)
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	assert_eq(ride.stay(0.1).trail().resets[0]["kind"], RideTrail.DOOR)


## Caught in the door's flash, the lap doesn't end; the L pressed after it is no door.
func test_l_after_a_catch_at_the_door_is_the_key() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -391), 30.0).catch_to(Vector3(0, 1, -200))
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	var kinds: Array = ride.stay(0.1).trail().resets.map(func(r: Dictionary) -> String: return r["kind"])
	assert_eq(kinds, [RideTrail.CATCH, RideTrail.SKIP])


func test_a_jump_of_3_m_that_speed_cannot_explain_is_seen() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -30), 30.0)
	ride.at += Vector3(3, 0, 0)
	assert_eq(ride.go(Vector3(3, 0, -40), 30.0).trail().resets.size(), 1)


const DOWN := {"on_floor": 1}


## Running from one floor onto the next is no landing, and most of a course is crossed that way.
func test_the_box_under_the_feet_is_read_on_every_row_on_the_floor() -> void:
	var ride: Maker = _ride()
	ride.at = Vector3(0, 0, -160)
	var trail: RideTrail = ride.go(Vector3(0, 0, -180), 20.0, DOWN).go(Vector3(0, -1, -193), 20.0).trail()
	assert_eq(trail.landings.size(), 1)
	assert_eq(trail.feet_on(30), "Even_0")
	assert_eq(trail.feet_on(100), "Even_1")
	assert_eq(trail.feet_on(trail.table.size - 1), "", "in the air")
	assert_eq(trail.box_before(trail.table.size - 1), "Even_1", "they ran onto it, then off it")
	var walked: Array = trail.footings.map(func(f: Dictionary) -> String: return f["box"])
	assert_eq(walked, ["Even_0", "Even_1"])


## Even_1 is 20 m at loop 0 and 10 m at the plateau, its far edge pulled back.
func test_a_box_is_as_big_as_it_is_at_that_loop() -> void:
	var place := _place()
	assert_eq(place.box_under(Vector3(0, 0, -172), 0), "Even_1")
	assert_eq(place.box_under(Vector3(0, 0, -172), 5), "")
	assert_eq(place.box_under(Vector3(0, 0, -181), 5), "Even_1")
	var ride: Maker = _ride(place)
	ride.at = Vector3(0, 0, -172)
	ride.loop = 5
	assert_eq(ride.stay(0.1, Vector3.ZERO, DOWN).trail().box_before(5), "")


## The whole kitchen at every loop against the course's own erosion.
func test_the_kitchen_s_boxes_erode_as_the_course_s_do() -> void:
	var place := RidePlace.for_ride("kitchen")
	var course := (load(Kitchen.SCENE_PATH) as PackedScene).instantiate() as Kitchen
	add_child_autofree(course)
	var compared := 0
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		course.loop_logic.loop_count = loop
		course.apply_erosion()
		for box in place.boxes_at(loop):
			var body := course.find_child(box["name"], true, false) as Node3D
			var shape := (body.get_node("Col") as CollisionShape3D).shape as BoxShape3D
			assert_almost_eq(box["low"], body.global_position - shape.size / 2.0, Vector3.ONE * 0.001)
			assert_almost_eq(box["high"], body.global_position + shape.size / 2.0, Vector3.ONE * 0.001)
			compared += 1
	assert_eq(compared, place.boxes.size() * 6)


## A metre over a floor is not on it, whatever `on_floor` says.
func test_feet_a_metre_over_a_box_are_not_on_it() -> void:
	assert_eq(_place().box_under(Vector3(0, 0.05, -160)), "Even_0")
	assert_eq(_place().box_under(Vector3(0, 1.0, -160)), "")
	assert_eq(_place().box_under(Vector3(0, -1.0, -160)), "")


## The respawn drops the rider from the air: until they touch down they have stood on nothing.
func test_a_reset_forgets_the_floor_before_it() -> void:
	var ride: Maker = _ride()
	ride.at = Vector3(0, 0, -160)
	ride.go(Vector3(0, 0, -169), 20.0, DOWN).go(Vector3(0, -6.5, -200), 40.0)
	ride.fall_to(Vector3(0, 1, -100)).go(Vector3(0, 1, -115), 20.0).go(Vector3(0, -6.5, -116), 20.0)
	var trail: RideTrail = ride.fall_to(Vector3(0, 1, -100)).trail()
	assert_eq(trail.resets.size(), 2)
	assert_eq(trail.box_before(trail.resets[0]["row"]), "Even_0")
	assert_eq(trail.box_before(trail.resets[1]["row"]), "")


## L in the first half second after a door: what lies before the loop's jump is the last lap's.
func test_l_right_after_a_door_is_the_key() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -392), 30.0).stay(0.15)
	for loop: int in [1, 2, 3]:
		ride.at = Vector3(0, 1, 0)
		ride.loop = loop
		ride.stay(0.16, Vector3(0, 0, -1))
	var kinds: Array = ride.trail().resets.map(func(r: Dictionary) -> String: return r["kind"])
	assert_eq(kinds, [RideTrail.DOOR, RideTrail.SKIP, RideTrail.SKIP])


## A fall in the door's flash cancels the loop, so the jump that comes after it is L's.
func test_l_right_after_a_fall_at_the_door_is_the_key() -> void:
	var ride: Maker = _ride().go(Vector3(0, -6.5, -391), 60.0).fall_to(Vector3(0, 1, -100))
	ride.stay(0.15)
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	var kinds: Array = ride.stay(0.1).trail().resets.map(func(r: Dictionary) -> String: return r["kind"])
	assert_eq(kinds, [RideTrail.FALL, RideTrail.SKIP])


func test_the_door_s_row_is_the_first_one_past_it() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -390.001), 30.0)
	var crossed: int = ride.rows - 1
	ride.stay(0.15, Vector3(0, 0, -30))
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	assert_eq(ride.stay(0.1).trail().resets[0]["crossed"], crossed)


## Outside a corner of the line the progress stands still. A door on that corner (the dressed
## kitchen's) reads as reached on every such row, rounded to the millimetre, and none has reached it.
func test_standing_a_hair_short_of_the_door_is_not_through_it() -> void:
	var place := _place()
	place.door_progress = 389.9996
	var short := {"progress_m": 389.99955}
	var ride: Maker = Maker.new(place, Vector3.ZERO).go(Vector3(0, 0, -389), 30.0)
	ride.stay(0.2, Vector3.ZERO, short)
	assert_string_contains(ride.text(), ",390.000,")
	assert_eq(ride.trail().resets, [], "the recording stops there")
	var through: int = ride.rows
	ride.stay(0.15, Vector3.ZERO, {"progress_m": 390.0002})
	assert_eq(ride.trail().resets, [], "a millimetre file can't say they are through")
	ride.stay(0.1, Vector3.ZERO, {"progress_m": 390.001})
	assert_eq(ride.trail().resets[0]["crossed"], through + 18, "the first row surely past it")
	ride = Maker.new(place, Vector3.ZERO).go(Vector3(0, 0, -389), 30.0)
	ride.stay(0.2, Vector3.ZERO, short)
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	assert_eq(ride.stay(0.1).trail().resets[0]["kind"], RideTrail.SKIP, "L from there is the key")


## Rows lost from the middle can hide a fall and the way back: no answer may bridge them.
func test_a_hole_in_the_recording_is_unclear() -> void:
	var rows: PackedStringArray = _ride().go(Vector3(0, 0, -300), 35.0).text().split("\n")
	for i in 60:
		rows.remove_at(100)
	var trail := RideTrail.new(RideTable.parse("\n".join(rows)), _place())
	assert_eq(trail.resets.size(), 1)
	assert_eq(trail.resets[0]["kind"], RideTrail.UNCLEAR)
	assert_string_contains(trail.resets[0]["why"], "0.5 s of the recording are missing")
	rows = _ride().go(Vector3(0, 0, -300), 35.0).text().split("\n")
	rows.remove_at(100)
	trail = RideTrail.new(RideTable.parse("\n".join(rows)), _place())
	assert_eq(trail.resets.size(), 0, "one damaged row hides nothing")


## 0.1 s is 12 ticks: less than any fall holds the rider.
func test_a_hole_hides_a_fall_from_0_1_s_on() -> void:
	for apart: int in [12, 13]:
		var ride: Maker = _ride().go(Vector3(0, 0, -100), 35.0)
		ride.tick += apart - 1
		var trail: RideTrail = ride.go(Vector3(0, 0, -200), 35.0).trail()
		var kinds := trail.resets.map(func(reset: Dictionary) -> String: return reset["kind"])
		assert_eq(kinds, [] if apart == 12 else [RideTrail.UNCLEAR], "%d ticks apart" % apart)
	assert_gt(SwallowDirector.FALL_FADE_OUT, 12.0 / Engine.physics_ticks_per_second)


## The rows on which they reached the door are gone: the first one after the hole is past it.
func test_a_door_reached_in_a_hole_still_counts() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -380), 50.0)
	ride.tick += 60
	ride.at = Vector3(0, 0, -391)
	var after: int = ride.rows
	ride.stay(0.15, Vector3(0, 0, -30))
	ride.at = Vector3(0, 1, 0)
	ride.loop = 1
	var trail: RideTrail = ride.stay(0.1).trail()
	var resets := trail.resets
	assert_eq([resets[1]["kind"], resets[1].get("crossed")], [RideTrail.DOOR, after])


## The reader's own numbers, held to the player and the respawns they stand for.
func test_the_reader_s_numbers_are_the_game_s() -> void:
	var player := (load("res://scenes/player.tscn") as PackedScene).instantiate() as Player
	var capsule := (player.get_node("Collider") as CollisionShape3D).shape as CapsuleShape3D
	assert_almost_eq(RidePlace.FOOT, capsule.radius, 0.0001)
	player.free()
	var caught := SwallowDirector.FADE_OUT + SwallowDirector.HOLD
	assert_between(RideTrail._HOLD_SPLIT, SwallowDirector.FALL_FADE_OUT * 3.0, caught / 2.0)
	assert_between(RideTrail._FLASH, SwallowDirector.LOOP_FLASH_OUT + 0.2, SwallowDirector.LOOP_FLASH_OUT + 0.5)


## On a floor's edge the feet sink a few centimetres and come back: that is no landing. A jump that
## comes down on the same floor is one.
func test_only_feet_that_rose_clear_land_on_the_same_box_again() -> void:
	for up: float in [-0.07, RideTrail.HOP - 0.02, RideTrail.HOP + 0.02]:
		var ride: Maker = _ride().go(Vector3(0, 0, -99), 20.0, DOWN)
		ride.go(Vector3(0, up, -99.3), 5.0).go(Vector3(0, 0, -99.5), 5.0).stay(0.1, Vector3.ZERO, DOWN)
		var trail: RideTrail = ride.trail()
		var count := 2 if up > RideTrail.HOP else 1
		assert_eq(trail.landings.size(), count, "%.2f m up" % up)
		assert_eq(trail.footings, trail.landings, "%.2f m up" % up)


## The height is under everything that throws a rider up, and over what an edge lets them sink.
func test_a_hop_lies_between_a_sink_and_a_jump() -> void:
	var kick := WallrunLogic.WALL_JUMP_VY ** 2 / (2.0 * SourceMove.GRAVITY)
	assert_lt(RideTrail.HOP, minf(kick, CourseLaw.JUMP_APEX) * 0.6)
	assert_gt(RideTrail.HOP, RidePlace.TOP * 2.0)


## A row on the floor that no box explains says nothing about where they stand.
func test_a_row_on_an_unknown_floor_is_no_new_landing() -> void:
	var ride: Maker = _ride().go(Vector3(0, 0, -99), 20.0, DOWN)
	ride.go(Vector3(0, -0.4, -99.1), 20.0, DOWN).go(Vector3(0, 0, -99.4), 20.0, DOWN)
	var trail: RideTrail = ride.trail()
	assert_eq(trail.landings.size(), 1)
	assert_eq(trail.footings.size(), 1)
	assert_eq(trail.box_before(trail.table.size - 1), "Floor_0")


## The course sees a fall a tick after the row that shows it, and holds the rider there: an older
## file, without `held`, has that place twice, and the second one is the fall's.
func test_a_fall_is_dated_the_same_without_held() -> void:
	var rows: Array[int] = []
	for ride: Maker in [_ride(), _ride().with_new_columns()]:
		ride.go(Vector3(0, -6.2, -130), 20.0).fall_to(Vector3(0, 1, -100))
		rows.append(ride.trail().resets[0]["row"])
	assert_eq(rows[0], rows[1])
