shader_type spatial;

// The pass ahead of a blur ring's colour (Planet._blur_depth_material): depth and no colour, from
// a CLOSED ring only.
//
// A closed ring hides everything behind it, other rings included, so its depth goes down before
// any ring's colour and whatever is behind it fails the depth test.  A ring that is not closed lets
// part of the light through, and so does every one behind it: it writes nothing here, and every
// stretch of every such ring a line of sight crosses is drawn, each taking its own share of what
// is behind it — two rings of a quarter each leave nine sixteenths, not three quarters.
//
// How much a ring covers is the node's transparency (Planet.set_blur_coverage), which Godot hands
// every pass as ALPHA's starting value.

render_mode unshaded, blend_mix, depth_draw_always, cull_back, shadows_disabled;

#include "res://blur_half.gdshaderinc"

void vertex() {
	v_blur_side = dot(NORMAL, VERTEX);
}

void fragment() {
	if (ALPHA < 0.999) {
		discard;
	}
	if (!in_blur_half()) {
		discard;
	}
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
