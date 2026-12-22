// The lamps' light come back off the room (issue #24), worked out from the lamps themselves at every
// pixel, because a loop dims, kills and brightens them: LoopFade.bounce sets the uniforms each loop.
// A fit, not a light transport: each lamp's bounce arrives from around the lamp, most on what faces
// it, and nothing stands in its way. `just shader-check` holds it to values worked out by hand.

const int BOUNCE_MAX = 64; // LoopFade.BOUNCE_MAX
uniform int bounce_count = 0;
uniform vec4 bounce_at[64]; // where, in Godot's world, and the spread squared, m^2
uniform vec3 bounce_light[64]; // scene-linear

// What reaches p, for a surface whose unit normal (or a mirror's reflected ray) is `facing`.
vec3 bounced_light(vec3 p, vec3 facing) {
	vec3 light = vec3(0.0);
	for (int i = 0; i < min(bounce_count, BOUNCE_MAX); i++) {
		vec3 to = bounce_at[i].xyz - p;
		float d2 = dot(to, to);
		float faced = 0.5 + 0.5 * dot(facing, to) / sqrt(max(d2, 1e-6));
		light += bounce_light[i] * faced / (d2 + bounce_at[i].w);
	}
	return light;
}
