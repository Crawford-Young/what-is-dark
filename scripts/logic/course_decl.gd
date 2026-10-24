class_name CourseDecl
extends RefCounted
## What a span or a surface must SAY about itself before any law can be applied to it.
##
## The sweep checks geometry against an intent. Absent an intent there is nothing to check,
## so an undeclared span is itself a finding — that is the whole defence against the
## bookkeeping drift of issue #32, where a span's real length outgrew the number recorded
## for it in a checklist and no gate existed to notice.

const DECLARATIONS: Array[String] = [
	"bare_run",  ## clears on run speed alone
	"carried_speed",  ## needs speed delivered from somewhere upstream
	"wall_ride",  ## crossed along a wall, not over the gap
	"chasm",  ## grows per loop; audited against the plateau ceiling
	"surf_transfer",  ## ramp exit carries into the next gap
	"gate_deploy",  ## reserved for 4.1 — gate laws are not built in this wave
	"barrier",  ## built NOT to be crossed; audited as wider than the top-speed reach (#26)
	"junction",  ## a turn of the route (#26 leg frames), keyed by the surface it turns on
]

const ROLES: Array[String] = [
	"floor",
	"kicker",
	"surf_ramp",
	"ride_wall",
	"marker_floor",
	"feed_platform",
	"prop",
	"door",
	"gate_path",
	"ceiling",  ## declarative at 4.0 like `door` — 4.1's lowering-ceiling verbs attach here
	"obstacle",  ## 4.1 spec §5: defined at 4.1a, applied via 4.1b's lab fixture manifests (lines law)
]

## `carried_speed` requires a `source` ("ground" or an upstream span id) because a bare
## entry_speed is a self-certified number: spec 4.0.2 asks the harness to verify the upstream
## geometry can DELIVER the speed, which is unanswerable without knowing where it comes from.
const REQUIRED_KEYS := {
	"bare_run": [],
	"carried_speed": ["entry_speed", "source"],
	"wall_ride": ["wall", "entry_height", "along_speed"],
	"chasm": ["per_loop"],
	"surf_transfer": ["entry_speed", "drop", "kicker", "factor"],
	"gate_deploy": ["sightline_m"],
	"barrier": [],
	"junction": [],
}

## The one required key that cannot be authored at a desk, because it is a MEASUREMENT
## (spec 5.1). The schema gate below still demands it, so an author is told what to go and
## measure; `CourseSweep` downgrades its absence to a WARN rather than failing a course over a
## datum nobody has taken yet. Named here so neither side carries a copy of the string.
const MEASURED_EXIT_KEY := "exit_h_speed"

const JUNCTION_VERB := "junction"

## The roles that mean "stood on": the aspect test never turns one of these into a wall.
const FLOOR_ROLES: Array[String] = ["floor", "marker_floor", "feed_platform", "kicker"]

## Wall when `size.y >= min(size.x, size.z) * WALL_ASPECT` and no floor-type role says otherwise.
const WALL_ASPECT := 1.0

## Only a plain floor may erode. `marker_floor` is excluded DELIBERATELY: a shrinking respawn
## floor is the softlock class (issue #12, confirmed by 3b probe P3) — the player returns to a
## surface that no longer holds them and the loop cannot continue.
const EROD_ROLE := "floor"


static func validate_span(id: String, decl: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	if not decl.has("decl"):
		errors.append("%s: undeclared span — every span names its intended verb" % id)
		return errors

	var decl_name := str(decl["decl"])
	if not DECLARATIONS.has(decl_name):
		errors.append('%s: unknown declaration "%s"' % [id, decl_name])
		return errors
	if decl_name == JUNCTION_VERB:
		errors.append("%s: a junction declares a corner surface, never a span" % id)
		return errors

	for key in REQUIRED_KEYS[decl_name]:
		if not decl.has(key):
			errors.append('%s: %s declaration is missing "%s"' % [id, decl_name, key])

	if measured_exit_missing(decl):
		errors.append(
			(
				'%s: surf_transfer with "kicker": false must declare a measured '
				+ '"%s" — only a kicker makes the exit all horizontal'
			)
			% [id, MEASURED_EXIT_KEY]
		)

	return errors


## A kicker restores the flat arc (issue #12), so there the exit speed IS horizontal. Any other
## ramp exit leaves the ground at an angle and its horizontal component has to be measured.
static func measured_exit_missing(decl: Dictionary) -> bool:
	return (
		str(decl.get("decl", "")) == "surf_transfer"
		and not bool(decl.get("kicker", true))
		and not decl.has(MEASURED_EXIT_KEY)
	)


static func validate_surface(surface_name: String, surface: Dictionary) -> Array[String]:
	var errors: Array[String] = []

	if not surface.has("role"):
		errors.append(
			"%s: no role — every audited surface declares what it is for" % surface_name
		)
	else:
		var role := str(surface["role"])
		if not ROLES.has(role):
			errors.append('%s: unknown role "%s"' % [surface_name, role])
		elif bool(surface.get("erodable", false)) and not erodable_legal_for_role(role):
			errors.append(
				'%s: role "%s" is marked erodable — only "%s" may erode' % [
					surface_name, role, EROD_ROLE
				]
			)

	# The two erosion modes are mutually exclusive: a floor that both loses width and gains
	# holes has no analysable landing surface left, and the two laws would each read the other's
	# geometry as its own.
	if bool(surface.get("perforated", false)) and bool(surface.get("width_shrink", false)):
		errors.append(
			"%s: perforated and width_shrink stacked — a floor erodes one way or the other"
			% surface_name
		)

	return errors


static func erodable_legal_for_role(role: String) -> bool:
	return role == EROD_ROLE


## A corner of the route (#26): where one straight leg turns into the next. Keyed by the name of
## the ONE surface the turn stands on — never `<near>><far>` — so a junction id cannot collide
## with a span id, and it fits the declarations file's `spans` map unchanged (`ZoneSpec` checks
## every `>`-separated part names a box; a lone box name passes).
static func validate_junction(id: String, decl: Dictionary) -> Array[String]:
	var errors: Array[String] = []
	if not decl.has("decl"):
		errors.append(
			"%s: undeclared corner — every turn of the route is a declared junction" % id
		)
	elif str(decl["decl"]) != JUNCTION_VERB:
		errors.append(
			'%s: corner declared "%s" — a turn of the route is a "%s"' % [
				id, str(decl["decl"]), JUNCTION_VERB
			]
		)
	return errors


## The aspect half of floor/wall classification: a box standing at least as tall as its
## footprint's short side reads as wall. The un-roled shell ribs are why it exists — declaring
## them would not make them chainable, so role alone cannot make the call.
##
## A floor-type ROLE overrules it (#26): at 100× a counter block is a 90 m-tall slab, and an
## eroded strip goes thinner than it is thick; the role states what the box is for, and nothing
## is derived that the manifest states.
static func wall_like(size: Vector3, role: String) -> bool:
	if FLOOR_ROLES.has(role):
		return false
	return size.y >= minf(size.x, size.z) * WALL_ASPECT
