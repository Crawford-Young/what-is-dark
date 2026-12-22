// Blender's Noise Texture (3D, fBM, normalized), re-implemented from Cycles: the Perlin noise with its
// Jenkins lookup3 hash, and noise_fbm. `just shader-check` holds it to Blender's own values.

uint rot(uint x, uint k) {
	return (x << k) | (x >> (32u - k));
}

// Jenkins lookup3 `final`, as Cycles' hash_uint2/3 run it.
uint jenkins_final(uint a, uint b, uint c) {
	c ^= b; c -= rot(b, 14u);
	a ^= c; a -= rot(c, 11u);
	b ^= a; b -= rot(a, 25u);
	c ^= b; c -= rot(b, 16u);
	a ^= c; a -= rot(c, 4u);
	b ^= a; b -= rot(a, 14u);
	c ^= b; c -= rot(b, 24u);
	return c;
}

uint hash_uint3(uint kx, uint ky, uint kz) {
	uint seed = 3735928559u + 12u + 13u; // 0xdeadbeef + (3 << 2) + 13
	return jenkins_final(seed + kx, seed + ky, seed + kz);
}

float hash_float2_to_float(vec2 k) {
	uint seed = 3735928559u + 8u + 13u; // 0xdeadbeef + (2 << 2) + 13
	uint h = jenkins_final(seed + floatBitsToUint(k.x), seed + floatBitsToUint(k.y), seed);
	return float(h) / 4294967295.0;
}

vec3 random_float3_offset(float seed) {
	return vec3(
		100.0 + hash_float2_to_float(vec2(seed, 0.0)) * 100.0,
		100.0 + hash_float2_to_float(vec2(seed, 1.0)) * 100.0,
		100.0 + hash_float2_to_float(vec2(seed, 2.0)) * 100.0);
}

float grad3(uint hash, vec3 f) {
	uint h = hash & 15u;
	float u = h < 8u ? f.x : f.y;
	float vt = (h == 12u || h == 14u) ? f.x : f.z;
	float v = h < 4u ? f.y : vt;
	return ((h & 1u) != 0u ? -u : u) + ((h & 2u) != 0u ? -v : v);
}

float corner(ivec3 c, vec3 f) {
	return grad3(hash_uint3(uint(c.x), uint(c.y), uint(c.z)), f);
}

float fade(float t) {
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
}

// Signed Perlin noise, Cycles' snoise_3d (perlin_3d scaled by 0.982).
float snoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p - i;
	ivec3 c = ivec3(i);
	float u = fade(f.x);
	float v = fade(f.y);
	float w = fade(f.z);
	float x0 = mix(corner(c, f), corner(c + ivec3(1, 0, 0), f - vec3(1.0, 0.0, 0.0)), u);
	float x1 = mix(corner(c + ivec3(0, 1, 0), f - vec3(0.0, 1.0, 0.0)),
			corner(c + ivec3(1, 1, 0), f - vec3(1.0, 1.0, 0.0)), u);
	float x2 = mix(corner(c + ivec3(0, 0, 1), f - vec3(0.0, 0.0, 1.0)),
			corner(c + ivec3(1, 0, 1), f - vec3(1.0, 0.0, 1.0)), u);
	float x3 = mix(corner(c + ivec3(0, 1, 1), f - vec3(0.0, 1.0, 1.0)),
			corner(c + ivec3(1, 1, 1), f - vec3(1.0, 1.0, 1.0)), u);
	return 0.982 * mix(mix(x0, x1, v), mix(x2, x3, v), w);
}

// Cycles' noise_fbm, normalised to [0, 1].
float fbm(vec3 p, float detail, float rough, float lacunarity) {
	float d = clamp(detail, 0.0, 15.0);
	float fscale = 1.0;
	float amp = 1.0;
	float maxamp = 0.0;
	float sum = 0.0;
	int octaves = int(d);
	for (int i = 0; i <= octaves; i++) {
		sum += snoise(fscale * p) * amp;
		maxamp += amp;
		amp *= rough;
		fscale *= lacunarity;
	}
	float rmd = d - floor(d);
	float value = 0.5 * sum / maxamp + 0.5;
	if (rmd != 0.0) {
		float sum2 = sum + snoise(fscale * p) * amp;
		value = mix(value, 0.5 * sum2 / (maxamp + amp) + 0.5, rmd);
	}
	return value;
}

// Blender's Noise Texture (3D, fBM, normalised): scale, then distortion, then fBM.
float noise_texture(vec3 p, float scale, float detail, float rough, float lac, float distortion) {
	p *= scale;
	if (distortion != 0.0) {
		p += vec3(
			snoise(p + random_float3_offset(0.0)),
			snoise(p + random_float3_offset(1.0)),
			snoise(p + random_float3_offset(2.0))) * distortion;
	}
	return fbm(p, detail, rough, lac);
}
