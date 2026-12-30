extends GutTest
## The rides list's data (issue #26): which rides, in which order, and that each one opens.

const ORDER: Array[String] = [
	"first-course-blocks", "kitchen", "kitchen-dressed", "gate-lab", "surf-lab", "obstacle-lab", "pursuit-lab",
	"first-course",
]


func test_the_rides_come_in_the_agreed_order() -> void:
	var ids: Array[String] = []
	for entry in RideEntries.all():
		ids.append(entry["id"])
	assert_eq(ids, ORDER)


func test_every_ride_names_its_own_scene_and_that_scene_exists() -> void:
	var seen := {}
	for entry in RideEntries.all():
		var scene: String = entry["scene"]
		assert_true(ResourceLoader.exists(scene, "PackedScene"), "%s exists" % scene)
		assert_false(seen.has(scene), "%s is listed once" % scene)
		seen[scene] = true


func test_every_ride_says_what_to_judge_and_which_keys_it_has() -> void:
	for entry in RideEntries.all():
		for field in ["title", "judge", "keys"]:
			assert_false(str(entry[field]).strip_edges().is_empty(), "%s: %s" % [entry["id"], field])


## An id is part of a file name on Windows.
func test_an_id_is_safe_in_a_file_name() -> void:
	for entry in RideEntries.all():
		assert_eq(str(entry["id"]).validate_filename(), entry["id"])
		assert_false(" " in str(entry["id"]))


func test_the_plain_text_lists_every_ride_and_every_common_key() -> void:
	var text := RideEntries.read_me()
	for entry in RideEntries.all():
		for field in ["title", "judge", "keys"]:
			assert_string_contains(text, entry[field])
	for line in RideEntries.COMMON_KEYS:
		assert_string_contains(text, line[0])
		assert_string_contains(text, line[1])
	assert_string_contains(text, "app_userdata\\What Is Dark\\rides")
