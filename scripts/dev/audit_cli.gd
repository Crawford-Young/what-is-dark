extends SceneTree
## just audit [course] — walks a course against its declared intent at every loop 0..plateau,
## every leg of its route, both survey methods. Prints a sample count per pass, then findings, then a verdict.
## Exit 0 when the finding set equals the course's `CourseSpec.baseline`, 1 when it does not,
## 2 when the audit cannot run (unknown course, invalid spec, failed setup).

const DEFAULT_COURSE := "slice"


## Course name -> its spec, resolved lazily so one course's missing data never blocks another's
## audit.
static func courses() -> Dictionary:
	return {
		"slice": func() -> CourseSpec: return Slice.spec(),
		"kitchen": func() -> CourseSpec: return Kitchen.spec(),
	}


## `{course, error}` from the user args: the registered course to audit (`error` empty), or why
## the arguments name none (`course` empty).
static func resolve_course(args: PackedStringArray, registry: Dictionary) -> Dictionary:
	var known := ", ".join(PackedStringArray(registry.keys()))
	if args.size() > 1:
		return {
			"course": "",
			"error": "usage: just audit [course] — one course name, got %d args (known: %s)" % [
				args.size(), known
			],
		}
	var course_name: String = args[0] if args.size() == 1 else DEFAULT_COURSE
	if not registry.has(course_name):
		return {"course": "", "error": "unknown course \"%s\" — known: %s" % [course_name, known]}
	return {"course": course_name, "error": ""}


## One pass's sample-count line. A one-leg course prints the pre-#26 format byte for byte; a
## multi-leg course names the leg each pass read.
static func pass_line(survey: Dictionary, leg_count: int) -> String:
	if leg_count > 1:
		return "pass method=%s loop=%d leg=%d samples=%d" % [
			survey["method"], int(survey["loop"]), int(survey["leg"]), int(survey["sample_count"])
		]
	return "pass method=%s loop=%d samples=%d" % [
		survey["method"], int(survey["loop"]), int(survey["sample_count"])
	]


## The ray pass's casts beside the landings, apart from `samples` (see `CourseAudit._width_casts`).
static func width_line(survey: Dictionary, leg_count: int) -> String:
	var leg := " leg=%d" % int(survey["leg"]) if leg_count > 1 else ""
	return "width method=%s loop=%d%s casts=%d" % [
		survey["method"], int(survey["loop"]), leg, int(survey["width_casts"])
	]


func _initialize() -> void:
	var registry := courses()
	var resolved := resolve_course(OS.get_cmdline_user_args(), registry)
	if not str(resolved["error"]).is_empty():
		printerr(resolved["error"])
		quit(2)
		return
	var course_name: String = resolved["course"]
	var spec: CourseSpec = (registry[course_name] as Callable).call()
	var spec_errors := spec.validate()
	if not spec_errors.is_empty():
		for e in spec_errors:
			printerr("SPEC FAILURE (%s): %s" % [course_name, e])
		quit(2)
		return
	root.call_deferred("add_child", (load(spec.scene_path) as PackedScene).instantiate())
	_run.call_deferred(spec)


## `spec` is the registry spec validated above — the ONE source for the scene and the gate.
func _run(spec: CourseSpec) -> void:
	await process_frame  # _ready has now run on the course and its children
	var course := root.get_child(root.get_child_count() - 1) as Course
	var audit := CourseAudit.new(course)
	var setup_errors := audit.assert_setup()
	if not setup_errors.is_empty():
		for e in setup_errors:
			print("SETUP FAILURE: %s" % e)
		quit(2)
		return
	var declarations := audit.declarations()
	var leg_count := audit.legs().size()
	var surveys: Array[Dictionary] = []
	var findings: Array[Dictionary] = []
	# Every leg of the route (#26), each in its own −z frame, both methods per leg; each method's
	# legs are swept together so a precision chain is walked across the corners.
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		var boxes: Array[Dictionary] = []
		var rays: Array[Dictionary] = []
		for leg in leg_count:
			boxes.append(audit.survey_boxes(loop, leg))
			rays.append(await audit.survey_rays(loop, leg))
			print(pass_line(boxes[leg], leg_count))
			print(pass_line(rays[leg], leg_count))
			print(width_line(rays[leg], leg_count))
		surveys.append_array(boxes)
		surveys.append_array(rays)
		findings.append_array(CourseSweep.sweep_legs(boxes, declarations))
		findings.append_array(CourseSweep.sweep_legs(rays, declarations))
		for leg in leg_count:
			findings.append_array(audit.disagreements(boxes[leg], rays[leg]))
	findings.append_array(CourseSweep.unsurveyed(surveys, declarations))
	# Key-set construction duplicated VERBATIM in test_course_audit.gd's baseline gate on
	# purpose — the GUT copy is CI's independent pin of this CLI; do not DRY them together.
	var keys: Array[String] = []
	for f in findings:
		print("%s %s %s — %s" % [f["severity"], f["law"], f["subject"], f["detail"]])
		var key := "%s:%s" % [f["law"], f["subject"]]
		if not keys.has(key):
			keys.append(key)
	keys.sort()
	var baseline: Array[String] = spec.baseline.duplicate()
	baseline.sort()
	print("findings=%d unique=%d baseline=%d" % [findings.size(), keys.size(), baseline.size()])
	quit(0 if keys == baseline else 1)
