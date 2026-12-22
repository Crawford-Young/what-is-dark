// The per-loop fade of a surface (issue #24): wid_common's _fade_group, node for node, on the
// sidecar's numbers (LoopFade.place_uniforms and .loop_uniforms). Off until fade_on is set.
// `just shader-check` holds it to values Cycles worked out from the node group itself.
//
// Needs noise_texture() from blender_noise.gdshaderinc, included before it.

// Blender blends by alpha; this is an opaque shader, so a surface is cut where alpha is under half.
// The band Blender blends over is thin: 1/edge_slope m at the void's edge, 1/hole_slope of noise at
// a hole's.
const float FADE_CUT = 0.5;

uniform bool fade_on = false;
uniform bool fade_memory = false;
uniform vec2 fade_core = vec2(0.0); // the core's ends along Blender y, m
uniform float fade_value_dim = 0.0;
uniform float fade_emission_dim = 0.0;

// This loop's.
uniform float fade_desat = 0.0;
uniform float fade_edge = 0.0; // m bitten off each end of the core
uniform float fade_holes = 0.0; // noise threshold
uniform float fade_glow = 1.0; // a practical glow's share left

uniform float edge_noise_scale = 1.0;
uniform float edge_noise_detail = 0.0;
uniform float edge_noise_roughness = 0.5;
uniform float edge_noise_lacunarity = 2.0;
uniform float edge_noise_distortion = 0.0;
uniform float edge_noise_depth = 0.0;
uniform float edge_slope = 1.0;
uniform float edge_dark_depth = 1.0;
uniform float edge_dark = 0.0;

uniform float hole_noise_scale = 1.0;
uniform float hole_noise_detail = 0.0;
uniform float hole_noise_roughness = 0.5;
uniform float hole_noise_lacunarity = 2.0;
uniform float hole_noise_distortion = 0.0;
uniform float hole_slope = 1.0;
uniform float rim_slope = 1.0;
uniform float rim_floor = 1.0;

// Fades `color` and `glow` (the emission strength) at p, a point in Blender's world, and returns the
// alpha. solid, dead and gain are the object's.
float loop_fade(vec3 p, float solid_, float dead_, float gain_, inout vec3 color, inout float glow) {
	if (!fade_on) {
		return 1.0;
	}
	// HSV saturation x (1 - desat) at a constant hue and value pulls each channel to the largest.
	color = mix(color, vec3(max(color.r, max(color.g, color.b))), fade_desat);
	color *= 1.0 - fade_desat * fade_value_dim * (1.0 - solid_);

	float past = max(max(fade_core.x + fade_edge - p.y, p.y - (fade_core.y - fade_edge)), 0.0);
	float edge_alpha = 1.0;
	if (past > 0.0 && solid_ < 1.0) { // the noise only holds the bite back: none past the core, no bite
		float held = edge_noise_depth * noise_texture(p, edge_noise_scale, edge_noise_detail,
				edge_noise_roughness, edge_noise_lacunarity, edge_noise_distortion);
		edge_alpha = 1.0 - clamp((past - held) * edge_slope, 0.0, 1.0);
	}
	// Whole and unscorched: what is ridden, and what the player remembers.
	float hole_alpha = 1.0;
	float rim = 1.0;
	if (!fade_memory && solid_ < 1.0) {
		float above = noise_texture(p, hole_noise_scale, hole_noise_detail, hole_noise_roughness,
				hole_noise_lacunarity, hole_noise_distortion) - fade_holes;
		hole_alpha = clamp(above * hole_slope, 0.0, 1.0);
		rim = max(mix(rim_floor, 1.0, clamp(above * rim_slope, 0.0, 1.0)), solid_);
	}
	float darken = (1.0 - clamp(past / edge_dark_depth, 0.0, 1.0) * edge_dark) * rim;
	color *= darken;
	glow *= fade_glow * (1.0 - dead_) * (1.0 - fade_desat * fade_emission_dim) * (1.0 + gain_) * darken;
	return max(edge_alpha * hole_alpha, solid_);
}
