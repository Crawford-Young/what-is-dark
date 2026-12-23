// A record with transmission: blended over what stands behind it, fade and all. Sorted by object,
// as Godot does every blended surface. The depth prepass is there for the shadow: Godot gives a
// blended surface none without it, and Cycles stops a lamp's direct light at glass.
shader_type spatial;
render_mode blend_mix, depth_prepass_alpha;

#define GLASS
#include "course_pattern.gdshaderinc"
