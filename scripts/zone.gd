@abstract
class_name Zone
extends Course
## A Blender-exported place (issue #23): the art from its glb, the colliders and the line from its
## sidecar (`ZoneSpec`). The exporter already wrote both in the Godot frame, so the zone root
## stays identity.
##
## A v2 sidecar (issue #24) also states the materials: each art surface and each redrawn box wears
## the pattern material of its record; `ZoneFade` adds the lamps and plays the per-loop fade. A v1
## place keeps the materials its glb imported and has neither.
##
## Built children: `Art` (the glb), `PLAY/<box name>` (one `StaticBody3D` per sidecar box, `Col`
## a `BoxShape3D`; eroding boxes carry the erodable-platform contract, lip boxes join
## `Player.NO_RIDE_GROUP`), `CoursePath` and, on v2, `Lamps`. The scene supplies the rest of the
## `Course` contract: `Player`, `VoidWall`, `SwallowDirector`, `WorldEnvironment`. The door is a
## progress threshold on the line (`door_progress`), no box.
##
## Everything is built in `_init`: `Course` resolves `$CoursePath` before any `_ready` body runs,
## and a place's identity is its subclass's constants because `_spec` is built before any
## exported property could be set.

const ART_NODE := "Art"
const PLAY_NODE := "PLAY"
const PATH_NODE := "CoursePath"
const COL_NODE := "Col"
const MESH_NODE := "Mesh"
const LAMPS_NODE := "Lamps"
const UNDRAWN_SHADER := "res://shaders/undrawn.gdshader"

## Parsed ONCE, by `_parse_zone()` from the subclass's `_build_spec()` — which `Course` runs in a
## member initializer, before this class's own. So this member must carry NO initializer: GDScript
## would run it after `_build_spec()` and reset the parsed spec to null.
var _zone: ZoneSpec
## Null on a v1 place, and on a v2 one whose fade or materials are defective: `validate()` reports it.
var _fade: ZoneFade


## The sidecar this place is built from (`data/course/0N-<place>.json`).
@abstract func _sidecar_path() -> String
## The place's art: the exported glb, or any scene with the same `PLAY/<object>` layout.
@abstract func _art_path() -> String


## A place's `CourseSpec`: the parsed sidecar's line plus the place's own scene, declarations,
## void start and audit baseline. Sidecar defects ride along as `load_errors`, so `validate()`
## fails on them.
static func spec_for(
	zone: ZoneSpec, declarations_path: String, scene_path: String, void_start: float,
	baseline: Array[String]
) -> CourseSpec:
	var spec := zone.course_spec()
	spec.scene_path = scene_path
	spec.declarations_path = declarations_path
	spec.void_start = void_start
	spec.baseline = baseline
	return spec


## For the subclass's `_build_spec()`: parses the sidecar + declarations and keeps the result for
## the build in `_init`.
func _parse_zone(declarations_path: String) -> ZoneSpec:
	_zone = ZoneSpec.load_files(_sidecar_path(), declarations_path)
	return _zone


func _init() -> void:
	if _zone == null:
		push_error(
			"%s: _build_spec() must parse through _parse_zone()" % get_script().resource_path
		)
		_parse_zone(_spec.declarations_path)
	# Empty on a v2 sidecar with a defective frame: `validate()` reports it, and the place keeps the
	# materials its glb imported.
	var patterns := {}
	if _is_v2():
		patterns = PatternMaterial.build_all(_zone.materials)
	var imported := _build_art(patterns)
	_build_play(imported, patterns)
	_build_path()
	if _is_v2() and _zone.fade.errors.is_empty() and not patterns.is_empty():
		_build_fade(patterns)


func _ready() -> void:
	if _fade and not _zone.fade.lights.is_empty():
		_light_by_own_lamps()
	super._ready()
	# The spawn is no marker: progress stays unseeded, and the first frame seeds it from a search
	# of the whole line at the spawn.
	_player.teleport(_zone.spawn, course_direction_at(0.0))


func _is_v2() -> bool:
	return _zone.version == 2


## The loop's erosion and fog, then its fade.
func apply_erosion() -> void:
	super.apply_erosion()
	if _fade:
		_fade.apply(loop_logic.loop_count)


## Roles come from the sidecar, spans from the declarations file — `ZoneSpec` merges them.
func audit_manifest() -> Variant:
	return _zone.manifest()


## Instances the art and strips the meshes of eroding PLAY objects: a glb mesh is the loop-0
## shape and would stay that size while its colliders shrink. Returns each stripped object's
## imported material, which a v1 place's replacement box meshes wear.
func _build_art(patterns: Dictionary) -> Dictionary:
	var imported := {}
	var packed := load(_art_path()) as PackedScene
	if packed == null:
		push_error("%s: art %s did not load" % [name, _art_path()])
		return imported
	var art := packed.instantiate()
	art.name = ART_NODE
	add_child(art)
	var play := art.find_child(PLAY_NODE, true, false)
	for object in _zone.eroding_objects():
		var found := _named(_nodes_in(play), object)
		var mesh := (found[0] if found else null) as MeshInstance3D
		if mesh == null:
			push_error("%s: eroding object %s has no mesh under the art's PLAY" % [name, object])
			continue
		imported[object] = mesh.get_active_material(0)
		mesh.free()
	if _is_v2():
		_dress_art(art, patterns)
	return imported


## Puts the pattern material named by each surface's imported material over that surface, per node,
## because the imported mesh is a cached resource other instances share. A surface it cannot match
## keeps what it imported; a `NO_RECORD` surface is not drawn.
func _dress_art(art: Node, patterns: Dictionary) -> void:
	for node in art.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		var undrawn := 0
		for i in mesh.get_surface_override_material_count():
			var material := mesh.get_active_material(i)
			var material_name := material.resource_name if material else ""
			if MaterialSpec.NO_RECORD.has(material_name):
				undrawn += 1
				mesh.set_surface_override_material(i, _undrawn_material())
			elif not patterns.is_empty():
				mesh.set_surface_override_material(
					i, _pattern_for(material_name, mesh.name, patterns)
				)
		if undrawn > 0 and undrawn == mesh.get_surface_override_material_count():
			mesh.hide()


static func _undrawn_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load(UNDRAWN_SHADER) as Shader
	return material


## The pattern material called `material_name`, or null once reported: `wearer` would otherwise be
## drawn wrong in silence.
func _pattern_for(material_name: Variant, wearer: String, patterns: Dictionary) -> Material:
	if not patterns.has(material_name):
		push_error(
			"%s: %s wears material \"%s\", which has no sidecar record"
			% [_zone.place, wearer, material_name]
		)
	return patterns.get(material_name)


func _build_play(imported: Dictionary, patterns: Dictionary) -> void:
	var play := Node3D.new()
	play.name = PLAY_NODE
	add_child(play)
	for box in _zone.boxes:
		var body := StaticBody3D.new()
		body.name = box["name"]
		body.position = box["center"]
		var col := CollisionShape3D.new()
		col.name = COL_NODE
		var shape := BoxShape3D.new()
		shape.size = box["size"]
		col.shape = shape
		body.add_child(col)
		var erode: Dictionary = box["erode"]
		# A stripped object's boxes are drawn here; every other box is drawn by its art. An eroding
		# box always gets its Mesh — the erodable contract needs one even if the art failed.
		if imported.has(box["object"]) or not erode.is_empty():
			var mesh_node := MeshInstance3D.new()
			mesh_node.name = MESH_NODE
			var mesh := BoxMesh.new()
			mesh.size = box["size"]
			if not _is_v2() or patterns.is_empty():
				mesh.material = imported.get(box["object"])
			else:
				mesh.material = _pattern_for(box[ZoneSpec.MATERIAL_KEY], box["name"], patterns)
			mesh_node.mesh = mesh
			body.add_child(mesh_node)
		if not erode.is_empty():
			body.add_to_group(EROSION_GROUP)
			body.set_meta("erode_axis", erode["axis"])
			body.set_meta("erode_min", erode["min"])
			body.set_meta("erode_anchor", erode["anchor"])
		# A chasm or barrier lip (#26): its side face must never carry a wall ride over its gap.
		if not box["ride"]:
			body.add_to_group(Player.NO_RIDE_GROUP)
		play.add_child(body)


func _build_path() -> void:
	var path := Path3D.new()
	path.name = PATH_NODE
	var curve := Curve3D.new()
	for point in _zone.path:
		curve.add_point(point)
	path.curve = curve
	add_child(path)


func _build_fade(patterns: Dictionary) -> void:
	var room := AABB()
	for box in _zone.boxes:
		var bounds := AABB(box["center"] - box["size"] / 2.0, box["size"])
		room = room.merge(bounds) if room.has_volume() else bounds
	var drawn := _drawn_objects()
	_keep_footing(drawn)
	_fade = ZoneFade.new(_zone.fade, _zone.materials, patterns, drawn, room.size.length())
	_fade.name = LAMPS_NODE
	add_child(_fade)
	_cut_for_shadows()


## The meshes that draw each object the fade names: its art, or the boxes redrawn for a stripped one.
## An empty (a door's pivot) draws nothing and needs none, if its record asks nothing of it. An object
## the art lacks, has twice, or has as no mesh would sit out the fade in silence, so it is reported.
func _drawn_objects() -> Dictionary[String, Array]:
	var boxes: Dictionary[String, Array] = {}
	for box in _zone.boxes:
		var mesh := get_node_or_null("%s/%s/%s" % [PLAY_NODE, box["name"], MESH_NODE])
		if mesh:
			boxes.get_or_add(box["object"], []).append(mesh)
	var in_art := _nodes_in(get_node_or_null(ART_NODE))
	var drawn: Dictionary[String, Array] = {}
	for record in _zone.fade.nodes:
		var object: String = record["name"]
		var found := _named(in_art, object)
		if boxes.has(object):
			drawn[object] = boxes[object]
		elif found.is_empty():
			push_error("%s: the fade names %s, which the art lacks" % [name, object])
		elif found.size() > 1:
			push_error(
				"%s: the fade names %s, which the art has %d of" % [name, object, found.size()]
			)
		elif found[0] is MeshInstance3D:
			drawn[object] = found
		elif record["dominant"] or record["gone_at"] != null or record["light_r"] != null:
			push_error(
				"%s: the fade names %s, which the art has as a %s"
				% [name, object, found[0].get_class()]
			)
	return drawn


## Every node of `type` under `root`: none when `root` is missing, as with art that did not load.
static func _nodes_in(root: Node, type := "") -> Array[Node]:
	var none: Array[Node] = []
	return root.find_children("*", type, true, false) if root else none


## The nodes the import made of the Blender object `object`. find_child() would read a `*` or a `?`
## in the name as a wildcard.
static func _named(nodes: Array[Node], object: String) -> Array[Node]:
	var node_name := object.validate_node_name()
	var found: Array[Node] = []
	for node in nodes:
		if node.name == node_name:
			found.append(node)
	return found


## What a rider can stand on never opens, whatever the object's `solid` says: on a mesh with a
## collider the shader keeps whole each face that points up more than a wall ride allows. Loose
## scenery has no collider and opens on top too, as in Blender.
func _keep_footing(drawn: Dictionary[String, Array]) -> void:
	for box in _zone.boxes:
		for mesh: MeshInstance3D in drawn.get(box["object"], []):
			mesh.set_instance_shader_parameter("solid_above", WallrunLogic.RIDE_MAX_NORMAL_Y)


## A place with lamps of its own is lit by them, at Blender's exposure and tone curve. The scene's
## sun stands in for lamps nobody exported, and has no counterpart in Blender: a place without lamps
## keeps it, and the environment it was set up under. The ambient light stays either way, for the
## bounces Godot does not work out: the look kitchen's gives an unlit surface about what Cycles'
## bounces do.
func _light_by_own_lamps() -> void:
	_world_env.environment = _fade.own_environment(_world_env.environment)
	for sun: DirectionalLight3D in find_children("*", "DirectionalLight3D", true, false):
		sun.hide()


## Cuts the drawn faces an area lamp would otherwise light through (`MeshSplit`). A mesh that needs no
## cut stays the imported resource; without an area lamp none does.
func _cut_for_shadows() -> void:
	var lamps: Array[Vector3] = []
	for light in _zone.fade.lights:
		if light["kind"] == "area":
			lamps.append(light["position"])
	if lamps.is_empty():
		return
	for drawn: MeshInstance3D in _nodes_in(get_node_or_null(ART_NODE), "MeshInstance3D"):
		if drawn.visible:
			drawn.mesh = _cut_mesh(drawn.mesh, _place_of(drawn), lamps)
	for box in _zone.boxes:
		var redrawn := get_node_or_null("%s/%s/%s" % [PLAY_NODE, box["name"], MESH_NODE])
		if redrawn:
			var bounds := AABB(box["center"] - box["size"] / 2.0, box["size"])
			var cuts := MeshSplit.box_cuts(bounds, lamps)
			var mesh := (redrawn as MeshInstance3D).mesh as BoxMesh
			mesh.subdivide_width = cuts.x
			mesh.subdivide_height = cuts.y
			mesh.subdivide_depth = cuts.z


## The transform to the zone's frame, which is the world's: a node out of the tree has no global one.
func _place_of(node: Node3D) -> Transform3D:
	var place := node.transform
	var parent := node.get_parent_node_3d()
	while parent != null and parent != self:
		place = parent.transform * place
		parent = parent.get_parent_node_3d()
	return place


static func _cut_mesh(mesh: Mesh, place: Transform3D, lamps: Array[Vector3]) -> Mesh:
	var cut := ArrayMesh.new()
	var changed := false
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var pieces := MeshSplit.split(arrays, place, lamps)
		changed = changed or not is_same(pieces, arrays)
		cut.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, pieces)
		cut.surface_set_material(i, mesh.surface_get_material(i))
	return cut if changed else mesh
