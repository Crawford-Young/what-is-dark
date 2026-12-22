extends GutTest
## `just audit [course]` argument handling and its course registry. The CLI itself is a
## SceneTree script; its decisions live in static functions so they can be pinned here.

const AuditCli := preload("res://scripts/dev/audit_cli.gd")


func _resolve(args: Array) -> Dictionary:
	return AuditCli.resolve_course(PackedStringArray(args), AuditCli.courses())


func test_no_argument_audits_the_slice() -> void:
	assert_eq(_resolve([]), {"course": "slice", "error": ""})


func test_a_registered_name_is_audited() -> void:
	assert_eq(_resolve(["kitchen"]), {"course": "kitchen", "error": ""})


func test_an_unknown_name_is_refused_with_the_known_list() -> void:
	var result := _resolve(["nonsense"])
	assert_eq(result["course"], "")
	assert_string_contains(str(result["error"]), "unknown course \"nonsense\"")
	assert_string_contains(str(result["error"]), "slice")
	assert_string_contains(str(result["error"]), "kitchen")


func test_more_than_one_argument_is_refused() -> void:
	var result := _resolve(["slice", "kitchen"])
	assert_eq(result["course"], "")
	assert_string_contains(str(result["error"]), "one course name, got 2 args")


func test_every_registered_spec_validates_and_points_at_real_files() -> void:
	var registry := AuditCli.courses()
	for course_name in registry:
		var spec: CourseSpec = (registry[course_name] as Callable).call()
		assert_eq(spec.validate(), [] as Array[String], course_name)
		assert_true(ResourceLoader.exists(spec.scene_path), spec.scene_path)
		assert_true(FileAccess.file_exists(spec.declarations_path), spec.declarations_path)


## A harness change is checked by `cmp` of the slice's audit output against the base commit's, so
## a one-leg pass line carries no leg field; a multi-leg course names the leg each pass read, so a
## sample count drifting in one leg is visible on its own line.
func test_a_one_leg_pass_line_carries_no_leg_field() -> void:
	var survey := {"method": "box", "loop": 0, "leg": 0, "sample_count": 467}
	assert_eq(AuditCli.pass_line(survey, 1), "pass method=box loop=0 samples=467")


func test_a_multi_leg_pass_line_names_its_leg() -> void:
	var survey := {"method": "ray", "loop": 3, "leg": 2, "sample_count": 815}
	assert_eq(AuditCli.pass_line(survey, 5), "pass method=ray loop=3 leg=2 samples=815")


## The casts beside each landing print on their own line, so `samples` compares with older runs.
func test_the_width_line_carries_the_casts_beside_the_landings() -> void:
	var survey := {"method": "ray", "loop": 3, "leg": 2, "sample_count": 815, "width_casts": 42}
	assert_eq(AuditCli.width_line(survey, 5), "width method=ray loop=3 leg=2 casts=42")
	assert_eq(AuditCli.width_line(survey, 1), "width method=ray loop=3 casts=42")
