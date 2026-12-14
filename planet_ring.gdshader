shader_type spatial;

// A gas giant's rings (Planet._create_rings): unlit, in their vertices' colours and alpha, as the
// StandardMaterial3D they replace was — and in the Dyson swarm's shade, as the planet they go round
// is, so a giant behind a closed ring does not sit dark inside rings still lit.

render_mode unshaded, blend_mix, depth_draw_opaque, cull_disabled, shadows_disabled;

#include "res://swarm_shade.gdshaderinc"

void fragment() {
	float shade = swarm_transmission((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	ALBEDO = COLOR.rgb * shade;
	ALPHA = COLOR.a;
}
