extends GutTest
## Declaration schema tests. The point of this module is that an UNDECLARED span is itself a
## finding: every gap in the course must name the verb it expects, so the sweep has something
## to check the geometry against. Bookkeeping drift (#32) is what happens when it does not.


func _joined(errors: Array) -> String:
	return "\n".join(errors)


func test_declaration_enum_is_the_seven_verbs_plus_the_junction() -> void:
	assert_eq(CourseDecl.DECLARATIONS.size(), 8)
	for decl_name in [
		"bare_run", "carried_speed", "wall_ride", "chasm", "surf_transfer", "gate_deploy",
		"barrier", "junction",
	]:
		assert_true(CourseDecl.DECLARATIONS.has(decl_name), "missing declaration: %s" % decl_name)


func test_role_enum_is_the_eleven_roles() -> void:
	assert_eq(CourseDecl.ROLES.size(), 11)
	for role_name in [
		"floor",
		"kicker",
		"surf_ramp",
		"ride_wall",
		"marker_floor",
		"feed_platform",
		"prop",
		"door",
		"gate_path",
		"ceiling",
		"obstacle"
	]:
		assert_true(CourseDecl.ROLES.has(role_name), "missing role: %s" % role_name)


func test_every_declaration_has_a_required_keys_entry() -> void:
	for decl_name in CourseDecl.DECLARATIONS:
		assert_true(
			CourseDecl.REQUIRED_KEYS.has(decl_name),
			"%s is declarable but REQUIRED_KEYS never mentions it" % decl_name
		)


func test_a_span_with_no_decl_key_is_undeclared() -> void:
	var errors := CourseDecl.validate_span("D2StripA_gap", {"length": 8.3})
	assert_eq(errors.size(), 1)
	assert_true(_joined(errors).contains("undeclared"), _joined(errors))
	assert_true(_joined(errors).contains("D2StripA_gap"), "an error must name its own span")


func test_an_unknown_declaration_names_itself() -> void:
	var errors := CourseDecl.validate_span("s1", {"decl": "rocket_jump"})
	assert_eq(errors.size(), 1)
	assert_true(_joined(errors).contains("rocket_jump"), _joined(errors))


func test_bare_run_requires_nothing_beyond_the_declaration() -> void:
	assert_eq(CourseDecl.validate_span("s1", {"decl": "bare_run"}).size(), 0)


func test_carried_speed_needs_both_the_speed_and_its_source() -> void:
	var errors := CourseDecl.validate_span("s1", {"decl": "carried_speed"})
	assert_eq(errors.size(), 2, _joined(errors))
	assert_true(_joined(errors).contains("entry_speed"), _joined(errors))
	assert_true(
		_joined(errors).contains("source"),
		"a carried span without a source is a self-certified number — cold review Critical 5"
	)


func test_a_complete_carried_speed_declaration_is_clean() -> void:
	var errors := CourseDecl.validate_span(
		"s1", {"decl": "carried_speed", "entry_speed": 12.6, "source": "ground"}
	)
	assert_eq(errors.size(), 0, _joined(errors))


func test_wall_ride_needs_three_keys() -> void:
	var errors := CourseDecl.validate_span("s1", {"decl": "wall_ride"})
	assert_eq(errors.size(), 3, _joined(errors))
	for key in ["wall", "entry_height", "along_speed"]:
		assert_true(_joined(errors).contains(key), "no error for missing %s" % key)


## `validate_span` checks key presence only, so a chain array is schema-legal as-is — the
## sweep's normalizer owns the shape (empty / non-String elements). Pinned so a future
## schema tightening cannot silently outlaw chains.
func test_a_wall_ride_declaring_a_wall_chain_array_is_schema_legal() -> void:
	var errors := CourseDecl.validate_span(
		"s1",
		{
			"decl": "wall_ride", "wall": ["Sh2RideL", "Sh2RideR"], "entry_height": 2.5,
			"along_speed": 11.0
		}
	)
	assert_eq(errors.size(), 0, _joined(errors))


func test_chasm_needs_its_per_loop_growth() -> void:
	var errors := CourseDecl.validate_span("s1", {"decl": "chasm"})
	assert_eq(errors.size(), 1, _joined(errors))
	assert_true(_joined(errors).contains("per_loop"), _joined(errors))


func test_surf_transfer_needs_four_keys() -> void:
	var errors := CourseDecl.validate_span("s1", {"decl": "surf_transfer"})
	assert_eq(errors.size(), 4, _joined(errors))
	for key in ["entry_speed", "drop", "kicker", "factor"]:
		assert_true(_joined(errors).contains(key), "no error for missing %s" % key)


func test_a_kicker_terminated_transfer_needs_no_measured_horizontal() -> void:
	var errors := CourseDecl.validate_span(
		"s1",
		{"decl": "surf_transfer", "entry_speed": 11.0, "drop": 3.0, "kicker": true, "factor": 0.9}
	)
	assert_eq(errors.size(), 0, _joined(errors))


func test_a_transfer_without_a_kicker_must_declare_its_measured_horizontal() -> void:
	var errors := CourseDecl.validate_span(
		"s1",
		{"decl": "surf_transfer", "entry_speed": 11.0, "drop": 3.0, "kicker": false, "factor": 0.9}
	)
	assert_eq(errors.size(), 1, _joined(errors))
	assert_true(
		_joined(errors).contains("exit_h_speed"),
		"only a kicker restores the flat arc (issue #12) — any other exit is a measurement"
	)


func test_a_measured_non_kicker_transfer_is_clean() -> void:
	var errors := CourseDecl.validate_span(
		"s1",
		{
			"decl": "surf_transfer",
			"entry_speed": 11.0,
			"drop": 3.0,
			"kicker": false,
			"factor": 0.9,
			"exit_h_speed": 12.0
		}
	)
	assert_eq(errors.size(), 0, _joined(errors))


## The sweep needs to recognise this one demand apart from the rest, because its severity
## differs: a missing measurement is a WARN there and a schema error here.
func test_the_measured_exit_demand_is_separately_recognisable() -> void:
	var bare := {"decl": "surf_transfer", "entry_speed": 11.0, "drop": 3.0, "factor": 0.9}
	assert_false(CourseDecl.measured_exit_missing(bare), "no kicker key means no claim yet")
	var declared: Dictionary = bare.duplicate()
	declared["kicker"] = false
	assert_true(CourseDecl.measured_exit_missing(declared))
	declared[CourseDecl.MEASURED_EXIT_KEY] = 12.0
	assert_false(CourseDecl.measured_exit_missing(declared))
	assert_false(
		CourseDecl.measured_exit_missing({"decl": "bare_run", "kicker": false}),
		"the demand belongs to surf_transfer alone"
	)


func test_gate_deploy_is_reserved_and_asks_for_its_sightline() -> void:
	var errors := CourseDecl.validate_span("s1", {"decl": "gate_deploy"})
	assert_eq(errors.size(), 1, _joined(errors))
	assert_true(_joined(errors).contains("sightline_m"), _joined(errors))


func test_a_surface_with_no_role_is_an_error() -> void:
	var errors := CourseDecl.validate_surface("D2StripA", {"erodable": true})
	assert_eq(errors.size(), 1, _joined(errors))
	assert_true(_joined(errors).contains("role"), _joined(errors))
	assert_true(_joined(errors).contains("D2StripA"), "an error must name its own surface")


func test_an_unknown_role_is_an_error() -> void:
	var errors := CourseDecl.validate_surface("X", {"role": "trampoline"})
	assert_eq(errors.size(), 1, _joined(errors))
	assert_true(_joined(errors).contains("trampoline"), _joined(errors))


func test_a_plain_floor_surface_is_clean() -> void:
	assert_eq(CourseDecl.validate_surface("Sh1FloorA", {"role": "floor"}).size(), 0)


## Declarative at 4.0 like `door` — 4.1's lowering-ceiling verbs are why it is a role and not
## a collector heuristic (issue #13 tail).
func test_a_ceiling_surface_is_a_legal_role() -> void:
	assert_eq(CourseDecl.validate_surface("D1CeilA", {"role": "ceiling"}).size(), 0)


## Defined at 4.1a (wave spec §5), consumed by 4.1b's obstacle-lines law via the lab fixture
## manifests. Adding a role must not loosen the legality check (w0 #12).
func test_an_obstacle_surface_is_a_legal_role() -> void:
	assert_eq(CourseDecl.validate_surface("ObsArchA", {"role": "obstacle"}).size(), 0)
	var errors := CourseDecl.validate_surface("ObsArchA", {"role": "obstacles"})
	assert_eq(errors.size(), 1, _joined(errors))
	assert_true(_joined(errors).contains("obstacles"), _joined(errors))


func test_erodable_is_legal_for_floor_only() -> void:
	assert_true(CourseDecl.erodable_legal_for_role("floor"))
	for role_name in CourseDecl.ROLES:
		if role_name == "floor":
			continue
		assert_false(
			CourseDecl.erodable_legal_for_role(role_name),
			"%s must never erode — only a plain floor may" % role_name
		)


func test_marker_floor_is_excluded_from_erosion_deliberately() -> void:
	assert_false(
		CourseDecl.erodable_legal_for_role("marker_floor"),
		"a shrinking respawn floor is the softlock class — issue #12 and 3b probe P3"
	)


func test_erodable_on_a_non_floor_role_is_an_error() -> void:
	var errors := CourseDecl.validate_surface("D2Kicker", {"role": "kicker", "erodable": true})
	assert_eq(errors.size(), 1, _joined(errors))
	assert_true(_joined(errors).contains("erodable"), _joined(errors))


func test_erodable_on_a_floor_is_clean() -> void:
	var errors := CourseDecl.validate_surface("D2StripA", {"role": "floor", "erodable": true})
	assert_eq(errors.size(), 0, _joined(errors))


func test_perforation_and_width_shrink_cannot_stack() -> void:
	var errors := CourseDecl.validate_surface(
		"Sh4FloorB", {"role": "floor", "perforated": true, "width_shrink": true}
	)
	assert_eq(errors.size(), 1, _joined(errors))
	assert_true(_joined(errors).contains("perforated"), _joined(errors))


func test_either_erosion_mode_alone_is_clean() -> void:
	assert_eq(
		CourseDecl.validate_surface("a", {"role": "floor", "perforated": true}).size(),
		0
	)
	assert_eq(
		CourseDecl.validate_surface("b", {"role": "floor", "width_shrink": true}).size(),
		0
	)


# --- junctions (#26 leg frames) ------------------------------------------------------------


## A corner of the route is keyed by the ONE surface it turns on — no `>` — so it can never
## collide with a span id, and an undeclared corner is a finding exactly like an undeclared span.
func test_an_undeclared_corner_is_an_error_naming_itself() -> void:
	var errors := CourseDecl.validate_junction("WorktopL1_0", {})
	assert_eq(errors.size(), 1)
	assert_string_contains(_joined(errors), "WorktopL1_0")
	assert_string_contains(_joined(errors), "undeclared corner")


func test_a_corner_declared_as_a_junction_is_clean() -> void:
	assert_eq(CourseDecl.validate_junction("WorktopL1_0", {"decl": "junction"}), [] as Array[String])


func test_a_corner_declared_as_any_other_verb_is_an_error() -> void:
	var errors := CourseDecl.validate_junction("WorktopL1_0", {"decl": "bare_run"})
	assert_eq(errors.size(), 1)
	assert_string_contains(_joined(errors), "\"bare_run\"")


## The converse: a junction names a corner surface, so a SPAN declared as one is mis-keyed.
func test_a_span_declared_as_a_junction_is_an_error() -> void:
	var errors := CourseDecl.validate_span("A>B", {"decl": "junction"})
	assert_eq(errors.size(), 1)
	assert_string_contains(_joined(errors), "A>B")
	assert_string_contains(_joined(errors), "corner")


# --- the wall-aspect test (#26) --------------------------------------------------------------


## The un-roled shell ribs are why the aspect test exists: a box taller than its footprint reads
## as wall, so it is never a floor and always shell.
func test_an_unroled_box_taller_than_its_footprint_is_wall_like() -> void:
	assert_true(CourseDecl.wall_like(Vector3(1.2, 16.0, 18.0), ""))
	assert_true(CourseDecl.wall_like(Vector3(2.0, 2.0, 9.0), ""), "the boundary is inclusive")
	assert_false(CourseDecl.wall_like(Vector3(4.0, 1.0, 12.0), ""))


## At 100× a counter block is a 90 m-tall slab and an eroded strip goes thinner than it is
## thick; a floor-type role says what it is, so the aspect never overrules it.
func test_a_floor_type_role_stays_a_floor_whatever_its_aspect() -> void:
	for role in ["floor", "marker_floor", "feed_platform", "kicker"]:
		assert_false(CourseDecl.wall_like(Vector3(60.0, 90.0, 40.0), role), role)
		assert_true(CourseDecl.FLOOR_ROLES.has(role), role)


func test_a_non_floor_role_still_answers_to_the_aspect() -> void:
	for role in ["ride_wall", "prop", "door", "ceiling", "surf_ramp", "gate_path"]:
		assert_true(CourseDecl.wall_like(Vector3(1.0, 9.0, 9.0), role), role)
		assert_false(CourseDecl.FLOOR_ROLES.has(role), role)
