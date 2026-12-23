class_name ZoneSpec
extends RefCounted
## Sidecar v1/v2 -> box specs and course-spec values for a Blender-exported zone (issue #23).
##
## The sidecar (`data/course/0N-<place>.json`) is written by `art/course/build/export.py`, already
## in the Godot frame: every PLAY box with its role, erosion and ride flag, the racing line, spawn,
## markers, door, fall plane and fall depth. The declarations file
## (`0N-<place>.declarations.json`) is hand-authored: span verbs, floors, landing bands and
## non-role surface keys, keyed by box name.
##
## Every defect is returned in `errors` and nothing is defaulted: a box that fails validation is
## dropped AND reported, because a silently dropped box is a hole in the course no later gate sees.
##
## v2 (issue #24) adds `pattern_frame` + `materials` (parsed by `MaterialSpec`) and a `material`
## on every box: the Blender material on its faces, or `null` for a box never drawn from its record
## (an explicit collider), plus `lights`, `nodes` and `fade` (parsed by `FadeSpec`). A v1 sidecar
## loads exactly as before and may carry none of them.

const VERSIONS: Array[int] = [1, 2]
const FRAME := "godot"
## −1 pins the low edge, 0 the centre, +1 the high edge.
const ERODE_ANCHORS: Array[float] = [-1.0, 0.0, 1.0]
## Roles no rider stands on: the exporter's `NOT_RIDDEN`. Their sides still carry a wall ride, unless
## `ride` is false.
const NOT_RIDDEN: Array[String] = ["ride_wall", "prop", "ceiling"]
const BOX_KEYS: Array[String] = ["name", "object", "role", "center", "size", "solid"]
## Top-level keys every sidecar states. `door_progress` is not here: a place with no line has none.
const SIDECAR_KEYS: Array[String] = [
	"place", "boxes", "path", "spawn", "markers", "fall_y", "fall_depth"
]
const DECLARATION_KEYS: Array[String] = ["spans", "surfaces", "floors", "landing_bands"]
## Top-level keys v2 adds; every v2 sidecar states them and no v1 sidecar may.
const V2_KEYS: Array[String] = ["pattern_frame", "materials", "lights", "nodes", "fade", "glare"]
## v2 box key: a material name, or null for a box never drawn from its record.
const MATERIAL_KEY := "material"

## The sidecar's version, 0 when it states none this script knows.
var version := 0
var place := ""
## `{name, object, role, center: Vector3, size: Vector3, solid: bool, erode, ride: bool}` — `erode`
## is `{}` for a box that never erodes, else `{axis: int, min: float, anchor: float}`; `ride` is
## false for a chasm or barrier lip (`"ride": false` in the sidecar, #26), whose side face a wall
## ride may never use, and true when the sidecar says nothing.
var boxes: Array[Dictionary] = []
var path: Array[Vector3] = []
var spawn := Vector3.ZERO
var markers: Array[float] = []
var door_progress := 0.0
var fall_y := 0.0
## More than this far under the line is a fall (`CourseSpec.fall_depth`, #26). The exporter writes
## it beside the `fall_y` it derives from the same margin, so the two can never drift apart.
var fall_depth := 0.0
## False when the sidecar states "no line" (`path: []`, `markers: []`, no door) — a place that
## cannot be ridden as a course yet, like the school today.
var has_line := false
## v2 only; null for a v1 sidecar, which has no materials block.
var materials: MaterialSpec = null
## v2 only: the lamps, the per-node fade props and the fade's numbers.
var fade: FadeSpec = null
var errors: Array[String] = []

var _declarations := {"spans": {}, "surfaces": {}, "floors": {}, "landing_bands": []}


static func parse(sidecar: Variant, declarations: Variant) -> ZoneSpec:
	var spec := ZoneSpec.new()
	if sidecar is not Dictionary:
		spec.errors.append("sidecar must be a JSON object, got %s" % type_string(typeof(sidecar)))
	else:
		spec._parse_sidecar(sidecar)
	if declarations is not Dictionary:
		spec.errors.append(
			"declarations must be a JSON object, got %s" % type_string(typeof(declarations))
		)
	else:
		spec._parse_declarations(declarations)
	return spec


static func load_files(sidecar_path: String, declarations_path: String) -> ZoneSpec:
	var load_errors: Array[String] = []
	var sidecar: Variant = _read_json(sidecar_path, load_errors)
	var declarations: Variant = _read_json(declarations_path, load_errors)
	if not load_errors.is_empty():
		var failed := ZoneSpec.new()
		failed.errors = load_errors
		return failed
	return parse(sidecar, declarations)


## The PLAY objects Godot must draw from box records: the glb mesh of an eroding object shows the
## loop-0 shape forever, so the Zone strips it and draws every one of its boxes instead.
func eroding_objects() -> Array[String]:
	var objects: Array[String] = []
	for box in boxes:
		if not (box["erode"] as Dictionary).is_empty() and not objects.has(str(box["object"])):
			objects.append(str(box["object"]))
	return objects


## The course-law audit's manifest: the declarations file with every box's role filled in from
## the sidecar, the one source of roles.
func manifest() -> Dictionary:
	var surfaces := {}
	var declared: Dictionary = _declarations["surfaces"]
	for box in boxes:
		var surface: Dictionary = (declared.get(box["name"], {}) as Dictionary).duplicate()
		surface["role"] = box["role"]
		surfaces[box["name"]] = surface
	return {
		"spans": _declarations["spans"],
		"surfaces": surfaces,
		"floors": _declarations["floors"],
		"landing_bands": _declarations["landing_bands"],
	}


## The sidecar's share of a `CourseSpec`; the place supplies the scene, the declarations path, the
## void start and the audit baseline. Parse errors ride along as `load_errors`.
func course_spec() -> CourseSpec:
	var spec := CourseSpec.new()
	spec.markers = markers.duplicate()
	spec.door_progress = door_progress
	spec.fall_y = fall_y
	spec.fall_depth = fall_depth
	spec.load_errors = errors.duplicate()
	return spec


# --- sidecar ---------------------------------------------------------------------------------


func _parse_sidecar(sidecar: Dictionary) -> void:
	var stated: Variant = sidecar.get("version")
	if not _is_number(stated) or float(stated) != int(stated) or int(stated) not in VERSIONS:
		errors.append(
			"sidecar version must be one of %s, got %s" % [str(VERSIONS), str(stated)]
		)
	else:
		version = int(stated)
	var v2 := version == 2
	if str(sidecar.get("frame", "")) != FRAME:
		errors.append("sidecar frame must be \"%s\", got %s" % [FRAME, str(sidecar.get("frame"))])
	for key in SIDECAR_KEYS:
		if not sidecar.has(key):
			errors.append("sidecar is missing \"%s\" — no key is defaulted" % key)
	place = str(sidecar.get("place", ""))
	_parse_v2_blocks(sidecar, v2)

	if sidecar.has("boxes"):
		_parse_boxes(sidecar["boxes"], v2)
	if sidecar.has("spawn"):
		var at: Variant = _vector(sidecar["spawn"])
		if at == null:
			errors.append("spawn must be [x, y, z], got %s" % str(sidecar["spawn"]))
		else:
			spawn = at
	if sidecar.has("fall_y"):
		if not _is_number(sidecar["fall_y"]):
			errors.append("fall_y must be a number, got %s" % str(sidecar["fall_y"]))
		else:
			fall_y = float(sidecar["fall_y"])
	if sidecar.has("fall_depth"):
		if not _is_number(sidecar["fall_depth"]) or float(sidecar["fall_depth"]) <= 0.0:
			errors.append("fall_depth must be a number > 0, got %s" % str(sidecar["fall_depth"]))
		else:
			fall_depth = float(sidecar["fall_depth"])
	if sidecar.has("path") and sidecar.has("markers"):
		_parse_line(sidecar)


## A line is all-or-nothing: path + markers + door, or the explicit "no line" of `path: []`,
## `markers: []` and no door. Anything in between is a half-exported place.
func _parse_line(sidecar: Dictionary) -> void:
	var raw_path: Variant = sidecar["path"]
	var raw_markers: Variant = sidecar["markers"]
	if raw_path is not Array or raw_markers is not Array:
		errors.append("path and markers must be arrays")
		return
	if (raw_path as Array).is_empty() and (raw_markers as Array).is_empty():
		if sidecar.has("door_progress"):
			errors.append("door_progress on a place with no line (empty path and markers)")
		return
	if (raw_path as Array).is_empty() or (raw_markers as Array).is_empty():
		errors.append(
			"path has %d points but markers has %d — a line needs both, \"no line\" neither"
			% [(raw_path as Array).size(), (raw_markers as Array).size()]
		)
		return

	has_line = true
	if (raw_path as Array).size() < 2:
		errors.append("path needs at least 2 points, got %d" % (raw_path as Array).size())
	for point in raw_path as Array:
		var at: Variant = _vector(point)
		if at == null:
			errors.append("path point must be [x, y, z], got %s" % str(point))
		else:
			path.append(at)
	for marker in raw_markers as Array:
		if not _is_number(marker):
			errors.append("marker must be a number, got %s" % str(marker))
		else:
			markers.append(float(marker))
	if not sidecar.has("door_progress"):
		errors.append("door_progress missing on a place with a line — the lap needs its door")
	elif not _is_number(sidecar["door_progress"]):
		errors.append("door_progress must be a number, got %s" % str(sidecar["door_progress"]))
	else:
		door_progress = float(sidecar["door_progress"])


## v2 parses its materials and fade blocks (each defect names its record and joins `errors`); v1
## must carry neither.
func _parse_v2_blocks(sidecar: Dictionary, v2: bool) -> void:
	for key in V2_KEYS:
		if v2 and not sidecar.has(key):
			errors.append("v2 sidecar is missing \"%s\" — no key is defaulted" % key)
		elif not v2 and sidecar.has(key):
			errors.append("\"%s\" on a v1 sidecar — it arrived in v2 (issue #24)" % key)
	if v2:
		# A missing block reaches its parser as null, so its error is listed beside the other
		# blocks' own defects instead of hiding them.
		materials = MaterialSpec.parse(sidecar.get("materials"), sidecar.get("pattern_frame"))
		errors.append_array(materials.errors)
		fade = FadeSpec.parse(
			sidecar.get("lights"), sidecar.get("nodes"), sidecar.get("fade"), sidecar.get("glare")
		)
		errors.append_array(fade.errors)


func _parse_boxes(raw: Variant, v2: bool) -> void:
	if raw is not Array:
		errors.append("boxes must be an array")
		return
	var seen := {}
	for i in (raw as Array).size():
		var entry: Variant = raw[i]
		var label := "box %d" % i
		if entry is Dictionary and entry.get("name") is String:
			label = entry["name"]
		var box_errors: Array[String] = []
		var box := _parse_box(entry, box_errors, v2)
		if box_errors.is_empty() and seen.has(box["name"]):
			box_errors.append("duplicate box name")
		for e in box_errors:
			errors.append("%s: %s" % [label, e])
		if box_errors.is_empty():
			seen[box["name"]] = true
			boxes.append(box)
	if v2:
		_check_redrawn_materials()
		_check_glass()
		_check_solid()


## Issue #24: a stripped object's non-eroding boxes are redrawn too, so none may lack a material.
## An eroding box's own null is `_check_material`'s to report.
func _check_redrawn_materials() -> void:
	var stripped := eroding_objects()
	for box in boxes:
		if box[MATERIAL_KEY] == null and stripped.has(str(box["object"])):
			errors.append(
				"%s: material cannot be null: %s erodes, so Godot redraws every box of it"
				% [box["name"], box["object"]]
			)


## Glass draws see-through, and nothing a rider can stand on or ride may. A hand-laid box (null) names
## no material: the exporter, which sees the mesh it stands in for, refuses that one.
func _check_glass() -> void:
	for box in boxes:
		var worn: Variant = box[MATERIAL_KEY]
		if worn != null and materials.materials[worn]["transmission"] > 0.0:
			errors.append(
				"%s: wears %s, which is glass, and a rider must see what stops them"
				% [box["name"], worn]
			)


## No hole may open where a rider gets a foot or a ride. `Zone` keeps every upward face of an object
## with a box whole, so what is left to refuse is a side a rider could ride: only a prop or a ceiling
## with `ride: false` may be non-solid. And no object with a box may go, whatever it is: its collider
## would stay, invisible.
func _check_solid() -> void:
	var nodes := {}
	for node in fade.nodes if fade else []:
		nodes[node["name"]] = node
	for box in boxes:
		var ridden: bool = box["ride"] or not NOT_RIDDEN.has(box["role"])
		if ridden and not box["solid"]:
			errors.append(
				"%s: must be solid: a rider can use a %s%s, and the fade would open holes in its sides"
				% [box["name"], box["role"], "" if box["ride"] else " with ride false"]
			)
		if fade == null or not fade.errors.is_empty():
			continue  # the fade's own defects are listed; its records may be missing for them
		var node: Dictionary = nodes.get(box["object"], {})
		if node.is_empty():
			errors.append("%s: its object %s has no node record" % [box["name"], box["object"]])
			continue
		if node["solid"] != box["solid"]:
			errors.append(
				"%s: solid is %s, but its object %s says %s"
				% [box["name"], box["solid"], box["object"], node["solid"]]
			)
		if node["gone_at"] != null:
			errors.append(
				"%s: its object %s is gone at loop %d, and its collider would stay, invisible"
				% [box["name"], box["object"], node["gone_at"]]
			)


func _parse_box(entry: Variant, box_errors: Array[String], v2: bool) -> Dictionary:
	if entry is not Dictionary:
		box_errors.append("not a JSON object")
		return {}
	var raw: Dictionary = entry
	for key in BOX_KEYS:
		if not raw.has(key):
			box_errors.append("missing \"%s\"" % key)
	if v2 and not raw.has(MATERIAL_KEY):
		box_errors.append("missing \"%s\" (a v2 box names its material, or null)" % MATERIAL_KEY)
	elif not v2 and raw.has(MATERIAL_KEY):
		box_errors.append("\"%s\" on a v1 box — materials arrived in v2 (issue #24)" % MATERIAL_KEY)
	if not box_errors.is_empty():
		return {}

	# The name becomes the body's node name, and the audit resolves roles by node name: a name
	# Godot would rewrite (Blender's "Cube.001") would silently lose its role.
	var box_name := str(raw["name"])
	if box_name.is_empty() or box_name.validate_node_name() != box_name:
		box_errors.append("name \"%s\" is not a valid Godot node name" % box_name)
	var role := str(raw["role"])
	if not CourseDecl.ROLES.has(role):
		box_errors.append("unknown role \"%s\"" % role)
	var center: Variant = _vector(raw["center"])
	if center == null:
		box_errors.append("center must be [x, y, z], got %s" % str(raw["center"]))
	var size: Variant = _vector(raw["size"])
	if size == null:
		box_errors.append("size must be [x, y, z], got %s" % str(raw["size"]))
	elif (size as Vector3).x <= 0.0 or (size as Vector3).y <= 0.0 or (size as Vector3).z <= 0.0:
		box_errors.append("size must be positive on every axis, got %s" % str(size))
	if raw["solid"] is not bool:
		box_errors.append("solid must be true or false, got %s" % str(raw["solid"]))

	var erode := {}
	if raw.has("erode"):
		erode = _parse_erode(raw["erode"], role, size, box_errors)
	if v2:
		_check_material(raw[MATERIAL_KEY], erode, box_errors)
	var ride := true
	if raw.has("ride"):
		if raw["ride"] is not bool:
			box_errors.append("ride must be true or false, got %s" % str(raw["ride"]))
		else:
			ride = raw["ride"]
			if not ride and role == "ride_wall":
				box_errors.append("a ride_wall tagged ride: false — a ride wall exists to be ridden")
	if not box_errors.is_empty():
		return {}
	var box := {
		"name": box_name,
		"object": str(raw["object"]),
		"role": role,
		"center": center,
		"size": size,
		"solid": raw["solid"],
		"erode": erode,
		"ride": ride,
	}
	if v2:
		box[MATERIAL_KEY] = raw[MATERIAL_KEY]
	return box


## Issue #24: an unknown material fails loudly. A null material is legal only on a box Godot
## never draws from its record — an eroding box is always redrawn, so it must name one.
func _check_material(material: Variant, erode: Dictionary, box_errors: Array[String]) -> void:
	if material == null:
		if not erode.is_empty():
			box_errors.append("an eroding box is redrawn by Godot, so its material cannot be null")
	elif material is not String:
		box_errors.append("material must be a name or null, got %s" % str(material))
	elif materials == null or not materials.has(material):
		box_errors.append("unknown material \"%s\" (not in the sidecar's materials)" % material)


func _parse_erode(
	raw: Variant, role: String, size: Variant, box_errors: Array[String]
) -> Dictionary:
	if raw is not Dictionary:
		box_errors.append("erode must be {axis, min, anchor}")
		return {}
	var erode: Dictionary = raw
	if not CourseDecl.erodable_legal_for_role(role):
		box_errors.append(
			"role \"%s\" erodes — only \"%s\" may erode (issue #12)"
			% [role, CourseDecl.EROD_ROLE]
		)
	var axis: Variant = erode.get("axis")
	if not _is_number(axis) or float(axis) not in [0.0, 2.0]:
		# The erodable-platform contract (repo CLAUDE.md): `erode_axis` 0 = x, 2 = z.
		box_errors.append("erode axis must be 0 (x) or 2 (z), got %s" % str(axis))
		return {}
	var anchor: Variant = erode.get("anchor")
	var anchor_ok := _is_number(anchor) and ERODE_ANCHORS.has(float(anchor))
	if not anchor_ok:
		box_errors.append("erode anchor must be -1, 0 or 1, got %s" % str(anchor))
	var min_size: Variant = erode.get("min")
	var min_ok := _is_number(min_size)
	if not min_ok:
		box_errors.append("erode min must be a number, got %s" % str(min_size))
	elif size != null and (min_size <= 0.0 or min_size > (size as Vector3)[int(axis)]):
		box_errors.append(
			"erode min %s must lie in (0, %s], the box's size on its axis"
			% [str(min_size), str((size as Vector3)[int(axis)])]
		)
	if not (anchor_ok and min_ok):
		return {}
	return {"axis": int(axis), "min": float(min_size), "anchor": float(anchor)}


# --- declarations ----------------------------------------------------------------------------


func _parse_declarations(raw: Dictionary) -> void:
	var names := {}
	for box in boxes:
		names[box["name"]] = true
	for key in raw:
		if not DECLARATION_KEYS.has(str(key)):
			errors.append("declarations: unknown key \"%s\" (known: %s)" % [
				key, ", ".join(DECLARATION_KEYS)
			])
	for key in DECLARATION_KEYS:
		if raw.has(key):
			var expected := TYPE_ARRAY if key == "landing_bands" else TYPE_DICTIONARY
			if typeof(raw[key]) != expected:
				errors.append("declarations: \"%s\" has the wrong type" % key)
	# Every entry is type-checked before it is read, and only well-formed entries reach the
	# manifest: the audit casts them without looking.
	_declarations["spans"] = _parse_spans(_section(raw, "spans", {}), names)
	_declarations["surfaces"] = _parse_surfaces(_section(raw, "surfaces", {}), names)
	_declarations["floors"] = _parse_floors(_section(raw, "floors", {}), names)
	var bands: Array = []
	for i in (_section(raw, "landing_bands", []) as Array).size():
		var band: Variant = raw["landing_bands"][i]
		if band is Dictionary:
			bands.append(band)
		else:
			errors.append("declarations: landing band %d is not an object" % i)
	_declarations["landing_bands"] = bands


## The section if it has the expected container type, else the empty default (already reported).
static func _section(raw: Dictionary, key: String, empty: Variant) -> Variant:
	var value: Variant = raw.get(key, empty)
	return value if typeof(value) == typeof(empty) else empty


func _parse_spans(raw: Dictionary, names: Dictionary) -> Dictionary:
	var spans := {}
	for span_id in raw:
		if raw[span_id] is not Dictionary:
			errors.append("declarations: span \"%s\" is not an object" % span_id)
			continue
		for end in str(span_id).split(">"):
			if not names.has(end):
				errors.append("declarations: span \"%s\" names unknown box \"%s\"" % [span_id, end])
		spans[span_id] = raw[span_id]
	return spans


func _parse_surfaces(raw: Dictionary, names: Dictionary) -> Dictionary:
	var surfaces := {}
	for surface_name in raw:
		if not names.has(surface_name):
			errors.append("declarations: surface \"%s\" is not a sidecar box" % surface_name)
		elif raw[surface_name] is not Dictionary:
			errors.append("declarations: surface \"%s\" is not an object" % surface_name)
		elif (raw[surface_name] as Dictionary).has("role"):
			errors.append(
				"declarations: %s declares a role — roles come only from the sidecar"
				% surface_name
			)
		else:
			surfaces[surface_name] = raw[surface_name]
	return surfaces


func _parse_floors(raw: Dictionary, names: Dictionary) -> Dictionary:
	var floors := {}
	for floor_id in raw:
		if raw[floor_id] is not Dictionary:
			errors.append("declarations: floor \"%s\" is not an object of lanes" % floor_id)
			continue
		var lanes := {}
		for lane_id in raw[floor_id] as Dictionary:
			var tiles: Variant = raw[floor_id][lane_id]
			if tiles is not Array:
				errors.append(
					"declarations: floor \"%s\" lane \"%s\" is not a list of boxes"
					% [floor_id, lane_id]
				)
				continue
			for tile in tiles as Array:
				if not names.has(str(tile)):
					errors.append(
						"declarations: floor %s lane %s names unknown box \"%s\""
						% [floor_id, lane_id, tile]
					)
			lanes[lane_id] = tiles
		if not lanes.is_empty():
			floors[floor_id] = lanes
	return floors


# --- shared ----------------------------------------------------------------------------------


static func _vector(raw: Variant) -> Variant:
	if raw is not Array or (raw as Array).size() != 3:
		return null
	for v in raw as Array:
		if not _is_number(v):
			return null
	return Vector3(raw[0], raw[1], raw[2])


## JSON numbers parse as float; GDScript literals in tests are int. Both are numbers.
## A finite one: JSON's 1e999 parses to infinity.
static func _is_number(v: Variant) -> bool:
	return v is int or (v is float and is_finite(v))


static func _read_json(file_path: String, load_errors: Array[String]) -> Variant:
	if not FileAccess.file_exists(file_path):
		load_errors.append("%s: no such file" % file_path)
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file_path)) != OK:
		load_errors.append(
			"%s:%d: %s" % [file_path, json.get_error_line(), json.get_error_message()]
		)
		return null
	return json.data
