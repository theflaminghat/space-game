shader_type spatial;
render_mode unshaded, cull_back;

// The Sun's photosphere: convection cells that flow and renew, sunspots in the mid-latitude
// belts, the whole surface turning, and the limb darkening and reddening towards the edge.
//
// Cheap on purpose.  Nothing is computed as noise here: it is all read out of two small seamless
// noise maps that planet.gd makes once at startup (a cellular map for the cells, a smooth one for
// the flow and the spots), so a fragment costs twelve texture reads and some arithmetic, and the
// CPU's whole share is one float a frame.  Faster than the eye can follow it is drawn as its average
// and costs none of the reads (`blurred`).  The maps are mipmapped, so a sun a few pixels across
// averages its cells out instead of shimmering.
//
// The maps are laid on the sphere three ways at once (triplanar) from the fragment's direction
// from the centre, rather than through the mesh's UVs, which pinch at the poles; the camera can
// look straight down on the system.
//
// The cells are flat plates of the star's colour with sharp dark lanes between them, not a
// gradient: each copy of the cell map is cut at LANE_EDGE, anti-aliased over a pixel.
//
// The whole disc is drawn GAIN times as bright as base_color and clipped at 1.  The material
// has no emission and the scene's tonemapping is linear, so the clip is per channel: today's Sun's
// cells go white-hot, while a red giant, whose green and blue are a few percent of its red, keeps
// its hue.  The old emissive disc was up to 16 times over and clipped a red giant to yellow (see
// Planet.sun_disc_color); this is a fraction of that.

// The star's colour, from its stage of life (Planet._update_sun_appearance).
uniform vec4 base_color : source_color = vec4(1.0);
// Cellular noise, F2 - F1: 0 on the boundaries between cells, rising about linearly away from them.
uniform sampler2D cell_tex : filter_linear_mipmap, repeat_enable;
// Smooth fractal noise: the direction the cells drift, and where the spots are.
uniform sampler2D flow_tex : filter_linear_mipmap, repeat_enable;
// Where the animation is in its loop, 0 to 1.  Advanced by planet.gd at the game's speed, and
// wrapped, so it never grows large enough to lose float precision.  Every
// motion below makes a whole number of cycles per loop, so the wrap is invisible.
uniform float phase = 0.0;
// Map tiles per unit of the sphere's radius: how big the cells are.  A giant has a few huge ones.
uniform float cell_scale = 1.2;
// How strongly the cells show: 1 for a star with a convecting surface, near 0 for a white dwarf.
uniform float cell_contrast : hint_range(0.0, 1.0) = 1.0;
// How much of the spot pattern shows.
uniform float spot_amount : hint_range(0.0, 1.0) = 1.0;
// The game is running too fast for the surface to be followed (Planet.sun_blurred): draw what the
// eye would see of it, its average, and read no maps at all.  The same branch for every fragment,
// so the GPU really does skip the reads.
uniform bool blurred = false;

// Cycles per loop of each motion.  At 1x one loop is planet.gd's SUN_LOOP_SECONDS (4096 s), and
// the loop runs as fast as the game does: at 20x the cells renew every 0.8 s.
const float FLOW_CYCLES = 256.0;   // the cells renew every 16 s at 1x (planet.gd SUN_FLOW_CYCLES)
const float TURNS = 48.0;          // one rotation every 85 s at 1x
const float SPOT_DRIFT = 6.0;      // the spot pattern wanders a map tile every 11 min at 1x
// The share of a flow cycle spent handing over to the other copy, at each end.  Short, since the
// two copies' lanes show at once while it lasts.
const float HANDOVER = 0.10;
// Where each flow cycle starts in the map, in 256ths of a tile (see FLOW_CYCLES).
const vec2 JUMP = vec2(97.0, 157.0) / 256.0;
// How far the cells drift in one flow cycle, in map tiles: about one cell.
const float FLOW_REACH = 0.04;
// Where a cell ends: below this in the cell map is lane.  0.06 makes lanes of about a sixth of the
// surface, a thin line round each cell.
const float LANE_EDGE = 0.06;
// The darkness of a lane between cells, and its cooler, oranger tint.
const vec3 LANE = vec3(0.58, 0.46, 0.36);
// A spot's outer ring: darker, and browner, being cooler.
const vec3 PENUMBRA = vec3(0.72, 0.62, 0.52);
// The cells' average tone, what they blur into: the mean over the cell map of what the lanes and
// middles above make of it (tests/verify_sun_surface.gd measures it), so the disc neither brightens
// nor darkens when the detail goes.
const vec3 CELL_MEAN = vec3(0.93, 0.91, 0.89);
// Limb darkening per channel, I = 1 - u (1 - mu): the Sun's own coefficients in red, green and
// blue are about these, which is why its edge is dimmer and more orange than its middle.
const vec3 LIMB_U = vec3(0.45, 0.60, 0.72);
// How much brighter than base_color the disc is drawn, before the clip at 1.
const float GAIN = 1.4;

varying vec3 surf;

void vertex() {
	// The surface turns about the star's axis.  Rotating each vertex rather than each fragment
	// costs nothing per pixel, and rotation is linear, so the interpolation agrees.
	float a = TAU * TURNS * phase;
	float c = cos(a);
	float s = sin(a);
	surf = vec3(c * VERTEX.x + s * VERTEX.z, VERTEX.y, -s * VERTEX.x + c * VERTEX.z);
}

vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / (w.x + w.y + w.z);
}

float tri(sampler2D tex, vec3 p, vec3 w, vec2 off) {
	return texture(tex, p.yz + off).r * w.x
		 + texture(tex, p.zx + off).r * w.y
		 + texture(tex, p.xy + off).r * w.z;
}

// 1 inside a cell, 0 on a lane, with the step spread over a pixel so the lines do not crawl.
float plate(float cells) {
	float aa = max(fwidth(cells), 1.0e-4);
	return smoothstep(LANE_EDGE - aa, LANE_EDGE + aa, cells);
}

// The cells as plates and lanes, triplanar.  Each of the three projections is cut on its own
// before they are blended, and the blend is kept to a narrow seam: averaging two projections' raw
// values first gave neither one's cells but blots where both happened to be low.
float tri_plate(vec3 p, vec3 w, vec2 off) {
	vec3 k = w * w;
	k *= k;
	k /= k.x + k.y + k.z;
	return plate(texture(cell_tex, p.yz + off).r) * k.x
		 + plate(texture(cell_tex, p.zx + off).r) * k.y
		 + plate(texture(cell_tex, p.xy + off).r) * k.z;
}

// What the cells and spots make of the star's colour at direction `n` from the centre: 1 in a
// cell's middle, less on the lanes between cells and in the spots.
vec3 surface(vec3 n) {
	vec3 w = tri_weights(n);

	// Which way the surface flows here: an angle read off the smooth map.  Within about a third of
	// a turn across a cell's neighbourhood, so the cells drift rather than being sheared into
	// streaks.
	float ang = tri(flow_tex, n * 0.6, w, vec2(0.0)) * TAU;
	vec2 dir = vec2(cos(ang), sin(ang)) * FLOW_REACH;

	// Two copies of the cell map, half a cycle apart, each drifting along the flow and fading
	// out as it is reset, so the cells move and are replaced without ever visibly jumping.  Each
	// copy is cut into plates and lanes before they are blended, so a lane is always a line.  Each
	// reset starts from a different place in the map, so the pattern renews rather than repeats.
	// The jump is in 256ths of a tile, so after the loop's 256 cycles it has come to whole tiles
	// and the wrap back to phase 0 lands where it left off; the copy still showing at that moment
	// would otherwise pop.
	float t = phase * FLOW_CYCLES;
	float t0 = fract(t);
	float t1 = fract(t + 0.5);
	// Each copy is shown alone for most of its cycle and handed over to the other in a short
	// crossfade around its reset: an even blend the whole way muddied the cells into each other.
	float k0 = smoothstep(0.0, HANDOVER, t0) * (1.0 - smoothstep(1.0 - HANDOVER, 1.0, t0));
	vec2 jump0 = JUMP * floor(t);
	vec2 jump1 = JUMP * floor(t + 0.5) + vec2(0.5);
	vec3 pc = n * cell_scale;
	float bright = tri_plate(pc, w, jump0 + dir * t0) * k0
				 + tri_plate(pc, w, jump1 + dir * t1) * (1.0 - k0);
	vec3 f = mix(vec3(1.0), mix(LANE, vec3(1.0), bright), cell_contrast);

	// Spots: the rare high peaks of the smooth map, kept to the belts either side of the
	// equator where sunspots form, with a dark core inside a browner ring.
	float sp = tri(flow_tex, n * 1.4, w, vec2(3.0, 2.0) / 3.0 * SPOT_DRIFT * phase);
	float lat = abs(n.y);
	float belt = smoothstep(0.08, 0.16, lat) * (1.0 - smoothstep(0.42, 0.55, lat));
	float ring = smoothstep(0.80, 0.83, sp) * belt * spot_amount;
	float core = smoothstep(0.85, 0.88, sp) * belt * spot_amount;
	f *= mix(vec3(1.0), PENUMBRA, ring);
	f *= 1.0 - 0.55 * core;
	return f;
}

void fragment() {
	vec3 col = base_color.rgb;
	if (blurred) {
		col *= mix(vec3(1.0), CELL_MEAN, cell_contrast);
	} else {
		col *= surface(normalize(surf));
	}

	// The limb: seen edge-on, the light comes from higher, cooler gas.
	float mu = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	col *= vec3(1.0) - LIMB_U * (1.0 - mu);

	ALBEDO = min(col * GAIN, vec3(1.0));
}
