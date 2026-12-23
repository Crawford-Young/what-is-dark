extends SceneTree
## `just shader-check`: holds the shader half of the per-loop fade (issue #24) to Blender. Draws
## `loop_fade.gdshaderinc` and `blender_noise.gdshaderinc` at the points of
## `tests/fixtures/zone/fade_reference.json`, one pixel a point, and compares every output with what
## Cycles worked out from the node group itself; then compares the share of a wall under each loop's
## hole threshold, and `bounce.gdshaderinc` and `course_glass.gdshader` with light worked out by hand.
## Then the course shader itself (`PatternMaterial`'s): a glowing box's faces, drawn at the plateau,
## must show the holes and the glow the checked fade gives those same points, and stay whole where a
## rider can stand; and the look kitchen's window sill must have no hole in its top. Last, a place left
## at any loop, and the whole run, must raise no engine error. Exits 1 on any miss, and prints how
## much it looked at.
##
## Needs a renderer (a display, or xvfb and a software Vulkan), so it is no part of `just test`.

const REFERENCE := "res://tests/fixtures/zone/fade_reference.json"
## The viewport holds 16-bit floats: about 0.001 at 1..2, 0.002 at 2..4 and 0.004 at 4..8.
const TOLERANCE := 0.004
## The share of the wall under a threshold: the two renders sample different points of a pixel.
const COVER_TOLERANCE := 0.004
const LOOK_SIDECAR := "res://data/course/02-kitchen-look.json"
const LOOK_DECLARATIONS := "res://data/course/02-kitchen-look.declarations.json"
const LOOK_SCENE := "res://scenes/kitchen_look.tscn"
## Two lamps, and a rug under them that is gone from loop 3.
const LAMP_SCENE := "res://tests/fixtures/zone/fixture_zone_v2.tscn"
## A practical glow, so the plateau dims it and no lamp is needed to see it.
const GLOW_RECORD := "HoodBulb"
const FACE_CENTER := Vector3(0.0, 1.0, -36.5)
const FACE_SPAN := 6.0
const FACE_PIXELS := 64
## Holes a pixel off at their rims, of the pixels drawn: the two draws round a point differently.
const FACE_TOLERANCE := 0.01
## The faces drawn, by the angle their normal makes with the horizon. `keep` is what Zone sets on an
## object with a collider, `whole` whether no hole may show.
const FACES: Array[Dictionary] = [
	{"what": "scenery, side", "up": 0.0, "keep": false, "whole": false},
	{"what": "scenery, top", "up": 90.0, "keep": false, "whole": false},
	{"what": "collider, side", "up": 0.0, "keep": true, "whole": false},
	{"what": "collider, underside", "up": -90.0, "keep": true, "whole": false},
	{"what": "collider, 10 degrees up", "up": 10.0, "keep": true, "whole": false},
	{"what": "collider, 13 degrees up", "up": 13.0, "keep": true, "whole": true},
	{"what": "collider, 52 degrees up", "up": 52.0, "keep": true, "whole": true},
	{"what": "collider, top", "up": 90.0, "keep": true, "whole": true},
]
const GLINT_TOLERANCE := 0.15
const OUTPUTS := {"color": "vec4(c, 1.0)", "rest": "vec4(a, g, 0.0, 1.0)"}
const CODE := """shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "res://shaders/blender_noise.gdshaderinc"
#include "res://shaders/loop_fade.gdshaderinc"
uniform sampler2D points : filter_nearest;
uniform vec3 color_in;
uniform float glow_in;
uniform float solid_in;
uniform float dead_in;
uniform float gain_in;
void fragment() {
	vec3 p = texelFetch(points, ivec2(UV * vec2(textureSize(points, 0))), 0).xyz;
	vec3 c = color_in;
	float g = glow_in;
	float a = loop_fade(p, solid_in, dead_in, gain_in, c, g);
	COLOR = %s;
}
"""
const NOISE_CODE := """shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "res://shaders/blender_noise.gdshaderinc"
#include "res://shaders/loop_fade.gdshaderinc"
uniform sampler2D points : filter_nearest;
void fragment() {
	vec3 p = texelFetch(points, ivec2(UV * vec2(textureSize(points, 0))), 0).xyz;
	COLOR = vec4(
		noise_texture(p, hole_noise_scale, hole_noise_detail, hole_noise_roughness,
			hole_noise_lacunarity, hole_noise_distortion),
		noise_texture(p, edge_noise_scale, edge_noise_detail, edge_noise_roughness,
			edge_noise_lacunarity, edge_noise_distortion),
		0.0, 1.0);
}
"""

## Any v2 materials block: the glass check changes a plain record of it.
const MATERIALS := "res://tests/fixtures/zone/sidecar_v2.json"
const BACKDROP := Vector3(0.2, 0.4, 0.8)
const BOUNCE_CODE := """shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "res://shaders/bounce.gdshaderinc"
uniform sampler2D points : filter_nearest;
uniform vec3 facing;
void fragment() {
	vec3 p = texelFetch(points, ivec2(UV * vec2(textureSize(points, 0))), 0).xyz;
	COLOR = vec4(bounced_light(p, facing), 1.0);
}
"""
## Two lamps: 90 of light softened by 1 m^2 at 3 m up, and 40 by 4 m^2 off to the side.
const BOUNCE_LAMPS := {
	"bounce_count": 2,
	"bounce_at": [Vector4(0, 3, 0, 1), Vector4(4, 0, 0, 4)],
	"bounce_light": [Vector3(90, 9, 0), Vector3(0, 0, 40)],
}
## [point, facing, light]: worked by hand from light x (1 + cos) / 2 / (d^2 + softening).
const BOUNCE_WANT := [
	[Vector3.ZERO, Vector3.UP, Vector3(9.0, 0.9, 1.0)],
	[Vector3.ZERO, Vector3.DOWN, Vector3(0.0, 0.0, 1.0)],
	[Vector3.ZERO, Vector3.RIGHT, Vector3(4.5, 0.45, 2.0)],
	[Vector3(4, 0, 0), Vector3.UP, Vector3(90.0 / 26.0 * 0.8, 9.0 / 26.0 * 0.8, 5.0)],
	[Vector3(0, 6, 0), Vector3.UP, Vector3(0.0, 0.0, 40.0 / 56.0 * (0.5 - 3.0 / sqrt(52.0)))],
]

var _failures: Array[String] = []
var _compared := 0
var _trouble := Trouble.new()


## Counts what the engine logs as an error or a warning. `RidesCheck` has one too, but naming that
## class here loads the rides' scripts, which hold on to each other and are reported as leaked at exit.
class Trouble:
	extends Logger

	## May miss one of two threads' at once, never both.
	var seen := 0

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		seen += 1


func _initialize() -> void:
	OS.add_logger(_trouble)
	_run()


func _run() -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REFERENCE))
	var spec := FadeSpec.parse(ref["lights"], ref["nodes"], ref["fade"], null)
	if not spec.errors.is_empty():
		_failures.append_array(spec.errors)
		_finish()
		return
	var points := PackedVector3Array()
	for at in ref["points"]:
		points.append(Vector3(at[0], at[1], at[2]))
	var noise := _material(NOISE_CODE, points, LoopFade.place_uniforms(spec.fade, false))
	var drawn := await _draw(noise, points.size())
	for i in points.size():
		for k in 2:
			_compare(drawn[i][k], ref["noise"][i][k], "%s noise, point %d" % [["hole", "edge"][k], i])
	await _check_surfaces(ref, spec, points)
	await _check_cover(ref["cover"], spec)
	await _check_course_shader()
	await _check_sill()
	await _check_bounce()
	await _check_glass()
	await _check_leaving()
	_finish()


func _check_surfaces(ref: Dictionary, spec: FadeSpec, points: PackedVector3Array) -> void:
	for loop in ref["loops"].size():
		for case: String in ref["cases"]:
			var props: Dictionary = ref["cases"][case]
			var memory: bool = props.get("memory", 0.0) == 1.0
			var u := LoopFade.place_uniforms(spec.fade, memory)
			u.merge(LoopFade.loop_uniforms(spec.fade, loop, false, memory))
			u["color_in"] = Vector3(ref["color"][0], ref["color"][1], ref["color"][2])
			u["glow_in"] = ref["emission"]
			for key in ["solid", "dead", "gain"]:
				u[key + "_in"] = props.get(key, 0.0)
			var color := await _draw(_material(CODE % OUTPUTS["color"], points, u), points.size())
			var rest := await _draw(_material(CODE % OUTPUTS["rest"], points, u), points.size())
			for i in points.size():
				var want: Array = ref["loops"][loop]["surface"][case][i]
				var got := [color[i].r, color[i].g, color[i].b, rest[i].r, rest[i].g]
				for k in got.size():
					_compare(got[k], want[k], "loop %d, %s, point %d, %s" % [
						loop, case, i, ["red", "green", "blue", "alpha", "emission"][k],
					])


## What a pixel shows of a scene in front of BACKDROP: `panes` is a list of [z, material changes]
## or, to draw one out of turn, [z, material changes, render priority],
## `fog` a fog density, and `lamp` a light to put in it.
func _look(panes: Array, fog := 0.0, lamp: Light3D = null) -> Color:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(8, 8)
	viewport.use_hdr_2d = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position.z = 10.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.BLACK
	camera.environment.fog_enabled = fog > 0.0
	camera.environment.fog_density = fog
	camera.environment.fog_light_color = Color.WHITE
	viewport.add_child(camera)
	var backdrop := StandardMaterial3D.new()
	backdrop.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	backdrop.albedo_color = Color(BACKDROP.x, BACKDROP.y, BACKDROP.z).linear_to_srgb()
	viewport.add_child(_pane(-5.0, backdrop))
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MATERIALS))
	var spec := MaterialSpec.parse(raw["materials"], raw["pattern_frame"])
	for pane: Array in panes:
		var record := (spec.materials["HoodBulb"] as Dictionary).duplicate(true)
		record["emission"] = 0.0
		record["pattern"]["color"] = Color.WHITE
		var fade := {}
		for key in pane[1]:
			if key == "color":
				record["pattern"]["color"] = pane[1][key]
			elif record.has(key):
				record[key] = pane[1][key]
			else:
				fade[key] = pane[1][key]
		var material := PatternMaterial.build(record, spec)
		material.render_priority = pane[2] if pane.size() > 2 else 0
		for key in fade:
			material.set_shader_parameter(key, fade[key])
		viewport.add_child(_pane(pane[0], material))
	if lamp:
		viewport.add_child(lamp)
	root.add_child(viewport)
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var seen := viewport.get_texture().get_image().get_pixel(4, 4)
	viewport.queue_free()
	return seen


static func _pane(z: float, material: Material) -> MeshInstance3D:
	var pane := MeshInstance3D.new()
	pane.mesh = QuadMesh.new()
	(pane.mesh as QuadMesh).size = Vector2(4, 4)
	# Cut, as `MeshSplit` cuts the art: an area lamp's shadow map misses a large face.
	(pane.mesh as QuadMesh).subdivide_width = 15
	(pane.mesh as QuadMesh).subdivide_depth = 15
	pane.position.z = z
	pane.material_override = material
	return pane


## Glass lets through its share, less what its face reflects (4 % head on), and adds what it glows.
func _check_glass() -> void:
	var behind := BACKDROP
	var red := {
		"transmission": 0.5, "emission": 1.0, "emission_color": Color(0.3, 0.0, 0.0),
	}
	var green := red.merged({"emission_color": Color(0.0, 0.3, 0.0)}, true)
	# 1 m past the core's end: half eaten away, or wholly.
	var bitten := {
		"fade_on": true, "fade_memory": true, "fade_core": Vector2(1.0, 100.0), "edge_slope": 0.5,
	}
	var gone := bitten.merged({"edge_slope": 5.0}, true)
	var hole := {
		"fade_on": true, "fade_core": Vector2(-100.0, 100.0), "fade_holes": 2.0, "hole_slope": 25.0,
	}
	var red_light := Vector3(0.3, 0.0, 0.0)
	var through_both := red_light + 0.48 * (Vector3(0.0, 0.3, 0.0) + 0.48 * behind)
	var wrong_way_round := Vector3(0.0, 0.3, 0.0) + 0.48 * (red_light + 0.48 * behind)
	var clear := {"transmission": 1.0}
	var tinted := {"transmission": 1.0, "color": Color(1.0, 0.5, 0.0)}
	var cases := [
		["nothing in front", [], behind],
		["clear glass", [[0.0, clear]], 0.96 * behind],
		["half-clear glass that glows", [[0.0, red]], red_light + 0.48 * behind],
		["tinted glass", [[0.0, tinted]], 0.48 * behind],
		["glass half eaten", [[0.0, red.merged(bitten)]], 0.5 * red_light + 0.74 * behind],
		["glass eaten away", [[0.0, red.merged(gone)]], behind],
		["a hole in glass", [[0.0, red.merged(hole)]], behind],
		["glass before glass", [[1.0, red], [0.0, green]], through_both],
		["the same, added the other way round", [[0.0, green], [1.0, red]], through_both],
		# Godot sorts by object, so two panes may come in the wrong order: neither may hide the other.
		["glass drawn before the glass behind it", [[1.0, red, -1], [0.0, green]], wrong_way_round],
		["glass behind an opaque pane", [[1.0, {}], [0.0, red]], Vector3.ZERO],
		["an opaque pane behind glass", [[1.0, red], [0.0, {}]], red_light],
	]
	for case: Array in cases:
		_compare_light(await _look(case[1]), case[2], case[0])
	# Fog is laid over what stands behind already: glass may only bring the share it hides.
	var fogged := await _look([], 0.05)
	var far := Vector3(fogged.r, fogged.g, fogged.b)
	var fog_on_pane := await _look([[0.0, {}]], 0.05)
	var near := Vector3(fog_on_pane.r, fog_on_pane.g, fog_on_pane.b)
	if near.x < 0.2 or far.x < 0.2:
		_failures.append("the fog cases drew no fog: %s, %s" % [near, far])
	_compare_light(await _look([[0.0, clear]], 0.05), 0.96 * far + 0.04 * near, "clear glass in fog")
	# A highlight is as strong on a clear pane as on an opaque one: black shows nothing else. Godot
	# brightens a rough, reflective surface a little (10 % here), so this one is held to a share.
	for kind: String in ["round", "flat"]:
		var black := {"color": Color.BLACK, "roughness": 0.5}
		var glint := await _look([[0.0, black]], 0.0, _lamp(kind))
		if glint.r < 0.05:
			_failures.append("a %s lamp drew no highlight: %s" % [kind, glint])
		var on_glass := await _look([[0.0, clear.merged({"roughness": 0.5})]], 0.0, _lamp(kind))
		var share := (on_glass.r - 0.96 * behind.x) / maxf(glint.r, 1e-6)
		_compared += 1
		if absf(share - 1.0) > GLINT_TOLERANCE:
			_failures.append("a %s lamp's highlight on glass: %.2f of an opaque one's" % [kind, share])
	# Glass stops a lamp as Cycles has it do (what its frames show past it is no lamp's own light), and
	# stops nothing once it is eaten. The lamp stands aside, so its highlight is out of the pixel.
	for kind: String in ["round", "flat"]:
		var smooth := {"transmission": 1.0, "roughness": 0.0}
		# 1000 m past the core, so the edge crosses neither pane: four tenths left, under the cut.
		var thin := smooth.merged(gone.merged({
			"fade_core": Vector2(1000.0, 2000.0), "edge_slope": 0.0006,
		}, true))
		var eaten := smooth.merged(gone.merged({"fade_core": Vector2(1000.0, 2000.0)}, true))
		var wall := [0.0, {}]
		var lit := (await _look([wall], 0.0, _lamp(kind, 1.5))).g
		if lit < 0.02:
			_failures.append("a %s lamp lit no wall: %.4f" % [kind, lit])
		var shaded := await _look([wall, [1.5, smooth]], 0.0, _lamp(kind, 1.5))
		_compare(shaded.g, 0.0, "a wall behind glass, off a %s lamp" % kind)
		var cleared := await _look([wall, [1.5, eaten]], 0.0, _lamp(kind, 1.5))
		_compare(cleared.g, lit, "a wall behind eaten glass, off a %s lamp" % kind)
		var thinned := await _look([wall, [1.5, thin]], 0.0, _lamp(kind, 1.5))
		if thinned.g < 0.9 * lit:
			_failures.append("a %s lamp's light through thin glass: %.4f of %.4f" % [kind, thinned.g, lit])
		_compared += 1


static func _lamp(kind: String, aside := 0.0) -> Light3D:
	var lamp: Light3D
	if kind == "round":
		lamp = OmniLight3D.new()
		(lamp as OmniLight3D).omni_range = 20.0
	else:
		lamp = AreaLight3D.new()
		(lamp as AreaLight3D).area_range = 20.0
	lamp.position = Vector3(aside, 0.0, 3.0)
	lamp.shadow_enabled = true
	return lamp


func _compare_light(got: Color, want: Vector3, what: String) -> void:
	for k in 3:
		_compare(got[k], want[k], "%s, %s" % [what, ["red", "green", "blue"][k]])


func _check_bounce() -> void:
	for want: Array in BOUNCE_WANT:
		for count in [2, 0]:
			var u := BOUNCE_LAMPS.merged({"facing": want[1], "bounce_count": count}, true)
			var drawn := await _draw(_material(BOUNCE_CODE, PackedVector3Array([want[0]]), u), 1)
			for k in 3:
				var light: float = want[2][k] if count else 0.0
				_compare(drawn[0][k], light, "bounce of %d lamps at %s facing %s, %s" % [
					count, want[0], want[1], ["red", "green", "blue"][k],
				])


## The share of a wall each loop's holes take, at the reference's own density.
func _check_cover(cover: Dictionary, spec: FadeSpec) -> void:
	var side: int = cover["grid"]
	var points := PackedVector3Array()
	for row in side:
		for col in side:
			var x: float = cover["corner"][0] + cover["span"] * (col + 0.5) / side
			var y: float = cover["corner"][1] + cover["span"] * (row + 0.5) / side
			var across: float = (x + cover["half"]) / (2.0 * cover["half"])
			points.append(Vector3(x, y, lerpf(cover["z"][0], cover["z"][1], across)))
	var drawn := await _draw(
		_material(NOISE_CODE, points, LoopFade.place_uniforms(spec.fade, false)), points.size()
	)
	for loop in spec.fade["holes"].size():
		var under := 0
		for c in drawn:
			under += int(c.r < spec.fade["holes"][loop])
		var share := float(under) / drawn.size()
		var want: float = cover["share_under"][loop]
		print("cover loop=%d godot=%.4f blender=%.4f samples=%d" % [loop, share, want, drawn.size()])
		if absf(share - want) > COVER_TOLERANCE:
			_failures.append("loop %d: holes take %.4f of a wall, Blender's %.4f" % [loop, share, want])


## The course shader on a box face at the plateau against `loop_fade` at the same points, which the
## checks above hold to Blender. The face glows and nothing lights it, so a pixel is its emission, or
## black where the fade cut a hole.
func _check_course_shader() -> void:
	var zone := ZoneSpec.load_files(LOOK_SIDECAR, LOOK_DECLARATIONS)
	var record: Dictionary = zone.materials.materials[GLOW_RECORD]
	var u := LoopFade.place_uniforms(zone.fade.fade, record["memory"])
	u.merge(LoopFade.loop_uniforms(
		zone.fade.fade, ErosionLogic.PLATEAU_LOOP, record["practical"], record["memory"]
	))
	var course := PatternMaterial.build(record, zone.materials)
	for key in u:
		course.set_shader_parameter(key, u[key])
	var glow_color: Color = record["emission_color"]
	u["color_in"] = Vector3.ONE
	u["glow_in"] = record["emission"]
	for face in FACES:
		var turn := Basis(Vector3.RIGHT, -deg_to_rad(face["up"]))
		var box := MeshInstance3D.new()
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE * FACE_SPAN
		mesh.material = course
		box.mesh = mesh
		box.transform = Transform3D(turn, FACE_CENTER - turn.z * FACE_SPAN / 2.0)
		if face["keep"]:
			box.set_instance_shader_parameter("solid_above", WallrunLogic.RIDE_MAX_NORMAL_Y)
		var viewport := _world_viewport(Vector2i.ONE * FACE_PIXELS)
		viewport.add_child(box)
		var image := await _shoot(
			viewport, Transform3D(turn, FACE_CENTER + turn.z * 5.0), FACE_SPAN
		)
		viewport.queue_free()
		var points := PackedVector3Array()
		for row in FACE_PIXELS:
			for col in FACE_PIXELS:
				var at := Vector3(
					((col + 0.5) / FACE_PIXELS - 0.5) * FACE_SPAN,
					(0.5 - (row + 0.5) / FACE_PIXELS) * FACE_SPAN, 0.0
				)
				points.append(_to_pattern(course, FACE_CENTER + turn * at))
		u["solid_in"] = float(face["whole"])
		var want := await _draw(_material(CODE % OUTPUTS["rest"], points, u), points.size())
		var holes := 0
		var off := 0
		var dimmed := 0
		for i in want.size():
			var got := image.get_pixel(i % FACE_PIXELS, i / FACE_PIXELS)
			var open := want[i].r < 0.5
			holes += int(got.r == 0.0)
			if open != (got.r == 0.0):
				off += 1
			elif not open and absf(got.r - want[i].g * glow_color.r) > 0.02 * want[i].g:
				dimmed += 1
		print("course shader, %s: holes=%d off=%d wrong glow=%d samples=%d" % [
			face["what"], holes, off, dimmed, want.size(),
		])
		_compared += want.size()
		if off + dimmed > FACE_TOLERANCE * want.size():
			_failures.append("%s: %d holes and %d glows of %d are not the fade's" % [
				face["what"], off, dimmed, want.size(),
			])
		if (holes == 0) != face["whole"]:
			_failures.append("%s: %d of %d pixels are holes" % [face["what"], holes, want.size()])


## The look kitchen's sill (WallL_3) at the plateau, as the scene draws it: a rider stands on the top,
## and the wall under it, which nobody can ride, opens. Flat white light, so only a hole is black.
func _check_sill() -> void:
	var viewport := _world_viewport(Vector2i(32, 1040))
	var zone := (load(LOOK_SCENE) as PackedScene).instantiate() as Zone
	viewport.add_child(zone)
	zone.process_mode = Node.PROCESS_MODE_DISABLED
	zone.loop_logic.loop_count = ErosionLogic.PLATEAU_LOOP
	zone.apply_erosion()
	var flat := viewport.world_3d.environment
	flat.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	flat.ambient_light_color = Color.WHITE
	(zone.get_node("WorldEnvironment") as WorldEnvironment).environment = flat
	for node in zone.find_children("*", "VisualInstance3D", true, false):
		if node.name != &"WallL":
			ZoneFade.set_layers(node, 0)
	var body := zone.get_node("PLAY/WallL_3") as Node3D
	var size: Vector3 = (body.get_node("Col") as CollisionShape3D).shape.size
	var over := body.global_position + Vector3.UP * (size.y / 2.0 + 3.0)
	var down := Basis(Vector3.RIGHT, -PI / 2.0)
	var top := _share_open(await _shoot(viewport, Transform3D(down, over), size.z))
	viewport.size = Vector2i(1040, 80)
	var beside := body.global_position + Vector3(-3.0, size.y / 2.0 - 0.6, 0.0)
	var side := _share_open(await _shoot(
		viewport, Transform3D(Basis(Vector3.UP, -PI / 2.0), beside), 1.0
	))
	viewport.queue_free()
	print("look kitchen's sill: %.4f of its top and %.4f of its side open" % [top, side])
	_compared += 2
	if top != 0.0:
		_failures.append("the look kitchen's sill: %.4f of its top is open" % top)
	if side < 0.05:
		_failures.append("the look kitchen's sill: its side should open, and %.4f does" % side)


## A 3D viewport with a world of its own: black, unlit, and nothing done to what
## the shader wrote.
func _world_viewport(size: Vector2i) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.own_world_3d = true
	viewport.use_hdr_2d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.world_3d = World3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	viewport.world_3d.environment = env
	root.add_child(viewport)
	return viewport


func _shoot(viewport: SubViewport, from: Transform3D, height: float) -> Image:
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = height
	camera.transform = from
	viewport.add_child(camera)
	camera.make_current()
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	camera.queue_free()
	return viewport.get_texture().get_image()


static func _share_open(image: Image) -> float:
	var open := 0
	for y in image.get_height():
		for x in image.get_width():
			open += int(image.get_pixel(x, y).r == 0.0)
	return float(open) / (image.get_width() * image.get_height())


## The point the course shader fades at, from the frame it was given.
static func _to_pattern(material: ShaderMaterial, world: Vector3) -> Vector3:
	var p: Vector3 = world - material.get_shader_parameter("frame_origin")
	return Vector3(
		p.dot(material.get_shader_parameter("frame_x")),
		p.dot(material.get_shader_parameter("frame_y")),
		p.dot(material.get_shader_parameter("frame_z")),
	)


func _material(code: String, points: PackedVector3Array, uniforms: Dictionary) -> ShaderMaterial:
	var width := _width(points.size())
	var image := Image.create_empty(width, width, false, Image.FORMAT_RGBAF)
	for i in points.size():
		var p := points[i]
		image.set_pixel(i % width, i / width, Color(p.x, p.y, p.z))
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = code
	material.set_shader_parameter("points", ImageTexture.create_from_image(image))
	for key in uniforms:
		material.set_shader_parameter(key, uniforms[key])
	return material


## One pixel a point, as the shader wrote it: a 2D viewport in linear 16-bit floats.
func _draw(material: ShaderMaterial, count: int) -> Array[Color]:
	var width := _width(count)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(width, width)
	viewport.use_hdr_2d = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var rect := ColorRect.new()
	rect.size = viewport.size
	rect.material = material
	viewport.add_child(rect)
	root.add_child(viewport)
	for i in 2:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	var out: Array[Color] = []
	for i in count:
		out.append(image.get_pixel(i % width, i / width))
	return out


static func _width(count: int) -> int:
	return ceili(sqrt(count))


func _compare(got: float, want: float, what: String) -> void:
	_compared += 1
	if absf(got - want) > TOLERANCE:
		_failures.append("%s: %.4f, not %.4f" % [what, got, want])


## A place drawn, stepped to a loop, drawn again and left. The renderer reports a lamp that goes while
## a mesh is still paired with it.
func _check_leaving() -> void:
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		var before := _trouble.seen
		var viewport := _world_viewport(Vector2i(64, 64))
		var zone := (load(LAMP_SCENE) as PackedScene).instantiate() as Zone
		viewport.add_child(zone)
		zone.process_mode = Node.PROCESS_MODE_DISABLED
		await _shoot(viewport, Transform3D.IDENTITY, 1.0)
		zone.loop_logic.loop_count = loop
		zone.apply_erosion()
		await _shoot(viewport, Transform3D.IDENTITY, 1.0)
		viewport.free()
		print("left at loop %d: errors=%d" % [loop, _trouble.seen - before])
		_compared += 1


func _finish() -> void:
	OS.remove_logger(_trouble)
	if _trouble.seen > 0:
		_failures.append("the engine reported %d errors or warnings" % _trouble.seen)
	for f in _failures.slice(0, 20):
		print("MISS ", f)
	print("shader-check compared=%d misses=%d" % [_compared, _failures.size()])
	quit(1 if _compared == 0 or not _failures.is_empty() else 0)
