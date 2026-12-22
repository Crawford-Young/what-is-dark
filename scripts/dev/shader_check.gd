extends SceneTree
## `just shader-check`: holds the shader half of the per-loop fade (issue #24) to Blender. Draws
## `loop_fade.gdshaderinc` and `blender_noise.gdshaderinc` at the points of
## `tests/fixtures/zone/fade_reference.json`, one pixel a point, and compares every output with what
## Cycles worked out from the node group itself; then compares the share of a wall under each loop's
## hole threshold. Exits 1 on any miss, and prints how much it looked at.
##
## Needs a renderer (a display, or xvfb and a software Vulkan), so it is no part of `just test`.

const REFERENCE := "res://tests/fixtures/zone/fade_reference.json"
## The viewport holds 16-bit floats: about 0.001 at 1..2, 0.002 at 2..4 and 0.004 at 4..8.
const TOLERANCE := 0.004
## The share of the wall under a threshold: the two renders sample different points of a pixel.
const COVER_TOLERANCE := 0.004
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

var _failures: Array[String] = []
var _compared := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	var ref: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REFERENCE))
	var spec := FadeSpec.parse(ref["lights"], ref["nodes"], ref["fade"])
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
		_failures.append("%s: %.4f, Blender's %.4f" % [what, got, want])


func _finish() -> void:
	for f in _failures.slice(0, 20):
		print("MISS ", f)
	print("shader-check compared=%d misses=%d" % [_compared, _failures.size()])
	quit(1 if _compared == 0 or not _failures.is_empty() else 0)
