class_name FadeSpec
extends RefCounted
## Sidecar v2 `lights`, `nodes`, `fade` and `glare` (issue #24) -> typed records: what a place's
## lamps are, what the fade reads off each exported object, the numbers behind Blender's per-loop
## fade (`wid_common.py`'s `_fade_group` and `apply_loop`), and the bloom of its compositor.
##
## The schema is the issue-#24 comment "Sidecar v2 lights, nodes and fade". Same rules as
## `MaterialSpec`: every key is required, `null` is the explicit "none", an unknown key is an error,
## and a record with a defect is dropped AND reported.
##
## Two laws for whoever draws this: a lamp or practical is dead when `light_r < dead[loop]`,
## strictly; and `gone_at` hides that object's own mesh only, never its children.
##
## What the fade's numbers mean where the name does not say:
## - Every length (`*_m`) and per-metre rate (`edge_slope`, the noises' `scale`) is in the place's own
##   metres: the export has applied the builder's place scale, so nothing here multiplies by it.
## - `edge_dark` is a share of brightness LOST at `edge_dark_m` past the core; `rim_floor` is the
##   share KEPT at a hole's lip.
## - `edge_slope` is alpha per metre; `hole_slope` and `rim_slope` are per unit of noise.
## - `edge_noise_depth_m` only delays the void's bite, by the noise (0..1) times this many metres.
## - `lamp_dim` follows `desat`. `value_dim` and `emission_dim` follow the surface's own
##   desaturation (`mem_desat` on a memory material), and `value_dim` skips a solid object.

const LIGHT_KEYS: Array[String] = [
	"name", "kind", "position", "energy0_w", "color", "light_r", "dominant",
]
## Each lamp kind's own keys, on top of `LIGHT_KEYS`.
const LIGHT_KINDS := {
	"area": ["size_m", "direction", "up"],
	"point": ["radius_m"],
}
const NODE_KEYS: Array[String] = ["name", "gone_at", "solid", "light_r", "dominant"]
## The fade's record, by type: `MaterialSpec._typed`'s, or a `*_table` — one such number per loop.
const FADE_PARAMS := {
	"desat": "unit_table", "mem_desat": "unit_table", "edge_m": "non_negative_table",
	"dead": "unit_table", "holes": "unit_table", "dominant_gain": "positive_table",
	"exposure_lift": "non_negative_table",
	"exposure0": "number", "core_y_m": "range",
	"lamp_dim": "unit", "value_dim": "unit", "emission_dim": "unit",
	"edge_noise": "noise", "edge_noise_depth_m": "non_negative", "edge_slope": "positive",
	"edge_dark_m": "positive", "edge_dark": "unit",
	"hole_noise": "noise", "hole_slope": "positive",
	"rim_slope": "positive", "rim_floor": "unit",
}
## The Glare node's dials: `threshold` is the scene-linear light, before the exposure, that starts to
## bloom; `size` the share of the frame's shorter side the bloom reaches over.
const GLARE_PARAMS := {"threshold": "non_negative", "strength": "unit", "size": "unit"}
## The export rounds an axis to 6 decimals; anything further off unit or square is a defect.
const AXIS_TOLERANCE := 0.0001

## Typed lamp records, in sidecar order.
var lights: Array[Dictionary] = []
## Typed node records, in sidecar order. `name` is the glb's own; Godot's import rewrites it, so look
## the node up by `name.validate_node_name()` ("Burner5.7" imports as "Burner5_7").
var nodes: Array[Dictionary] = []
## `FADE_PARAMS` key -> typed value; a key with a defect is absent.
var fade := {}
## `GLARE_PARAMS` key -> typed value; empty for a place whose compositor draws none.
var glare := {}
var errors: Array[String] = []


static func parse(
	raw_lights: Variant, raw_nodes: Variant, raw_fade: Variant, raw_glare: Variant
) -> FadeSpec:
	var spec := FadeSpec.new()
	spec.lights = spec._parse_list(raw_lights, "light", _parse_light)
	if raw_lights is Array and (raw_lights as Array).size() > LoopFade.BOUNCE_MAX:
		spec.errors.append("%d lights, and the shader's bounced light holds %d" % [
			(raw_lights as Array).size(), LoopFade.BOUNCE_MAX,
		])
	spec.nodes = spec._parse_list(raw_nodes, "node", _parse_node)
	spec.fade = spec._parse_block(raw_fade, "fade", FADE_PARAMS)
	if raw_glare != null:
		spec.glare = spec._parse_block(raw_glare, "glare", GLARE_PARAMS)
	return spec


## The records `parse_fn` accepts; each defect is listed under its record's name or index.
func _parse_list(raw: Variant, what: String, parse_fn: Callable) -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	if raw is not Array:
		errors.append("%ss must be a JSON array, got %s" % [what, type_string(typeof(raw))])
		return records
	var seen := {}
	for index in (raw as Array).size():
		var entry: Variant = raw[index]
		if entry is not Dictionary:
			errors.append("%s %d: not a JSON object" % [what, index])
			continue
		var record_errors: Array[String] = []
		var record: Dictionary = parse_fn.call(entry, record_errors)
		var name: Variant = record.get("name")
		if name != null:
			var imported := (name as String).validate_node_name()
			if seen.has(imported):
				record_errors.append("duplicate name (as Godot imports it, \"%s\")" % imported)
			seen[imported] = true
		var label := "%s %d" % [what, index] if name == null else "%s \"%s\"" % [what, name]
		for e in record_errors:
			errors.append("%s: %s" % [label, e])
		if record_errors.is_empty():
			records.append(record)
	return records


static func _parse_light(raw: Dictionary, record_errors: Array[String]) -> Dictionary:
	var kind: Variant = raw.get("kind")
	var keys := LIGHT_KEYS.duplicate()
	if LIGHT_KINDS.has(kind):
		keys.append_array(LIGHT_KINDS[kind])
	else:
		if raw.has("kind"):
			record_errors.append(
				"unknown kind \"%s\" (known: %s)" % [str(kind), ", ".join(LIGHT_KINDS.keys())]
			)
		# Which kind's own keys belong here is unknown: none is required, and none is a typo.
		for own_keys in LIGHT_KINDS.values():
			for key in own_keys:
				if raw.has(key):
					keys.append(key)
	MaterialSpec._check_keys(raw, keys, record_errors)
	var record := _typed_keys(raw, {
		"name": "name", "position": "point", "energy0_w": "non_negative", "color": "color",
		"light_r": "unit", "dominant": "bool", "size_m": "size", "direction": "axis_unit",
		"up": "axis_unit", "radius_m": "non_negative",
	}, record_errors)
	record["kind"] = kind
	var direction: Variant = record.get("direction")
	var up: Variant = record.get("up")
	if direction != null and up != null and absf((direction as Vector3).dot(up)) > AXIS_TOLERANCE:
		record_errors.append("up %s must be square to direction %s" % [up, direction])
	return record


static func _parse_node(raw: Dictionary, record_errors: Array[String]) -> Dictionary:
	MaterialSpec._check_keys(raw, NODE_KEYS, record_errors)
	return _typed_keys(raw, {
		"name": "name", "gone_at": "loop_or_null", "solid": "bool",
		"light_r": "unit_or_null", "dominant": "bool",
	}, record_errors)


func _parse_block(raw: Variant, what: String, params: Dictionary) -> Dictionary:
	if raw is not Dictionary:
		errors.append("%s must be a JSON object, got %s" % [what, type_string(typeof(raw))])
		return {}
	var keys: Array[String] = []
	keys.assign(params.keys())
	var key_errors: Array[String] = []
	MaterialSpec._check_keys(raw, keys, key_errors)
	for e in key_errors:
		errors.append("%s: %s" % [what, e])
	return _typed_keys(raw, params, errors, what + " ")


## Every key of `types` that `raw` has, typed; a missing one is `_check_keys`' to report.
static func _typed_keys(
	raw: Dictionary, types: Dictionary, record_errors: Array[String], label := ""
) -> Dictionary:
	var typed := {}
	for key in types:
		if not raw.has(key):
			continue
		var before := record_errors.size()
		var value: Variant = _typed(raw[key], types[key], label + key, record_errors)
		if record_errors.size() == before:
			typed[key] = value
	return typed


## `MaterialSpec._typed` plus the types only these records use; null with an error on a bad value.
static func _typed(
	raw: Variant, type: String, label: String, record_errors: Array[String]
) -> Variant:
	if type.ends_with("_table"):
		return _table(raw, type.trim_suffix("_table"), label, record_errors)
	var expected := ""
	match type:
		"bool":
			expected = "true or false"
			if raw is bool:
				return raw
		"number":
			expected = "a number"
			if ZoneSpec._is_number(raw):
				return float(raw)
		"point":
			expected = "[x, y, z]"
			var at: Variant = ZoneSpec._vector(raw)
			if at != null:
				return at
		"axis_unit":
			expected = "a unit [x, y, z]"
			var axis: Variant = ZoneSpec._vector(raw)
			if axis != null and absf((axis as Vector3).length() - 1.0) <= AXIS_TOLERANCE:
				return axis
		"size":
			expected = "[width, height], each > 0"
			if (
				raw is Array and (raw as Array).size() == 2 and ZoneSpec._is_number(raw[0])
				and ZoneSpec._is_number(raw[1]) and raw[0] > 0.0 and raw[1] > 0.0
			):
				return Vector2(raw[0], raw[1])
		"loop_or_null":
			expected = "a loop 0..%d or null" % ErosionLogic.PLATEAU_LOOP
			if raw == null:
				return null
			if ZoneSpec._is_number(raw) and raw >= 0 and raw <= ErosionLogic.PLATEAU_LOOP:
				if float(raw) == floorf(raw):
					return int(raw)
		"unit_or_null":
			return null if raw == null else MaterialSpec._typed(raw, "unit", label, record_errors)
		_:
			return MaterialSpec._typed(raw, type, label, record_errors)
	record_errors.append("%s must be %s, got %s" % [label, expected, str(raw)])
	return null


## One number per loop, 0 to the plateau.
static func _table(
	raw: Variant, type: String, label: String, record_errors: Array[String]
) -> Variant:
	var count := ErosionLogic.PLATEAU_LOOP + 1
	if raw is not Array or (raw as Array).size() != count:
		record_errors.append("%s must be %d numbers, one per loop, got %s" % [label, count, str(raw)])
		return null
	var before := record_errors.size()
	var table: Array[float] = []
	for loop in count:
		var value: Variant = _typed(raw[loop], type, "%s[%d]" % [label, loop], record_errors)
		if value != null:
			table.append(value)
	return table if record_errors.size() == before else null
