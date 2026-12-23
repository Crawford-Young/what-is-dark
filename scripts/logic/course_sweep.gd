class_name CourseSweep
extends RefCounted
## Survey plus declarations in, findings out. Pure: no nodes, no scene tree, no I/O — the
## collector (`scripts/dev/course_audit.gd`) does the looking and hands the numbers here.
##
## Severity policy: FAIL means a law was broken. WARN means a human has to rule on it — the
## compound gap-and-width case, a chain sitting at its cap, an exit nobody has measured, a
## chain-walk gap at level kick reach (the walk cannot see below-launch contact assists), a
## ramp angle outside the measured surf band. The harness's job on those is to make the class
## visible, not to overturn a ruling already made.

const SEV_FAIL := "FAIL"
const SEV_WARN := "WARN"

## The declared source that means "the player arrives on foot".
const GROUND_SOURCE := "ground"
## The verb of a gap built NOT to be crossed: its own reach law, no landing, no chain link.
const BARRIER_VERB := "barrier"

## Order is the reading order of the report: what the pass saw, then what the surfaces claim,
## then the spans in course order and the corners joining the legs, then the standalone
## families. T4b inserts floors before the shell runs.
static func sweep(survey: Dictionary, declarations: Dictionary) -> Array[Dictionary]:
	return _sweep(survey, declarations, true)


## One method's surveys of every leg of a route (#26), in leg order. Each leg is swept in its own
## frame, but ruling #7 does not stop at a corner, so the precision chain is walked ONCE over the
## union of every leg's spans (by id — a span seen from two legs is one jump), ordered by course
## offset: each survey's `offset_origin` is the offset at its frame z 0, so a lip at frame z sits
## at `offset_origin − z` along the line. One leg is `sweep()` exactly, report order included.
static func sweep_legs(surveys: Array, declarations: Dictionary) -> Array[Dictionary]:
	if surveys.size() == 1:
		return sweep(surveys[0] as Dictionary, declarations)
	var findings: Array[Dictionary] = []
	var edges: Array[Dictionary] = []
	var seen := {}
	for row in surveys:
		var survey: Dictionary = row
		findings.append_array(_sweep(survey, declarations, false))
		var origin := float(survey.get("offset_origin", 0.0))
		for edge_row in _chain_edges(survey, declarations):
			var edge: Dictionary = edge_row
			if seen.has(edge["id"]):
				continue
			seen[edge["id"]] = true
			# Minus the offset, so the walk's descending order is course order on every leg.
			edge["key"] = float(edge["key"]) - origin
			edges.append(edge)
	if not surveys.is_empty():
		findings.append_array(_walk_chains(surveys[0] as Dictionary, edges))
	return findings


static func _sweep(
	survey: Dictionary, declarations: Dictionary, chains: bool
) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	findings.append_array(_sweep_samples(survey))
	findings.append_array(_sweep_surfaces(survey))
	findings.append_array(_sweep_spans(survey, declarations))
	findings.append_array(_sweep_junctions(survey, declarations))
	if chains:
		findings.append_array(_walk_chains(survey, _chain_edges(survey, declarations)))
	findings.append_array(_sweep_ramps(survey))
	findings.append_array(_sweep_chasms(survey))
	findings.append_array(_sweep_markers(survey))
	findings.append_array(_sweep_floors(survey))
	findings.append_array(_sweep_shell(survey))
	return findings


## Two independent reads of the same course must agree, or neither is evidence. Compared at
## `METHOD_TOLERANCE`, never at `EPS`: a continuous box read and a 0.05 m ray grid cannot agree
## to a millimetre, and demanding that would make every span in the course a disagreement.
static func disagreements(box_survey: Dictionary, ray_survey: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var box := _rows_by_key(box_survey, "spans", "id")
	var ray := _rows_by_key(ray_survey, "spans", "id")

	var ids: Array[String] = []
	for id in box:
		ids.append(str(id))
	for id in ray:
		if not ids.has(str(id)):
			ids.append(str(id))

	for id in ids:
		if not box.has(id):
			findings.append(
				_disagreement(box_survey, id, "the rays found a span the box read never saw")
			)
			continue
		if not ray.has(id):
			findings.append(
				_disagreement(box_survey, id, "the box read found a span the rays never saw")
			)
			continue

		var box_row: Dictionary = box[id]
		var ray_row: Dictionary = ray[id]
		# One finding per span — the first disagreeing field is enough to distrust the pair.
		for field in ["span", "landing_width"]:
			var b := float(box_row.get(field, 0.0))
			var r := float(ray_row.get(field, 0.0))
			if absf(b - r) > CourseLaw.METHOD_TOLERANCE:
				findings.append(
					_disagreement(
						box_survey,
						id,
						(
							"%s: box %.3f m vs ray %.3f m, %.3f m apart, past the %.2f m tolerance"
							% [field, b, r, absf(b - r), CourseLaw.METHOD_TOLERANCE]
						)
					)
				)
				break

	return findings


## Declarations no pass ever surveyed (#30), the mirror of an undeclared span: no law ever ran on
## such a span, so the manifest claims a coverage that does not exist. `surveys` is EVERY pass of
## the audit — all loops, legs and methods — because a span may open only under erosion, and
## belongs to one leg. No verb is exempt: the audit never clicks a gate, so a deploy gap is open
## when it is surveyed. Only the id is read, so a malformed entry is reported like any other and
## can't stop the check.
static func unsurveyed(surveys: Array, declarations: Dictionary) -> Array[Dictionary]:
	var seen := {}
	for survey in surveys:
		for family in ["spans", "chasms", "junctions"]:
			for row in survey.get(family, []) as Array:
				seen[str(row["id"])] = true
	var findings: Array[Dictionary] = []
	for id in declarations:
		if seen.has(str(id)):
			continue
		findings.append({
			"law": "span_unsurveyed", "subject": str(id), "loop": ErosionLogic.PLATEAU_LOOP,
			"severity": SEV_FAIL,
			"detail": 'declared span "%s" was never surveyed, by any pass at any loop' % id
		})
	return findings


# --- families -------------------------------------------------------------------------------


static func _sweep_samples(survey: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	if int(survey.get("sample_count", 0)) <= 0:
		findings.append(
			_finding(
				survey,
				"sample_count",
				str(survey.get("method", "?")),
				"the pass sampled nothing — no number from this run is evidence"
			)
		)
	return findings


static func _sweep_surfaces(survey: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	for row in _rows(survey, "surfaces"):
		var surface: Dictionary = row
		var surface_name := str(surface.get("name", "<unnamed>"))
		for error in CourseDecl.validate_surface(surface_name, surface):
			findings.append(_finding(survey, "surface_declaration", surface_name, error))

		# Section 4.0.3's second obligation, and issue #19's finding: "does this shrink target
		# carry anything?" is a scene-tree query, not something a review can be trusted to see.
		if bool(surface.get("erodable", false)):
			var supports := _rows(surface, "supports")
			if not supports.is_empty():
				findings.append(
					_finding(
						survey,
						"shrink_target_carries",
						surface_name,
						(
							"shrinks while carrying %s — the load has nowhere to go"
							% ", ".join(supports)
						)
					)
				)
	return findings


static func _sweep_spans(survey: Dictionary, declarations: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var roles := _roles_by_surface(survey)
	var walls := _rows_by_key(survey, "walls", "name")
	var capsule := float(survey.get("capsule_diameter", 0.0))

	for row in _rows(survey, "spans"):
		var span_row: Dictionary = row
		var id := str(span_row.get("id", "<unnamed>"))
		var length := float(span_row.get("span", 0.0))
		var drop := float(span_row.get("drop", 0.0))

		var decl: Dictionary = declarations.get(id, {})
		var errors := CourseDecl.validate_span(id, decl)
		var unmeasured := CourseDecl.measured_exit_missing(decl)
		for error in errors:
			if unmeasured and error.contains(CourseDecl.MEASURED_EXIT_KEY):
				findings.append(
					_finding(
						survey,
						"surf_exit_unmeasured",
						id,
						(
							"non-kicker ramp exit with no measured %s — the transfer span goes "
							+ "unchecked until someone rides it"
						) % CourseDecl.MEASURED_EXIT_KEY,
						SEV_WARN
					)
				)
			else:
				findings.append(_finding(survey, "declaration", id, error))

		# A verb law can only be applied to a verb that was legally declared.
		if errors.is_empty():
			findings.append_array(_sweep_verb(survey, id, span_row, decl, walls, declarations))

		# A barrier is not a landing — nobody arrives across it — so the width laws do not apply.
		if str(decl.get("decl", "")) != BARRIER_VERB:
			findings.append_array(_sweep_width(survey, id, span_row, capsule))

		# Span ids are `<near>><far>`, so the launch surface's role is readable without a new
		# declaration key: off a kicker, issue #16's measured level reach is the budget —
		# but ONLY for a bare_run declaration, the case the reach was measured for (issue
		# #17). A surf/carried span off a kicker is governed by its own declared arithmetic.
		if str(decl.get("decl", "")) == "bare_run" and str(roles.get(_near_of(id), "")) == "kicker":
			if not CourseLaw.level_kick_span_ok(length, drop):
				findings.append(
					_finding(
						survey,
						"wall_cross_reach",
						id,
						(
							"%.2f m level kick span past the measured %.5f m level kick reach"
							% [length, CourseLaw.LEVEL_KICK_REACH]
						)
					)
				)

	return findings


## A turn of the route (#26 leg frames) carries a declaration exactly as a span does: the corner
## is keyed by the surface it turns on, so an undeclared corner is a FAIL naming that surface.
static func _sweep_junctions(survey: Dictionary, declarations: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	for row in _rows(survey, "junctions"):
		var id := str((row as Dictionary).get("id", "<unnamed>"))
		for error in CourseDecl.validate_junction(id, declarations.get(id, {}) as Dictionary):
			findings.append(_finding(survey, "junction", id, error))
	return findings


## Ruling #7's chain, counted along the successor GRAPH: consecutive means you land the far
## surface and its own span is the next jump — row-order counting glued parallel lanes and
## fan-outs into phantom runs, which made the at-cap law unreachable on any multi-lane course
## (wave issue #23, forced by the #34 gate row). What counts and what breaks comes verbatim
## from the phase-3b adjudications: a marker is relief (#27); the chain stops "before the
## wall-ride verb takes over", uncounted (#28); a surf transfer's ramp contact is relief but
## its kicker jump seeds a fresh chain; and a chasm's must-jump counts in every lane (#27 and
## #28 both count it) — those seams are dissolved from the span graph by the same-floor
## filter, so they re-enter here from the lane holes aligned with a chasm seam. Staggered
## holes stay out: a sidestep is not commitment.
##
## The edges come from one survey (`_chain_edges`, keyed by lip z in that survey's frame); the
## walk (`_walk_chains`) may run over one leg's edges or, re-keyed by course offset, every leg's.
static func _chain_edges(survey: Dictionary, declarations: Dictionary) -> Array[Dictionary]:
	var edges: Array[Dictionary] = []
	for row in _rows(survey, "spans"):
		var span_row: Dictionary = row
		var id := str(span_row.get("id", "<unnamed>"))
		var verb := str((declarations.get(id, {}) as Dictionary).get("decl", ""))
		# A barrier is never jumped, so it is no edge of the chain graph: the run ends before it.
		if verb == BARRIER_VERB:
			continue
		edges.append({
			"id": id,
			"key": float(span_row.get("z_from", 0.0)),
			"void": bool(span_row.get("void_punished", false)),
			"break": bool(span_row.get("marker_break_before", false)),
			"verb": verb,
		})
	var seams := _chasm_ranges(survey)
	for row in _rows(survey, "floors"):
		for lane_row in _rows(row as Dictionary, "lanes"):
			var lane: Dictionary = lane_row
			for hole_row in _rows(lane, "holes"):
				var hole: Dictionary = hole_row
				var from := minf(float(hole.get("from", 0.0)), float(hole.get("to", 0.0)))
				var to := maxf(float(hole.get("from", 0.0)), float(hole.get("to", 0.0)))
				if not _overlaps_any(seams, from, to):
					continue
				edges.append({
					"id": (
						"%s>%s"
						% [str(hole.get("near_tile", "?")), str(hole.get("far_tile", "?"))]
					),
					"key": to,
					"void": true,
					"break": false,
					"verb": "",
				})
	return edges


static func _walk_chains(survey: Dictionary, edges: Array[Dictionary]) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	# DP order: lip z descending, so every fan-in lands before its surface's own outgoing
	# edge. Ties keep insertion order — unit surveys carry no z and rely on row order.
	for i in edges.size():
		edges[i]["idx"] = i
	edges.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if float(a["key"]) != float(b["key"]):
			return float(a["key"]) > float(b["key"])
		return int(a["idx"]) < int(b["idx"]))

	var runs := {}
	var handled := {}
	for edge_row in edges:
		var edge: Dictionary = edge_row
		var id := str(edge["id"])
		var near := _near_of(id)
		var chain: Array[String] = []
		if runs.has(near):
			chain.assign(runs[near] as Array)
		handled[near] = true

		if bool(edge["break"]):
			findings.append_array(_close_run(survey, chain))
			chain = []

		var verb := str(edge["verb"])
		if verb == "wall_ride":
			findings.append_array(_close_run(survey, chain))
			continue
		if verb == "surf_transfer":
			findings.append_array(_close_run(survey, chain))
			chain = []
		if not bool(edge["void"]):
			findings.append_array(_close_run(survey, chain))
			continue

		chain.append(id)
		# Fan-in keeps the LONGEST arriving chain: both branches continue through the same
		# tail, so the shorter one's total is strictly below the longest's — subsumed.
		var far := _far_of(id)
		var prior := (runs[far] as Array).size() if runs.has(far) else 0
		if chain.size() > prior:
			runs[far] = chain

	for surface in runs:
		if handled.has(surface):
			continue
		var tail: Array[String] = []
		tail.assign(runs[surface] as Array)
		findings.append_array(_close_run(survey, tail))
	return findings


static func _sweep_verb(
	survey: Dictionary,
	id: String,
	span_row: Dictionary,
	decl: Dictionary,
	walls: Dictionary,
	declarations: Dictionary
) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var length := float(span_row.get("span", 0.0))

	match str(decl.get("decl", "")):
		"bare_run":
			if not CourseLaw.span_ok_bare_run(length):
				findings.append(
					_finding(
						survey,
						"bare_run_reach",
						id,
						(
							"%.2f m on run speed alone; flat reach is %.5f m"
							% [length, CourseLaw.FLAT_REACH]
						)
					)
				)

		"carried_speed":
			var entry := float(decl.get("entry_speed", 0.0))
			if not CourseLaw.span_ok_carried(length, entry):
				findings.append(
					_finding(
						survey,
						"carried_speed",
						id,
						(
							"%.2f m needs %.3f m/s at the lip; the declaration carries %.3f"
							% [length, CourseLaw.required_entry_speed(length), entry]
						)
					)
				)
			findings.append_array(_sweep_carried_source(survey, id, entry, decl, declarations))

		"wall_ride":
			findings.append_array(_sweep_ride(survey, id, span_row, decl, walls))

		"surf_transfer":
			findings.append_array(_sweep_transfer(survey, id, length, decl))

		BARRIER_VERB:
			var drop := float(span_row["barrier_drop"])
			var body := float(survey["capsule_diameter"])
			if not CourseLaw.barrier_holds(length, drop, body):
				findings.append(
					_finding(
						survey,
						"barrier_reach",
						id,
						(
							(
								"%.2f m barrier over a %.2f m drop takes %.2f m/s, "
								+ "held to the landing, and a run-up builds %.2f m/s "
								+ "by then — it can be crossed"
							)
							% [
								length, drop, CourseLaw.barrier_speed(length, drop, body),
								CourseLaw.run_up_speed()
							]
						)
					)
				)

			findings.append_array(_sweep_barrier_shape(survey, id, span_row))

		"chasm", "gate_deploy":
			# A chasm's laws run over the `chasms` rows, where the per-loop growth is measured
			# rather than declared. Gate laws are deferred to wave 4.1 with the verbs.
			pass

	return findings


## Two shapes `barrier_reach` can't see (#26), each its own law so a course can pin one alone: a
## surf ramp before the barrier (a flat fail: height turned into speed has no bound here), and a
## jump that is easier than the span, off a block or on to another floor of the far edge. That one
## is judged by the barrier's own law, over its own distance and drop.
static func _sweep_barrier_shape(
	survey: Dictionary, id: String, span_row: Dictionary
) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var ramps := span_row["ramps_before"] as Array
	if not ramps.is_empty():
		findings.append(_finding(
			survey, "barrier_ramp", id,
			"surf ramp before the barrier: %s — it adds speed no law here bounds" % ", ".join(ramps)
		))

	var body := float(survey["capsule_diameter"])
	var beaten_by: Array[String] = []
	var worst := {}
	var slowest := INF
	for row in span_row["blocks_before"] as Array:
		var block: Dictionary = row
		var span := float(span_row["span"]) + float(block["setback"])
		var drop := float(span_row["barrier_drop"]) + float(block["height"])
		if CourseLaw.barrier_holds(span, drop, body):
			continue
		beaten_by.append(str(block["name"]))
		var speed := CourseLaw.barrier_speed(span, drop, body)
		if speed < slowest:
			slowest = speed
			worst = block
	if not beaten_by.is_empty():
		var far := id.get_slice(">", 1)
		var onto := str(worst["onto"])
		findings.append(_finding(
			survey, "barrier_block", id,
			"a rider can cross from %s: %s to %s is %.2f m with a %.2f m drop and takes %s%s" % [
				", ".join(beaten_by), worst["name"], onto,
				float(span_row["span"]) + float(worst["setback"]),
				float(span_row["barrier_drop"]) + float(worst["height"]),
				(
					"%.2f m/s, and a run-up builds %.2f m/s" % [slowest, CourseLaw.run_up_speed()]
					if slowest > 0.0 else "no speed at all"
				),
				"" if onto == far else "; %s is part of the same far edge as %s" % [onto, far]
			]
		))
	return findings


static func _sweep_carried_source(
	survey: Dictionary, id: String, entry: float, decl: Dictionary, declarations: Dictionary
) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var source := str(decl.get("source", ""))

	if source == GROUND_SOURCE:
		if not CourseLaw.ground_entry_speed_ok(entry):
			findings.append(
				_finding(
					survey,
					"carried_source",
					id,
					(
						"declares %.3f m/s off the ground; ground accel tops out at %.2f"
						% [entry, SourceMove.RUN_SPEED]
					)
				)
			)
		return findings

	if not declarations.has(source):
		findings.append(
			_finding(
				survey,
				"carried_source",
				id,
				'source "%s" names no declared span — the speed is self-certified' % source
			)
		)
		return findings

	var deliverable := _deliverable_speed(source, declarations)
	if deliverable + CourseLaw.EPS < entry:
		findings.append(
			_finding(
				survey,
				"carried_source",
				id,
				(
					'source "%s" delivers %.3f m/s, short of the declared %.3f'
					% [source, deliverable, entry]
				)
			)
		)
	return findings


## The `wall` value is a String (single wall — the pre-chain form, byte-identical laws) or an
## Array of Strings; the normalizer owns the shape because `CourseDecl.validate_span` checks
## key presence only. Returns empty on a malformed value so the caller FAILs before geometry.
static func _wall_chain_names(wall_value: Variant) -> Array[String]:
	var names: Array[String] = []
	if wall_value is String and str(wall_value) != "":
		names.append(str(wall_value))
		return names
	if wall_value is Array:
		for element: Variant in wall_value:
			if not (element is String):
				return [] as Array[String]
			names.append(str(element))
	return names


static func _sweep_ride(
	survey: Dictionary, id: String, span_row: Dictionary, decl: Dictionary, walls: Dictionary
) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var names := _wall_chain_names(decl.get("wall"))

	if names.is_empty():
		findings.append(
			_finding(
				survey,
				"wall_ride_wall",
				id,
				"declares no usable wall — the wall value must be a name or a list of names"
			)
		)
		return findings

	var chain: Array[Dictionary] = []
	for wall_name in names:
		if not walls.has(wall_name):
			findings.append(
				_finding(
					survey,
					"wall_ride_wall",
					id,
					'declares wall "%s", which this pass never surveyed' % wall_name
				)
			)
			continue
		chain.append(walls[wall_name])
	if not findings.is_empty():
		return findings

	# Ride order is geometric, not declarative: the course descends -z, so the chain runs
	# from the highest z_max down.
	chain.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return float(a["z_max"]) > float(b["z_max"])
	)

	var entry_height := float(decl.get("entry_height", 0.0))
	var along := float(decl.get("along_speed", 0.0))
	var z_from := float(span_row.get("z_from", 0.0))
	var z_to := float(span_row.get("z_to", 0.0))

	# The first hop is a FLOOR jump (vy 13.29) off the launch lip, so the measured flat-reach
	# budget applies and a hard FAIL is justified.
	var entry_gap := z_from - float(chain[0]["z_max"])
	if entry_gap > CourseLaw.FLAT_REACH + CourseLaw.EPS:
		findings.append(
			_finding(
				survey,
				"wall_ride_span",
				id,
				(
					'%.2f m from the lip to wall "%s"; the floor-jump budget is %.5f m'
					% [entry_gap, str(chain[0]["name"]), CourseLaw.FLAT_REACH]
				)
			)
		)

	# Inter-wall and exit hops are WALL KICKS (vy 8.63) — an unmeasured wall-contact mechanic.
	# 5.39 m is the measured LEVEL press-kick reach and contact can legitimately happen below
	# launch height, so an over-budget gap surfaces as WARN for a human ruling, never a FAIL
	# on a derived-only ceiling.
	for i in range(chain.size() - 1):
		var gap := float(chain[i]["z_min"]) - float(chain[i + 1]["z_max"])
		if gap > CourseLaw.LEVEL_KICK_REACH + CourseLaw.EPS:
			findings.append(
				_finding(
					survey,
					"wall_chain_gap",
					id,
					(
						'%.2f m between walls "%s" and "%s"; the level kick reach is %.5f m'
						% [
							gap,
							str(chain[i]["name"]),
							str(chain[i + 1]["name"]),
							CourseLaw.LEVEL_KICK_REACH,
						]
					),
					SEV_WARN
				)
			)

	var exit_gap := float(chain[chain.size() - 1]["z_min"]) - z_to
	if exit_gap > CourseLaw.LEVEL_KICK_REACH + CourseLaw.EPS:
		findings.append(
			_finding(
				survey,
				"wall_chain_gap",
				id,
				(
					'%.2f m exit gap off wall "%s" to the landing; the level kick reach is %.5f m'
					% [exit_gap, str(chain[chain.size() - 1]["name"]), CourseLaw.LEVEL_KICK_REACH]
				),
				SEV_WARN
			)
		)

	# The DECLARED entry_height budgets EVERY wall in the chain — conservative premise: a
	# mid-chain kick re-entry never enters higher than the initial entry (kick vy 8.63 <
	# jump vy 13.29, and the chain descends under sink).
	if along > 0.0:
		for wall in chain:
			var wall_length := float(wall.get("length", 0.0))
			var extent := float(wall.get("extent", 0.0))
			if not CourseLaw.ride_extent_ok(extent, entry_height, wall_length, along):
				findings.append(
					_finding(
						survey,
						"wall_ride_extent",
						id,
						(
							'wall "%s" stands %.2f m; the ride needs %.2f m (entry %.3f + %.3f sink + %.1f margin)'
							% [
								str(wall["name"]),
								extent,
								CourseLaw.required_wall_extent(entry_height, wall_length, along),
								entry_height,
								CourseLaw.sink_over_ride(wall_length, along),
								CourseLaw.RIDE_EXTENT_MARGIN,
							]
						)
					)
				)

	if not CourseLaw.ride_entry_speed_ok(along):
		findings.append(
			_finding(
				survey,
				"wall_ride_entry",
				id,
				(
					"enters the ride at %.3f m/s; the gate needs more than %.2f"
					% [along, WallrunLogic.MIN_FORWARD_SPEED]
				)
			)
		)

	return findings


static func _sweep_transfer(
	survey: Dictionary, id: String, length: float, decl: Dictionary
) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var entry := float(decl.get("entry_speed", 0.0))
	var drop := float(decl.get("drop", 0.0))
	var kicker := bool(decl.get("kicker", true))
	var factor := float(decl.get("factor", CourseLaw.SURF_TRANSFER_FACTOR_MAX))

	if not CourseLaw.transfer_factor_ok(factor):
		findings.append(
			_finding(
				survey,
				"transfer_factor",
				id,
				(
					"claims a %.2f transfer factor; the measured ceiling is %.2f"
					% [factor, CourseLaw.SURF_TRANSFER_FACTOR_MAX]
				)
			)
		)

	var exit_total := CourseLaw.surf_exit_speed(entry, drop)
	var exit_h := CourseLaw.exit_horizontal_speed(
		exit_total, kicker, float(decl.get(CourseDecl.MEASURED_EXIT_KEY, 0.0))
	)
	if not CourseLaw.transfer_span_ok(length, exit_h, factor):
		findings.append(
			_finding(
				survey,
				"surf_transfer",
				id,
				(
					"%.2f m off a %.3f m/s horizontal exit at factor %.2f buys %.3f m"
					% [length, exit_h, factor, exit_h * CourseLaw.AIRTIME * factor]
				)
			)
		)

	return findings


static func _sweep_width(
	survey: Dictionary, id: String, span_row: Dictionary, capsule: float
) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []

	if not span_row.has("landing_width"):
		findings.append(
			_finding(
				survey,
				"landing_width",
				id,
				"no landing width surveyed — width is law-bearing and may not go unread"
			)
		)
		return findings

	var width := float(span_row["landing_width"])
	var length := float(span_row.get("span", 0.0))

	if capsule > 0.0 and not CourseLaw.landing_width_ok(width, capsule):
		findings.append(
			_finding(
				survey,
				"landing_width",
				id,
				(
					"%.2f m landing under the %.2f m floor (two %.2f m capsule diameters)"
					% [width, CourseLaw.LANDING_WIDTH_CAPSULE_FACTOR * capsule, capsule]
				)
			)
		)

	# Neither half fails alone; landing a near-ceiling gap on a narrow strip is the case that
	# needs a ruling, which is why it warns instead of failing (issues #23, #33).
	if CourseLaw.compound_landing(length, width):
		findings.append(
			_finding(
				survey,
				"compound_landing",
				id,
				(
					"%.2f m gap onto a %.2f m landing — near-ceiling gap on a narrow strip"
					% [length, width]
				),
				SEV_WARN
			)
		)

	return findings


static func _sweep_ramps(survey: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	# `walls` carries no standalone law: a wall's budget is only meaningful against the ride
	# declared over it, so it is checked in `_sweep_ride` where both halves are in hand.
	for row in _rows(survey, "ramps"):
		var ramp: Dictionary = row
		var ramp_name := str(ramp.get("name", "<unnamed>"))
		var angle := float(ramp.get("angle_deg", 0.0))

		if not CourseLaw.ramp_angle_ok(angle):
			findings.append(
				_finding(
					survey,
					"ramp_angle",
					ramp_name,
					(
						"%.2f deg is at or under the %.1f deg floor limit — it reads as floor"
						% [angle, CourseLaw.RAMP_MIN_DEG]
					)
				)
			)

		var path := float(ramp.get("path_len", 0.0))
		if not CourseLaw.ramp_path_ok(path):
			findings.append(
				_finding(
					survey,
					"ramp_path",
					ramp_name,
					"%.2f m of ramp path under the %.1f m design floor" % [path, CourseLaw.RAMP_PATH_MIN]
				)
			)

		var normal_y := float(ramp.get("normal_y", 0.0))
		if not CourseLaw.ramp_never_rideable(normal_y):
			findings.append(
				_finding(
					survey,
					"ramp_rideable",
					ramp_name,
					(
						"normal.y %.3f is inside the ride gate (%.2f) — the ramp can be wall-ridden"
						% [normal_y, WallrunLogic.RIDE_MAX_NORMAL_Y]
					)
				)
			)

		if not CourseLaw.ramp_in_target_band(angle):
			findings.append(
				_finding(
					survey,
					"ramp_band",
					ramp_name,
					(
						"%.2f deg sits outside the measured %.0f-%.0f deg band"
						% [angle, CourseLaw.RAMP_TARGET_MIN_DEG, CourseLaw.RAMP_TARGET_MAX_DEG]
					),
					SEV_WARN
				)
			)

	return findings


static func _sweep_chasms(survey: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	for row in _rows(survey, "chasms"):
		var chasm: Dictionary = row
		var id := str(chasm.get("id", "<unnamed>"))
		var per_loop := float(chasm.get("per_loop", 0.0))

		if not CourseLaw.chasm_growth_ok(per_loop):
			findings.append(
				_finding(
					survey,
					"chasm_growth",
					id,
					(
						"grows %.2f m per loop, past the %.1f m ceiling"
						% [per_loop, CourseLaw.CHASM_GROWTH_MAX]
					)
				)
			)

		if not CourseLaw.chasm_plateau_ok(per_loop, ErosionLogic.PLATEAU_LOOP):
			findings.append(
				_finding(
					survey,
					"chasm_plateau",
					id,
					(
						"reaches %.2f m at plateau; the fairness ceiling is %.1f m under a %.5f m reach"
						% [
							CourseLaw.chasm_gap(per_loop, ErosionLogic.PLATEAU_LOOP),
							CourseLaw.CHASM_PLATEAU_MAX,
							CourseLaw.FLAT_REACH,
						]
					)
				)
			)

		var runout := float(chasm.get("runout", 0.0))
		if not CourseLaw.chasm_runout_ok(runout):
			findings.append(
				_finding(
					survey,
					"chasm_runout",
					id,
					(
						"%.2f m of runout past the far lip; %.1f m is the minimum"
						% [runout, CourseLaw.CHASM_RUNOUT_MIN]
					)
				)
			)

		if not bool(chasm.get("full_width", false)):
			findings.append(
				_finding(
					survey,
					"chasm_full_width",
					id,
					"does not span the full course width — a chasm may not be side-stepped"
				)
			)

	return findings


static func _sweep_markers(survey: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	for row in _rows(survey, "markers"):
		var marker: Dictionary = row
		var hit := int(marker.get("offsets_hit", 0))
		var total := int(marker.get("offsets_total", 0))
		if total > 0 and hit < total:
			findings.append(
				_finding(
					survey,
					"marker_standable",
					"marker %d" % int(marker.get("index", -1)),
					(
						"%d of %d respawn offsets stand up at z %.2f"
						% [hit, total, float(marker.get("z", 0.0))]
					)
				)
			)
	return findings


## Perforation invariants. Loop 0 is the shipped course and must be seamless; every later loop
## must stay crossable, readable, and clear of everything that has to stay standable.
static func _sweep_floors(survey: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	var loop := int(survey.get("loop", 0))
	var seams := _chasm_ranges(survey)
	var blockers := _hole_blockers(survey)

	for row in _rows(survey, "floors"):
		var floor_row: Dictionary = row
		var id := str(floor_row.get("id", "<unnamed>"))
		var lanes := _rows(floor_row, "lanes")

		# A tile's size and position may only change as a pair that preserves the seam. A broken
		# seam opens a hole in the SHIPPED course, the one thing loop 0 must never contain.
		if loop == 0:
			var shipped := float(floor_row.get("shipped_span", 0.0))
			var solid := float(floor_row.get("solid_span", 0.0))
			if absf(solid - shipped) > CourseLaw.EPS:
				findings.append(
					_finding(
						survey,
						"contiguity",
						id,
						(
							"%.2f m solid against a %.2f m shipped span — the seam is broken"
							% [solid, shipped]
						)
					)
				)

		for lane_row in lanes:
			var lane: Dictionary = lane_row
			var lane_id := str(lane.get("id", "?"))
			var holes := _rows(lane, "holes")

			# A single-tile lane can never open an intra-lane seam — the x-finger triples
			# perforate by width shrink, and their anti-bypass mechanism is the jump between
			# pad rows (wave issue #22). The default keeps the law ARMED when the field is
			# absent: a collector regression must not retire it silently (issue #12's class).
			if loop > 0 and holes.is_empty() and int(lane.get("tiles", 2)) >= 2:
				findings.append(
					_finding(
						survey,
						"hole_free_lane",
						"%s lane %s" % [id, lane_id],
						"carries no hole at loop %d — a hole-free lane is a hold-W bypass" % loop
					)
				)

			for hole_row in holes:
				var hole: Dictionary = hole_row
				var from := minf(float(hole.get("from", 0.0)), float(hole.get("to", 0.0)))
				var to := maxf(float(hole.get("from", 0.0)), float(hole.get("to", 0.0)))

				# A hole that is part of a chasm seam answers to the chasm growth law instead:
				# 1.5 m per loop, aligned across every lane, which is what a chasm IS.
				if not _overlaps_any(seams, from, to):
					if not CourseLaw.staggered_hole_length_ok(to - from, loop):
						findings.append(
							_finding(
								survey,
								"staggered_telegraph",
								"%s lane %s" % [id, lane_id],
								(
									"%.2f m hole at loop %d; the convention reads %.2f m"
									% [to - from, loop, CourseLaw.STAGGERED_GROWTH * float(loop)]
								)
							)
						)

				for blocker_row in blockers:
					var blocker: Dictionary = blocker_row
					var blocker_lane := str(blocker["lane"])
					if blocker_lane != "" and blocker_lane != lane_id:
						continue
					if from > float(blocker["to"]) + CourseLaw.EPS:
						continue
					if to < float(blocker["from"]) - CourseLaw.EPS:
						continue
					findings.append(
						_finding(
							survey,
							"hole_over_prop",
							"%s lane %s" % [id, lane_id],
							(
								"opens %.2f..%.2f under %s %s"
								% [from, to, str(blocker["kind"]), str(blocker["name"])]
							)
						)
					)

		# The law is unsatisfiable on one lane, and a one-lane floor is not a perforation grid.
		if lanes.size() >= 2:
			findings.append_array(_sweep_viable_lines(survey, id, lanes, seams))

	return findings


## At least two lanes must stay solid at every z, so there is a line to pick. Evaluated at the
## midpoint of every interval between hole edges: holes are ranges, and any z where the count
## drops is inside one of those intervals.
static func _sweep_viable_lines(
	survey: Dictionary, id: String, lanes: Array, seams: Array
) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []

	var edges: Array[float] = []
	for lane_row in lanes:
		for hole_row in _rows(lane_row, "holes"):
			var hole: Dictionary = hole_row
			edges.append(minf(float(hole.get("from", 0.0)), float(hole.get("to", 0.0))))
			edges.append(maxf(float(hole.get("from", 0.0)), float(hole.get("to", 0.0))))
	if edges.size() < 2:
		return findings
	edges.sort()

	# Contiguous offending intervals merge into one finding: they are one unbroken stretch of
	# course with no line through it, and reporting each slice separately reads as several.
	var open_from := 0.0
	var open_to := 0.0
	var worst := lanes.size()
	var offending := false

	for i in edges.size() - 1:
		var lo := edges[i]
		var hi := edges[i + 1]
		if hi - lo <= CourseLaw.EPS:
			continue

		var mid := (lo + hi) * 0.5
		var solid := 0
		if not _covers_any(seams, mid):
			for lane_row in lanes:
				if not _lane_open_at(lane_row, mid):
					solid += 1

		if _covers_any(seams, mid) or solid >= 2:
			if offending:
				findings.append(_viable_finding(survey, id, open_from, open_to, worst, lanes))
				offending = false
			continue

		if offending and absf(lo - open_to) <= CourseLaw.EPS:
			open_to = hi
			worst = mini(worst, solid)
		else:
			if offending:
				findings.append(_viable_finding(survey, id, open_from, open_to, worst, lanes))
			open_from = lo
			open_to = hi
			worst = solid
			offending = true

	if offending:
		findings.append(_viable_finding(survey, id, open_from, open_to, worst, lanes))

	return findings


static func _viable_finding(
	survey: Dictionary, id: String, from: float, to: float, solid: int, lanes: Array
) -> Dictionary:
	return _finding(
		survey,
		"viable_lines",
		id,
		(
			"%.2f..%.2f leaves %d of %d lanes solid; two must stay"
			% [from, to, solid, lanes.size()]
		)
	)


static func _lane_open_at(lane_row: Dictionary, z: float) -> bool:
	for hole_row in _rows(lane_row, "holes"):
		var hole: Dictionary = hole_row
		var from := minf(float(hole.get("from", 0.0)), float(hole.get("to", 0.0)))
		var to := maxf(float(hole.get("from", 0.0)), float(hole.get("to", 0.0)))
		if z > from - CourseLaw.EPS and z < to + CourseLaw.EPS:
			return true
	return false


## Everything a hole may not open under. Props and landing bands belong to a lane; a marker does
## not, because a respawn point over a hole is a softlock in whichever lane it opens.
static func _hole_blockers(survey: Dictionary) -> Array[Dictionary]:
	var blockers: Array[Dictionary] = []

	for row in _rows(survey, "props"):
		var prop: Dictionary = row
		blockers.append({
			"kind": "prop",
			"name": str(prop.get("name", "?")),
			"lane": str(prop.get("lane", "")),
			"from": minf(float(prop.get("from", 0.0)), float(prop.get("to", 0.0))),
			"to": maxf(float(prop.get("from", 0.0)), float(prop.get("to", 0.0))),
		})

	for row in _rows(survey, "landing_bands"):
		var band: Dictionary = row
		blockers.append({
			"kind": "landing band",
			"name": str(band.get("id", "?")),
			"lane": str(band.get("lane", "")),
			"from": minf(float(band.get("from", 0.0)), float(band.get("to", 0.0))),
			"to": maxf(float(band.get("from", 0.0)), float(band.get("to", 0.0))),
		})

	for row in _rows(survey, "markers"):
		var marker: Dictionary = row
		var z := float(marker.get("z", 0.0))
		blockers.append({
			"kind": "respawn",
			"name": "marker %d" % int(marker.get("index", -1)),
			"lane": "",
			"from": z,
			"to": z,
		})

	return blockers


static func _chasm_ranges(survey: Dictionary) -> Array:
	var ranges: Array[Dictionary] = []
	for row in _rows(survey, "chasms"):
		var chasm: Dictionary = row
		if not (chasm.has("from") and chasm.has("to")):
			continue
		ranges.append({
			"from": minf(float(chasm["from"]), float(chasm["to"])),
			"to": maxf(float(chasm["from"]), float(chasm["to"])),
		})
	return ranges


static func _overlaps_any(ranges: Array, from: float, to: float) -> bool:
	for row in ranges:
		var span: Dictionary = row
		if from < float(span["to"]) + CourseLaw.EPS and to > float(span["from"]) - CourseLaw.EPS:
			return true
	return false


static func _covers_any(ranges: Array, z: float) -> bool:
	for row in ranges:
		var span: Dictionary = row
		if z > float(span["from"]) - CourseLaw.EPS and z < float(span["to"]) + CourseLaw.EPS:
			return true
	return false


static func _sweep_shell(survey: Dictionary) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	for row in _rows(survey, "shell_runs"):
		var shell_run: Dictionary = row
		var length := float(shell_run.get("length", 0.0))
		if not CourseLaw.shell_segment_ok(length):
			findings.append(
				_finding(
					survey,
					"shell_segment",
					str(shell_run.get("side", "?")),
					(
						"%.2f m of unbroken shell, past the %.1f m cap — the wall-jump chain "
						+ "must never buy a zone skip"
					) % [length, CourseLaw.MAX_UNBROKEN_SHELL]
				)
			)
	return findings


# --- helpers --------------------------------------------------------------------------------


static func _close_run(survey: Dictionary, run: Array[String]) -> Array[Dictionary]:
	var findings: Array[Dictionary] = []
	if run.is_empty():
		return findings

	if not CourseLaw.precision_chain_ok(run.size()):
		findings.append(
			_finding(
				survey,
				"precision_chain",
				run[0],
				(
					"%d consecutive void-punished jumps; ruling #7 caps the chain at %d"
					% [run.size(), CourseLaw.MAX_PRECISION_CHAIN]
				)
			)
		)
	elif CourseLaw.precision_chain_at_cap(run.size()):
		findings.append(
			_finding(
				survey,
				"precision_chain_at_cap",
				run[0],
				(
					"the chain sits at its %d-jump cap — no room to add another (issues #34, #28)"
					% CourseLaw.MAX_PRECISION_CHAIN
				),
				SEV_WARN
			)
		)

	return findings


static func _deliverable_speed(source: String, declarations: Dictionary) -> float:
	var src: Dictionary = declarations[source]
	if str(src.get("decl", "")) != "surf_transfer":
		# Every other verb is ground-limited: a kick, a bare run and a chasm approach all leave
		# the player at run speed, never above it.
		return SourceMove.RUN_SPEED

	var total := CourseLaw.surf_exit_speed(
		float(src.get("entry_speed", 0.0)), float(src.get("drop", 0.0))
	)
	return CourseLaw.exit_horizontal_speed(
		total,
		bool(src.get("kicker", true)),
		float(src.get(CourseDecl.MEASURED_EXIT_KEY, 0.0))
	)


static func _near_of(id: String) -> String:
	return id.get_slice(">", 0)


static func _far_of(id: String) -> String:
	return id.get_slice(">", 1)


static func _rows(survey: Dictionary, key: String) -> Array:
	var value: Variant = survey.get(key, [])
	return value if value is Array else []


static func _rows_by_key(survey: Dictionary, family: String, key: String) -> Dictionary:
	var by_key := {}
	for row in _rows(survey, family):
		var entry: Dictionary = row
		by_key[str(entry.get(key, ""))] = entry
	return by_key


static func _roles_by_surface(survey: Dictionary) -> Dictionary:
	var roles := {}
	for row in _rows(survey, "surfaces"):
		var surface: Dictionary = row
		roles[str(surface.get("name", ""))] = str(surface.get("role", ""))
	return roles


static func _finding(
	survey: Dictionary, law: String, subject: String, detail: String, severity := SEV_FAIL
) -> Dictionary:
	var loop := int(survey.get("loop", 0))
	return {
		"law": law,
		"subject": subject,
		"loop": loop,
		"severity": severity,
		"detail": "loop %d %s: %s %s" % [loop, str(survey.get("method", "?")), subject, detail],
	}


static func _disagreement(survey: Dictionary, id: String, detail: String) -> Dictionary:
	var loop := int(survey.get("loop", 0))
	return {
		"law": "method_disagreement",
		"subject": id,
		"loop": loop,
		"severity": SEV_FAIL,
		"detail": "loop %d box vs ray: %s %s" % [loop, id, detail],
	}
