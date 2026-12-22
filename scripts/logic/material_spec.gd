class_name MaterialSpec
extends RefCounted
## Sidecar v2 `materials` + `pattern_frame` (issue #24) -> typed material records.
##
## The schema is the issue-#24 comment "Sidecar v2 materials schema": one record per Blender
## material, carrying `wid_common.material()`'s arguments and its base-colour pattern (the builder
## helper's name and literals: `tiles`, `speckle`, `mottled`, `checker`, `stripes`, `pan_base`, or
## `plain`). Owner ruling (#24) "Procedural + detail layer": the patterns are the only source of
## colour; a CC0 set may add normal + roughness detail only, never albedo.
##
## Every key is required and nothing is defaulted — `null` is the explicit "none" of the optional
## slots — and an unknown kind or key is an error, so a typo fails loudly. A record with a defect
## is dropped AND reported, mirroring `ZoneSpec`.
##
## Colours are scene-linear `Color`s, the builder's tuples verbatim (Blender colour sockets are
## linear). `pattern_frame` maps a Godot world point to pattern space (Blender's world frame):
## `P[i] = sign_i * (p - origin)[axis_i]`, so every pattern length is the builder's own, in metres.

const RECORD_KEYS: Array[String] = [
	"pattern", "roughness", "roughness_pattern", "bump", "metallic", "coat", "coat_roughness",
	"transmission", "emission", "emission_color", "memory", "practical", "detail",
]
## Imported materials that have no record by design, mirroring `NO_RECORD` in `export.py`: the
## kitchen's volumetric haze is not a surface, so a `Zone` hides its mesh.
const NO_RECORD: Array[String] = ["Smoke"]
const NOISE_KEYS: Array[String] = ["scale", "detail", "roughness", "lacunarity", "distortion"]
## Blender's Noise Texture clamps Detail at 15.
const NOISE_DETAIL_MAX := 15.0
const PATTERN_AXES: Array[String] = ["X", "Y", "Z"]
const FRAME_AXES: Array[String] = ["x", "-x", "y", "-y", "z", "-z"]

## Each pattern kind's exact parameter set, by type: `color` [r, g, b] >= 0, `positive` > 0,
## `non_negative` >= 0, `unit` in [0, 1], `axis` one pattern axis, `plane` two distinct ones,
## `noise` a noise object, `vector` [x, y, z] > 0, `range` [min, max] with min < max.
const PATTERN_KINDS := {
	"plain": {"color": "color"},
	"tiles": {
		"plane": "plane", "size_m": "positive", "mortar_m": "positive",
		"mortar_smooth": "unit", "color_a": "color", "color_b": "color", "grout": "color",
	},
	"speckle": {"noise": "noise", "threshold": "unit", "base": "color", "fleck": "color"},
	"mottled": {"noise": "noise", "base": "color", "dark": "color"},
	"checker": {"size_m": "positive", "color_a": "color", "color_b": "color"},
	"stripes": {
		"axis": "axis", "period_m": "positive", "width_m": "positive",
		"base": "color", "stripe": "color",
	},
	"pan_base": {
		"rings_scale": "positive", "rings_distortion": "non_negative",
		"heat_from": "non_negative", "heat_to": "positive", "noise": "noise",
		"steel_a": "color", "steel_b": "color", "scorch": "color",
	},
}
const ROUGHNESS_KINDS := {
	"wiped": {"stretch": "vector", "noise": "noise", "from": "range", "to": "unit_range"},
}
## Blender's bump height comes from the base pattern; only these kinds have one.
const BUMP_KINDS: Array[String] = ["tiles"]
const BUMP_PARAMS := {"strength": "unit", "distance_m": "positive"}
const DETAIL_PARAMS := {
	"set": "name", "scale_m": "positive", "normal_strength": "unit", "roughness_strength": "unit",
}

var origin := Vector3.ZERO
## The signed Godot axis behind pattern X, Y and Z, e.g. `["-x", "z", "y"]`.
var axes: Array[String] = []
## Material name -> typed record.
var materials := {}
var errors: Array[String] = []


static func parse(raw_materials: Variant, raw_frame: Variant) -> MaterialSpec:
	var spec := MaterialSpec.new()
	spec._parse_frame(raw_frame)
	if raw_materials is not Dictionary:
		spec.errors.append(
			"materials must be a JSON object, got %s" % type_string(typeof(raw_materials))
		)
		return spec
	for name in raw_materials:
		var record_errors: Array[String] = []
		var record := spec._parse_record(str(name), raw_materials[name], record_errors)
		for e in record_errors:
			spec.errors.append("material \"%s\": %s" % [name, e])
		if record_errors.is_empty():
			spec.materials[str(name)] = record
	return spec


func has(material_name: String) -> bool:
	return materials.has(material_name)


# --- frame -----------------------------------------------------------------------------------


func _parse_frame(raw: Variant) -> void:
	if raw is not Dictionary:
		errors.append("pattern_frame must be {origin, axes}, got %s" % type_string(typeof(raw)))
		return
	var at: Variant = ZoneSpec._vector(raw.get("origin"))
	if at == null:
		errors.append("pattern_frame origin must be [x, y, z], got %s" % str(raw.get("origin")))
	else:
		origin = at
	var raw_axes: Variant = raw.get("axes")
	var used := {}
	var ok := raw_axes is Array and (raw_axes as Array).size() == 3
	if ok:
		for a in raw_axes as Array:
			ok = ok and a is String and FRAME_AXES.has(a)
			if ok:
				used[(a as String).trim_prefix("-")] = true
	if not ok or used.size() != 3:
		errors.append(
			"pattern_frame axes must name x, y and z once each, signed (e.g. [\"-x\", \"z\", \"y\"]),"
			+ " got %s" % str(raw_axes)
		)
		return
	axes.assign(raw_axes)


# --- records ---------------------------------------------------------------------------------


func _parse_record(name: String, raw: Variant, record_errors: Array[String]) -> Dictionary:
	if name.is_empty():
		record_errors.append("a material name must not be empty")
	if raw is not Dictionary:
		record_errors.append("not a JSON object")
		return {}
	var record := {}
	var before := record_errors.size()
	_check_keys(raw, RECORD_KEYS, record_errors)
	if record_errors.size() > before:
		return {}
	for key in ["roughness", "metallic", "coat", "coat_roughness", "transmission"]:
		record[key] = _typed(raw[key], "unit", key, record_errors)
	record["emission"] = _typed(raw["emission"], "non_negative", "emission", record_errors)
	record["emission_color"] = _typed(raw["emission_color"], "color", "emission_color", record_errors)
	for key in ["memory", "practical"]:
		if raw[key] is not bool:
			record_errors.append("%s must be true or false, got %s" % [key, str(raw[key])])
		record[key] = raw[key]
	record["pattern"] = _parse_kind(raw["pattern"], PATTERN_KINDS, "pattern", record_errors)
	record["roughness_pattern"] = _optional(
		raw["roughness_pattern"], "roughness_pattern", record_errors,
		_parse_kind.bind(ROUGHNESS_KINDS, "roughness pattern", record_errors)
	)
	record["bump"] = _optional(
		raw["bump"], "bump", record_errors, _parse_params.bind(BUMP_PARAMS, "bump", record_errors)
	)
	record["detail"] = _optional(
		raw["detail"], "detail", record_errors, _parse_detail.bind(record_errors)
	)
	var kind: Variant = (record["pattern"] as Dictionary).get("kind")
	if record["bump"] != null and kind != null and not BUMP_KINDS.has(kind):
		record_errors.append(
			"bump on a \"%s\" pattern — Blender's bump height is the base pattern's, and only %s"
			% [kind, ", ".join(BUMP_KINDS)] + " has one"
		)
	return record


## `null` is the explicit "none"; anything else must be an object for `parse_fn`.
func _optional(
	raw: Variant, key: String, record_errors: Array[String], parse_fn: Callable
) -> Variant:
	if raw == null:
		return null
	if raw is not Dictionary:
		record_errors.append("%s must be an object or null, got %s" % [key, str(raw)])
		return null
	return parse_fn.call(raw)


func _parse_detail(raw: Dictionary, record_errors: Array[String]) -> Dictionary:
	if raw.has("albedo"):
		record_errors.append(
			"detail has an albedo — owner ruling (#24): CC0 sets add normal and roughness only"
		)
		raw = raw.duplicate()
		raw.erase("albedo")
	return _parse_params(raw, DETAIL_PARAMS, "detail", record_errors)


func _parse_kind(
	raw: Variant, kinds: Dictionary, label: String, record_errors: Array[String]
) -> Dictionary:
	if raw is not Dictionary:
		record_errors.append("%s must be an object with a kind, got %s" % [label, str(raw)])
		return {}
	var kind: Variant = raw.get("kind")
	if not kinds.has(kind):
		record_errors.append(
			"unknown %s kind \"%s\" (known: %s)" % [label, str(kind), ", ".join(kinds.keys())]
		)
		return {}
	var params: Dictionary = (raw as Dictionary).duplicate()
	params.erase("kind")
	var parsed := _parse_params(params, kinds[kind], "%s \"%s\"" % [label, kind], record_errors)
	parsed["kind"] = kind
	_check_ordering(parsed, record_errors)
	return parsed


func _parse_params(
	raw: Dictionary, params: Dictionary, label: String, record_errors: Array[String]
) -> Dictionary:
	var before := record_errors.size()
	var names: Array[String] = []
	names.assign(params.keys())
	_check_keys(raw, names, record_errors, label + " ")
	if record_errors.size() > before:
		return {}
	var parsed := {}
	for key in params:
		parsed[key] = _typed(raw[key], params[key], "%s %s" % [label, key], record_errors)
	return parsed


## Cross-parameter laws the per-key types cannot state.
func _check_ordering(parsed: Dictionary, record_errors: Array[String]) -> void:
	match parsed["kind"]:
		"tiles":
			if parsed.get("mortar_m") is float and parsed.get("size_m") is float:
				if parsed["mortar_m"] * 2.0 >= parsed["size_m"]:
					record_errors.append(
						"tiles mortar_m %s must be under half of size_m %s, or every point is grout"
						% [parsed["mortar_m"], parsed["size_m"]]
					)
		"pan_base":
			if parsed.get("heat_from") is float and parsed.get("heat_to") is float:
				if parsed["heat_to"] <= parsed["heat_from"]:
					record_errors.append(
						"pan_base heat_to %s must lie above heat_from %s"
						% [parsed["heat_to"], parsed["heat_from"]]
					)


# --- typed values ----------------------------------------------------------------------------


static func _check_keys(
	raw: Dictionary, keys: Array[String], record_errors: Array[String], label := ""
) -> void:
	for key in keys:
		if not raw.has(key):
			record_errors.append("%smissing \"%s\" — no key is defaulted" % [label, key])
	for key in raw:
		if not keys.has(str(key)):
			record_errors.append("%sunknown key \"%s\" (known: %s)" % [label, key, ", ".join(keys)])


## The value parsed to its type, or null with an error naming `label`.
static func _typed(
	raw: Variant, type: String, label: String, record_errors: Array[String]
) -> Variant:
	var value: Variant = null
	var expected := ""
	match type:
		"unit":
			expected = "a number in [0, 1]"
			if ZoneSpec._is_number(raw) and raw >= 0.0 and raw <= 1.0:
				value = float(raw)
		"positive":
			expected = "a number > 0"
			if ZoneSpec._is_number(raw) and raw > 0.0:
				value = float(raw)
		"non_negative":
			expected = "a number >= 0"
			if ZoneSpec._is_number(raw) and raw >= 0.0:
				value = float(raw)
		"color":
			expected = "a scene-linear [r, g, b], each >= 0"
			var v: Variant = ZoneSpec._vector(raw)
			if v != null and (v as Vector3).x >= 0.0 and v.y >= 0.0 and v.z >= 0.0:
				value = Color(v.x, v.y, v.z)
		"vector":
			expected = "[x, y, z], each > 0"
			var v: Variant = ZoneSpec._vector(raw)
			if v != null and (v as Vector3).x > 0.0 and v.y > 0.0 and v.z > 0.0:
				value = v
		"range", "unit_range":
			var unit := type == "unit_range"
			expected = "[min, max] with min < max" + (", both in [0, 1]" if unit else "")
			if unit:
				expected += " (the shader clamps into it, and GLSL clamp is undefined when min > max)"
			value = _range(raw, unit)
		"axis":
			expected = "one of X, Y, Z"
			if raw is String and PATTERN_AXES.has(raw):
				value = raw
		"plane":
			expected = "two distinct of X, Y, Z"
			if (
				raw is Array and (raw as Array).size() == 2 and PATTERN_AXES.has(raw[0])
				and PATTERN_AXES.has(raw[1]) and raw[0] != raw[1]
			):
				value = (raw as Array).duplicate()
		"name":
			expected = "a non-empty string"
			if raw is String and not (raw as String).is_empty():
				value = raw
		"noise":
			expected = "a noise object"
			value = _noise(raw, label, record_errors)
			if value != null:
				return value
	if value == null:
		record_errors.append("%s must be %s, got %s" % [label, expected, str(raw)])
	return value


static func _range(raw: Variant, unit: bool) -> Variant:
	if raw is not Array or (raw as Array).size() != 2:
		return null
	if not (ZoneSpec._is_number(raw[0]) and ZoneSpec._is_number(raw[1])) or raw[0] >= raw[1]:
		return null
	if unit and (raw[0] < 0.0 or raw[1] > 1.0):
		return null
	return Vector2(raw[0], raw[1])


## A Blender Noise Texture (fBM, normalised): every input stated, defaults included.
static func _noise(raw: Variant, label: String, record_errors: Array[String]) -> Variant:
	if raw is not Dictionary:
		return null
	var before := record_errors.size()
	_check_keys(raw, NOISE_KEYS, record_errors, label + " ")
	if record_errors.size() > before:
		return {}
	var noise := {
		"scale": _typed(raw["scale"], "positive", label + " scale", record_errors),
		"detail": _typed(raw["detail"], "non_negative", label + " detail", record_errors),
		"roughness": _typed(raw["roughness"], "unit", label + " roughness", record_errors),
		"lacunarity": _typed(raw["lacunarity"], "positive", label + " lacunarity", record_errors),
		"distortion": _typed(
			raw["distortion"], "non_negative", label + " distortion", record_errors
		),
	}
	if noise["detail"] is float and noise["detail"] > NOISE_DETAIL_MAX:
		record_errors.append(
			"%s detail %s exceeds Blender's %s" % [label, noise["detail"], NOISE_DETAIL_MAX]
		)
	return noise
