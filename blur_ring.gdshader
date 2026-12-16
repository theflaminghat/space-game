shader_type spatial;

// The colour of a blur ring: what something going round too fast to see smears into
// (Planet.blur_sweep_mesh).
//
//   COLOUR. Each vertex carries the colour of the side of the thing that faces its way: what it
//   turns toward the centre of its orbit, away from it, or up and down the axis — its own
//   surfaces' colours, averaged over their area (Planet.swept_look).  So a Dyson swarm's ring is
//   the blue of its cells on the inside and the gold of its blankets on the outside.
//   LIGHT. Lit by the star's lamps and nothing else, so it is as bright as the star makes it, and
//   black on its night side: diffuse, and the highlight its own surfaces would catch, from each
//   vertex's (roughness, metallic) in UV — the same average as its colour, so glossy panels' rings
//   shine as they do and a planet's tube is as matte as the planet.  And dimmed by the swarm's
//   shade, as a planet is, unless it is one of the swarm's own rings.
//   COVERAGE. How much of what is behind it the ring hides is how much of the orbit's length the
//   things on it take up: the node's own transparency (Planet.set_blur_coverage), which Godot
//   hands this pass as ALPHA's starting value.  A closed ring hides everything.
//
// After a depth-only pass from closed rings (blur_depth.gdshader), so nothing behind a closed ring
// is drawn, and every ring short of one is, each taking its own share of what is behind it.  It
// writes no depth itself, or the nearest of two crossing rings would hide the other.
//
// HALVES. Each ring is drawn twice (Planet.pair_blur_ring), its faces turned out from the centre
// it goes round in one draw and its faces turned in in the other, by `blur_half` — so the two can
// be sorted apart.  Seen from outside, the faces turned in are the far side, and are drawn first.

render_mode blend_mix, depth_draw_never, cull_back, diffuse_lambert, specular_schlick_ggx, shadows_disabled;

#include "res://swarm_shade.gdshaderinc"

// Off for the swarm's own rings: they are what casts it.
uniform bool in_swarm_shade = true;

#include "res://blur_half.gdshaderinc"

void vertex() {
	v_blur_side = dot(NORMAL, VERTEX);
}

void fragment() {
	// Before any branch: it takes a derivative.
	float shade = swarm_transmission((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	if (!in_blur_half()) {
		discard;
	}
	float lit = in_swarm_shade ? shade : 1.0;
	ALBEDO = COLOR.rgb * lit;
	ROUGHNESS = UV.x;
	METALLIC = UV.y;
	SPECULAR = 0.5 * lit;
	// ALPHA comes in as 1 - the node's transparency, which is the coverage: kept, not set.
	ALPHA *= COLOR.a;
}
