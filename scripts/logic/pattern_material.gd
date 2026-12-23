class_name PatternMaterial
extends RefCounted
## A parsed v2 material record (`MaterialSpec`) -> the uniforms of `course_pattern.gdshaderinc`
## (issue #24): the builders' procedural pattern re-implemented in world space, plus the CC0
## detail slot (normal + roughness only, owner ruling #24).
##
## `uniforms()` always returns the FULL uniform set, so a material never inherits a value from the
## shader's defaults or from a previous kind; slots a kind does not use get neutral values. The
## detail textures are not mapped here: no CC0 set is imported yet (which set goes on which surface
## is open), and with both strengths at 0 the shader never samples them.
##
## Map only records of a `MaterialSpec` whose `errors` are empty: a defective frame leaves `axes`
## empty, and a defective record never reaches `materials`.

## Blended only where light passes through: it costs more, and is sorted by object.
const SHADERS := {
	"opaque": "res://shaders/course_pattern.gdshader",
	"glass": "res://shaders/course_glass.gdshader",
}
## `pattern_kind` values; the shader's `KIND_*` constants mirror them.
const PATTERN_IDS := {
	"plain": 0, "tiles": 1, "speckle": 2, "mottled": 3, "checker": 4, "stripes": 5, "pan_base": 6,
}
const ROUGH_NONE := 0
## `rough_kind` values beyond `ROUGH_NONE`.
const ROUGH_IDS := {"wiped": 1}
## Sampler uniforms bound by whoever owns the detail set's files, never by `uniforms()`.
const TEXTURE_UNIFORMS: Array[String] = ["detail_normal_map", "detail_roughness_map"]
const AXIS_IDS := {"X": 0, "Y": 1, "Z": 2}
const GODOT_AXES := {"x": Vector3.RIGHT, "y": Vector3.UP, "z": Vector3.BACK}
## Neutral noise for kinds without one: Blender's Noise Texture defaults.
const NEUTRAL_NOISE := {
	"scale": 5.0, "detail": 2.0, "roughness": 0.5, "lacunarity": 2.0, "distortion": 0.0,
}
const NEUTRAL_COLOR := Vector3.ZERO


static func uniforms(record: Dictionary, spec: MaterialSpec) -> Dictionary:
	var u := {
		"frame_origin": spec.origin,
		"frame_x": _frame_row(spec.axes[0]),
		"frame_y": _frame_row(spec.axes[1]),
		"frame_z": _frame_row(spec.axes[2]),
		"roughness": record["roughness"],
		"metallic": record["metallic"],
		"coat": record["coat"],
		"coat_roughness": record["coat_roughness"],
		"transmission": record["transmission"],
		"emission": record["emission"],
		"emission_color": _linear(record["emission_color"]),
	}
	u.merge(_pattern(record["pattern"]))
	u.merge(_roughness_pattern(record["roughness_pattern"]))
	var bump: Variant = record["bump"]
	u["bump_strength"] = bump["strength"] if bump != null else 0.0
	u["bump_distance"] = bump["distance_m"] if bump != null else 1.0
	var detail: Variant = record["detail"]
	u["detail_scale"] = detail["scale_m"] if detail != null else 1.0
	u["detail_normal_strength"] = detail["normal_strength"] if detail != null else 0.0
	u["detail_roughness_strength"] = detail["roughness_strength"] if detail != null else 0.0
	return u


static func build(record: Dictionary, spec: MaterialSpec) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	var kind := "glass" if record["transmission"] > 0.0 else "opaque"
	material.shader = load(SHADERS[kind]) as Shader
	var u := uniforms(record, spec)
	for name in u:
		material.set_shader_parameter(name, u[name])
	return material


## One material per record, by name, for every surface that wears it to share. Empty when the frame
## is defective: no record can be mapped without it.
static func build_all(spec: MaterialSpec) -> Dictionary:
	var built := {}
	if spec.axes.is_empty():
		return built
	for material_name in spec.materials:
		built[material_name] = build(spec.materials[material_name], spec)
	return built


## Pattern axis i reads `sign * (p - origin)[axis]`: a signed unit row of the frame matrix.
static func _frame_row(axis: String) -> Vector3:
	var row: Vector3 = GODOT_AXES[axis.trim_prefix("-")]
	return -row if axis.begins_with("-") else row


static func _pattern(pattern: Dictionary) -> Dictionary:
	var kind: String = pattern["kind"]
	var u := {
		"pattern_kind": PATTERN_IDS[kind],
		"color_a": NEUTRAL_COLOR, "color_b": NEUTRAL_COLOR, "color_c": NEUTRAL_COLOR,
		"tile_plane": Vector2i(0, 1), "tile_size": 1.0, "tile_mortar": 0.0,
		"tile_mortar_smooth": 0.0,
		"speckle_threshold": 0.0, "checker_size": 1.0,
		"stripe_axis": 0, "stripe_period": 1.0, "stripe_width": 0.0,
		"rings_scale": 1.0, "rings_distortion": 0.0, "heat_range": Vector2(0, 1),
	}
	u.merge(_noise("noise_", pattern.get("noise", NEUTRAL_NOISE)), true)
	match kind:
		"plain":
			u["color_a"] = _linear(pattern["color"])
		"tiles":
			var plane: Array = pattern["plane"]
			u["tile_plane"] = Vector2i(AXIS_IDS[plane[0]], AXIS_IDS[plane[1]])
			u["tile_size"] = pattern["size_m"]
			u["tile_mortar"] = pattern["mortar_m"]
			u["tile_mortar_smooth"] = pattern["mortar_smooth"]
			_colors(u, pattern, ["color_a", "color_b", "grout"])
		"speckle":
			u["speckle_threshold"] = pattern["threshold"]
			_colors(u, pattern, ["base", "fleck"])
		"mottled":
			_colors(u, pattern, ["base", "dark"])
		"checker":
			u["checker_size"] = pattern["size_m"]
			_colors(u, pattern, ["color_a", "color_b"])
		"stripes":
			u["stripe_axis"] = AXIS_IDS[pattern["axis"]]
			u["stripe_period"] = pattern["period_m"]
			u["stripe_width"] = pattern["width_m"]
			_colors(u, pattern, ["base", "stripe"])
		"pan_base":
			u["rings_scale"] = pattern["rings_scale"]
			u["rings_distortion"] = pattern["rings_distortion"]
			u["heat_range"] = Vector2(pattern["heat_from"], pattern["heat_to"])
			_colors(u, pattern, ["steel_a", "steel_b", "scorch"])
	return u


## The kind's colours, in order, onto the shader's generic `color_a/b/c` slots.
static func _colors(u: Dictionary, pattern: Dictionary, keys: Array[String]) -> void:
	var slots := ["color_a", "color_b", "color_c"]
	for i in keys.size():
		u[slots[i]] = _linear(pattern[keys[i]])


## A scene-linear colour as the shader must receive it. Godot converts a `Color` parameter from sRGB,
## with or without a `source_color` hint, which would darken every record. True of the renderers that
## shade in linear space, Forward+ (this project's) and Mobile; Compatibility is untested here.
static func _linear(color: Color) -> Vector3:
	return Vector3(color.r, color.g, color.b)


static func _roughness_pattern(pattern: Variant) -> Dictionary:
	var u := {
		"rough_kind": ROUGH_NONE, "rough_stretch": Vector3.ONE,
		"rough_from": Vector2(0, 1), "rough_to": Vector2(0, 1),
	}
	u.merge(_noise("rough_noise_", NEUTRAL_NOISE))
	if pattern == null:
		return u
	u["rough_kind"] = ROUGH_IDS[pattern["kind"]]
	u["rough_stretch"] = pattern["stretch"]
	u["rough_from"] = pattern["from"]
	u["rough_to"] = pattern["to"]
	u.merge(_noise("rough_noise_", pattern["noise"]), true)
	return u


static func _noise(prefix: String, noise: Dictionary) -> Dictionary:
	var u := {}
	for key in MaterialSpec.NOISE_KEYS:
		u[prefix + key] = noise[key]
	return u
