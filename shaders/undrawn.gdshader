// Draws nothing, in the camera's pass or a shadow's: laid over one surface of a mesh whose other
// surfaces stay (`Zone`, the haze volume of a v2 place, issue #24).
shader_type spatial;
render_mode unshaded;

void fragment() {
	discard;
}
