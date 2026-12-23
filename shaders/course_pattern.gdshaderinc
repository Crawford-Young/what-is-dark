// The builders' procedural materials in world space (issue #24). One body for every kind, which
// course_pattern.gdshader draws opaque and course_glass.gdshader blended (it defines GLASS). A
// material's record (sidecar v2 `materials`, parsed by MaterialSpec) becomes its uniforms through
// PatternMaterial.uniforms(). The schema is the issue-#24 comment "Sidecar v2 materials schema".
//
// Owner ruling (#24) "Procedural + detail layer": the pattern is the only source of colour. A CC0
// set may add normal + roughness detail through the detail slot; there is no albedo texture.
//
// Pattern space is Blender's world frame: P = rows(frame_x, frame_y, frame_z) * (p - frame_origin),
// so every length below is the builder's literal, in metres. Colours are scene-linear, set
// as Vector3: Godot converts a Color parameter from sRGB even without a source_color hint. That
// holds for Forward+ (this project's renderer) and Mobile; Compatibility is untested here.
//
// Blender's maths, re-implemented from Cycles (svm_brick, svm_checker, svm_wave) as recalled - not
// yet checked against a render; the noise and the per-loop fade are (`just shader-check`).
//
// Glass: one alpha a pixel, so it takes the mean of its tint off what stands behind it and does not
// colour it; and it neither bends nor blurs that.

const int KIND_PLAIN = 0;
const int KIND_TILES = 1;
const int KIND_SPECKLE = 2;
const int KIND_MOTTLED = 3;
const int KIND_CHECKER = 4;
const int KIND_STRIPES = 5;
const int KIND_PAN_BASE = 6;
const int ROUGH_WIPED = 1;
const float GLASS_F0 = 0.04; // reflected head on at Blender's default IOR, 1.5

// Pattern frame: Godot world -> Blender world.
uniform vec3 frame_origin = vec3(0.0);
uniform vec3 frame_x = vec3(1.0, 0.0, 0.0);
uniform vec3 frame_y = vec3(0.0, 1.0, 0.0);
uniform vec3 frame_z = vec3(0.0, 0.0, 1.0);

// Base colour pattern. color_a/b/c by kind: plain (color); tiles (color_a, color_b, grout);
// speckle (base, fleck); mottled (base, dark); checker (color_a, color_b); stripes (base,
// stripe); pan_base (steel_a, steel_b, scorch).
uniform int pattern_kind = 0;
uniform vec3 color_a = vec3(0.0);
uniform vec3 color_b = vec3(0.0);
uniform vec3 color_c = vec3(0.0);
uniform ivec2 tile_plane = ivec2(0, 1);
uniform float tile_size = 1.0;
uniform float tile_mortar = 0.0;
uniform float tile_mortar_smooth = 0.0;
uniform float noise_scale = 5.0;
uniform float noise_detail = 2.0;
uniform float noise_roughness = 0.5;
uniform float noise_lacunarity = 2.0;
uniform float noise_distortion = 0.0;
uniform float speckle_threshold = 0.0;
uniform float checker_size = 1.0;
uniform int stripe_axis = 0;
uniform float stripe_period = 1.0;
uniform float stripe_width = 0.0;
uniform float rings_scale = 1.0;
uniform float rings_distortion = 0.0;
uniform vec2 heat_range = vec2(0.0, 1.0);

// Roughness: the scalar, or a roughness pattern over it.
uniform float roughness = 0.5;
uniform int rough_kind = 0;
uniform vec3 rough_stretch = vec3(1.0);
uniform float rough_noise_scale = 5.0;
uniform float rough_noise_detail = 2.0;
uniform float rough_noise_roughness = 0.5;
uniform float rough_noise_lacunarity = 2.0;
uniform float rough_noise_distortion = 0.0;
uniform vec2 rough_from = vec2(0.0, 1.0);
uniform vec2 rough_to = vec2(0.0, 1.0);

// Bump from the base pattern's height (tiles only); 0 strength = none.
uniform float bump_strength = 0.0;
uniform float bump_distance = 1.0;

uniform float metallic = 0.0;
uniform float coat = 0.0;
uniform float coat_roughness = 0.03;
uniform float transmission = 0.0;
uniform float emission = 0.0;
uniform vec3 emission_color = vec3(0.0);

// CC0 detail layer: normal + roughness, triplanar in pattern space, one repeat per detail_scale m.
// Both strengths default to 0, so a material with no detail set never samples the textures.
uniform sampler2D detail_normal_map : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_roughness_map : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float detail_scale = 1.0;
uniform float detail_normal_strength = 0.0;
uniform float detail_roughness_strength = 0.0;

// The fade's per-object values (LoopFade.node_state), 0 where the sidecar says nothing.
instance uniform float solid = 0.0;
instance uniform float dead = 0.0;
instance uniform float gain = 0.0;
// A face whose world normal points up more than this stays whole whatever `solid` says: a rider can
// stand on it. Zone sets it on every object with a collider; at 2 no face does.
instance uniform float solid_above = 2.0;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 local_pos;

#include "blender_noise.gdshaderinc"
#include "loop_fade.gdshaderinc"
#include "bounce.gdshaderinc"

float pingpong(float t, float s) {
	return s != 0.0 ? abs(fract((t - s) / (s * 2.0)) * s * 2.0 - s) : 0.0;
}

// --- patterns ----------------------------------------------------------------------------------

// Cycles' brick_noise: the per-tile tint.
float brick_noise(uint n) {
	n = (n + 1013u) & 2147483647u;
	n = (n >> 13u) ^ n;
	uint nn = (n * (n * n * 60493u + 19990303u) + 1376312589u) & 2147483647u;
	return 0.5 * (float(nn) / 1073741824.0);
}

// Blender's Brick Texture with offset 0 and square bricks, in tile units. Returns the colour;
// `mortar` is its Fac (1 in the grout).
vec3 tiles(vec3 p, out float mortar) {
	vec2 q = vec2(p[tile_plane.x], p[tile_plane.y]) / tile_size;
	int row = int(floor(q.y));
	int brick = int(floor(q.x));
	float x = q.x - float(brick);
	float y = q.y - float(row);
	float tint = clamp(brick_noise(uint((row << 16) + (brick & 65535))), 0.0, 1.0);
	float min_dist = min(min(x, y), min(1.0 - x, 1.0 - y));
	float mortar_size = tile_mortar / tile_size;
	mortar = 0.0;
	if (min_dist < mortar_size) {
		float t = 1.0 - min_dist / mortar_size;
		mortar = (tile_mortar_smooth > 0.0 && t < tile_mortar_smooth)
				? smoothstep(0.0, 1.0, t / tile_mortar_smooth) : 1.0;
	}
	return mix(mix(color_a, color_b, tint), color_c, mortar);
}

// Blender's Checker Texture: color_a where the cell index sum is odd.
vec3 checker(vec3 p) {
	vec3 q = (p / checker_size + 0.000001) * 0.999999;
	ivec3 c = abs(ivec3(floor(q)));
	bool odd = ((c.x + c.y + c.z) % 2) == 1;
	return odd ? color_a : color_b;
}

// kitchen.stripes: stripe colour within width of every multiple of the period.
vec3 stripes(vec3 p) {
	return pingpong(p[stripe_axis], stripe_period * 0.5) < stripe_width ? color_b : color_a;
}

// kitchen.pan_base, on Blender object coordinates: wave rings about x, a heat ring, a scorch noise.
vec3 pan_base(vec3 o) {
	vec3 wp = (o * rings_scale + 0.000001) * 0.999999;
	// The builder leaves the Wave node's rings direction at its default, X: rings about the x axis,
	// which cross the pan's face as straight bands.
	float n = length(wp.yz) * 20.0;
	if (rings_distortion != 0.0) {
		n += rings_distortion * (fbm(wp, 2.0, 0.5, 2.0) * 2.0 - 1.0);
	}
	float wave = 0.5 + 0.5 * sin(n - PI * 0.5);
	vec3 steel = mix(color_a, color_b, wave);
	float ring = clamp((length(o) - heat_range.x) / (heat_range.y - heat_range.x), 0.0, 1.0);
	float scorch = pingpong(ring, 0.5) * noise_texture(
			o, noise_scale, noise_detail, noise_roughness, noise_lacunarity, noise_distortion);
	return mix(steel, color_c, scorch);
}

vec3 base_color(vec3 p, vec3 o, out float height) {
	height = 1.0;
	if (pattern_kind == KIND_TILES) {
		float mortar;
		vec3 c = tiles(p, mortar);
		height = 1.0 - mortar;
		return c;
	}
	if (pattern_kind == KIND_SPECKLE || pattern_kind == KIND_MOTTLED) {
		float n = noise_texture(
				p, noise_scale, noise_detail, noise_roughness, noise_lacunarity, noise_distortion);
		if (pattern_kind == KIND_SPECKLE) {
			return n < speckle_threshold ? color_b : color_a;
		}
		return mix(color_a, color_b, clamp(n, 0.0, 1.0));
	}
	if (pattern_kind == KIND_CHECKER) {
		return checker(p);
	}
	if (pattern_kind == KIND_STRIPES) {
		return stripes(p);
	}
	if (pattern_kind == KIND_PAN_BASE) {
		return pan_base(o);
	}
	return color_a;
}

// kitchen.wiped: stretched noise through a clamped Map Range.
float wiped(vec3 p) {
	float n = noise_texture(p * rough_stretch, rough_noise_scale, rough_noise_detail,
			rough_noise_roughness, rough_noise_lacunarity, rough_noise_distortion);
	float t = (n - rough_from.x) / (rough_from.y - rough_from.x);
	return clamp(mix(rough_to.x, rough_to.y, t), rough_to.x, rough_to.y);
}

// Blender's Bump node (surface-gradient form) in view space.
vec3 bump(vec3 n, vec3 pos, float height) {
	vec3 dpdx = dFdx(pos);
	vec3 dpdy = dFdy(pos);
	vec3 rx = cross(dpdy, n);
	vec3 ry = cross(n, dpdx);
	float det = dot(dpdx, rx);
	vec3 surfgrad = dFdx(height) * rx + dFdy(height) * ry;
	vec3 bumped = normalize(abs(det) * n - bump_distance * sign(det) * surfgrad);
	return normalize(mix(n, bumped, bump_strength));
}

// --- detail layer (triplanar in pattern space) ------------------------------------------------

vec3 triplanar_weights(vec3 np) {
	vec3 w = pow(abs(np), vec3(4.0));
	return w / (w.x + w.y + w.z);
}

vec2 unpack_normal(vec2 uv) {
	return (texture(detail_normal_map, uv).xy * 2.0 - 1.0) * detail_normal_strength;
}

// Whiteout-blended triplanar normal; `np` and the result are pattern-space unit normals.
vec3 detail_normal(vec3 p, vec3 np) {
	vec3 w = triplanar_weights(np);
	vec3 q = p / detail_scale;
	// Golus whiteout: the dominant component keeps its SIGN (abs() here would flip every -X/-Y/-Z
	// face to +). The planar UVs (q.zy / q.xz / q.xy) are NOT mirrored on negative faces, so the
	// tangent sample is NOT mirrored either: u still runs along +Z/+X there, and N + tu*U + tv*V
	// is already the geometric normal (sloped-sample probe: 0.00 deg on all six faces, PR #47).
	vec2 tx = unpack_normal(q.zy);
	vec2 ty = unpack_normal(q.xz);
	vec2 tz = unpack_normal(q.xy);
	vec3 nx = vec3(tx + np.zy, np.x);
	vec3 ny = vec3(ty + np.xz, np.y);
	vec3 nz = vec3(tz + np.xy, np.z);
	return normalize(nx.zyx * w.x + ny.xzy * w.y + nz.xyz * w.z);
}

float detail_roughness(vec3 p, vec3 np) {
	vec3 w = triplanar_weights(np);
	vec3 q = p / detail_scale;
	float t = texture(detail_roughness_map, q.zy).r * w.x
			+ texture(detail_roughness_map, q.xz).r * w.y
			+ texture(detail_roughness_map, q.xy).r * w.z;
	return detail_roughness_strength * (t - 0.5);
}

// --- stages --------------------------------------------------------------------------------------

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = MODEL_NORMAL_MATRIX * NORMAL;
	local_pos = VERTEX;
}

// How far the face points up, before any bump: its own plane's normal (world_pos holds in a shadow's
// pass too, where VERTEX is bent) or the mesh's, whichever is higher.
float upward() {
	vec3 plane = normalize(cross(dFdx(world_pos), dFdy(world_pos)));
	plane *= sign(dot(plane, world_normal));
	return max(normalize(world_normal).y, plane.y);
}

void fragment() {
	mat3 frame = transpose(mat3(frame_x, frame_y, frame_z));
	vec3 p = frame * (world_pos - frame_origin);
	// glTF stores local coordinates Y-up: Blender's object coordinates are (x, -z, y).
	vec3 o = vec3(local_pos.x, -local_pos.z, local_pos.y);
	float height;
	vec3 color = base_color(p, o, height);
	float glow = emission;
	float whole = upward() > solid_above ? 1.0 : solid;
	float left = loop_fade(p, whole, dead, gain, color, glow);
#ifdef GLASS
	if (left <= 0.0) {
		discard;
	}
#else
	if (left < FADE_CUT) {
		discard;
	}
#endif

	float r = rough_kind == ROUGH_WIPED ? wiped(p) : roughness;
	vec3 n = NORMAL;
	if (bump_strength > 0.0) {
		n = bump(n, VERTEX, height);
	}
	if (detail_normal_strength > 0.0 || detail_roughness_strength > 0.0) {
		vec3 np = frame * (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz;
		if (detail_roughness_strength > 0.0) {
			r = clamp(r + detail_roughness(p, np), 0.0, 1.0);
		}
		if (detail_normal_strength > 0.0) {
			vec3 world_n = transpose(frame) * detail_normal(p, np);
			n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
		}
	}
	// The surface's own light is not thinned by what it lets through, but blending multiplies it by
	// ALPHA (and the fog over it, rightly): `own` puts it back.
	float own = 1.0;
#ifdef GLASS
	float graze = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 5.0);
	float mirror = GLASS_F0 + (1.0 - GLASS_F0) * graze;
	float through = transmission * (1.0 - mirror) * dot(color, vec3(1.0 / 3.0));
	ALPHA = left * (1.0 - through);
	own = left / max(ALPHA, 1e-4);
	if (IN_SHADOW_PASS) {
		ALPHA = step(FADE_CUT, left);
	}
	color *= 1.0 - transmission;
	// The reflectance head on that gives own * mirror at this angle; Godot's is 0.16 * SPECULAR^2.
	float facing = (own * mirror - graze) / max(1.0 - graze, 1e-4);
	SPECULAR = sqrt(clamp(facing, 0.0, 1.0) / 0.16);
#endif
	ALBEDO = color * own;
	NORMAL = n;
	ROUGHNESS = r;
	METALLIC = metallic;
	CLEARCOAT = coat;
	CLEARCOAT_ROUGHNESS = coat_roughness;
	EMISSION = emission_color * glow * own;
	if (bounce_count > 0) { // in place of the scene's ambient light and of its reflected sky
		vec3 out_n = (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz;
		vec3 mirrored = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.0)).xyz;
		IRRADIANCE = vec4(bounced_light(world_pos, out_n), 1.0);
		RADIANCE = vec4(bounced_light(world_pos, mirrored), 1.0);
	}
}
