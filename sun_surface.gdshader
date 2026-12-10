shader_type spatial;
render_mode unshaded, cull_back;

// The Sun's photosphere: convection cells that boil and renew, sunspots in the mid-latitude
// belts, the whole surface turning, and the limb darkening and reddening towards the edge.
//
// The cells are one continuous pattern, worked out here in 3D: a lattice of cell centres fills
// space, and the sphere's surface slices through their Voronoi cells.  Nothing is laid onto the
// sphere, so there are no seams where projections meet and nothing pinches at the poles.  Each
// centre goes round a small closed loop of its own, at its own speed, so the cells swell, shrink,
// and come and go as their centres move towards and away from the surface; nothing is ever
// swapped for something else.
//
// Cheap on purpose: 27 lattice cells a fragment, each a hash, a sine and a distance, and no
// texture reads for the cells.  The spots are three reads of a small smooth noise map planet.gd
// makes once.  Where a cell is smaller than a few pixels the cells fade to their average and are
// not worked out at all, and faster than the eye can follow the whole surface is drawn as its
// average and costs none of it (`blurred`).  The CPU's share is one float a frame.
//
// The cells are flat plates of the star's colour with sharp dark lanes between them, not a
// gradient: anything within LANE_EDGE of a cell's edge, along the surface, is lane, anti-aliased
// over a pixel.
//
// The whole disc is drawn GAIN times as bright as base_color and clipped at 1.  The material
// has no emission and the scene's tonemapping is linear, so the clip is per channel: today's Sun's
// cells go white-hot, while a red giant, whose green and blue are a few percent of its red, keeps
// its hue.  The old emissive disc was up to 16 times over and clipped a red giant to yellow (see
// Planet.sun_disc_color); this is a fraction of that.

// The star's colour, from its stage of life (Planet._update_sun_appearance).
uniform vec4 base_color : source_color = vec4(1.0);
// Smooth fractal noise: where the spots are.
uniform sampler2D spot_tex : filter_linear_mipmap, repeat_enable;
// Where the animation is in its loop, 0 to 1.  Advanced by planet.gd at the game's speed, and
// wrapped, so it never grows large enough to lose float precision.  Every
// motion below makes a whole number of cycles per loop, so the wrap is invisible.
uniform float phase = 0.0;
// Lattice cells per unit of the sphere's radius: how small the cells are.  A giant has a few huge
// ones.
uniform float cell_scale = 20.0;
// How strongly the cells show: 1 for a star with a convecting surface, near 0 for a white dwarf.
uniform float cell_contrast : hint_range(0.0, 1.0) = 1.0;
// How much of the spot pattern shows.
uniform float spot_amount : hint_range(0.0, 1.0) = 1.0;
// The game is running too fast for the surface to be followed (Planet.sun_blurred): draw what the
// eye would see of it, its average, and work none of it out.  The same branch for every fragment,
// so the GPU really does skip the work.
uniform bool blurred = false;

// Loops per animation loop of an average cell centre.  At 1x one loop is planet.gd's
// SUN_LOOP_SECONDS (4096 s), and it runs as fast as the game does: a centre goes round in about
// 16 s at 1x (planet.gd SUN_CELL_CYCLES), each at its own whole number of times per loop between
// three quarters and one and a half times this.
const float CELL_CYCLES = 256.0;
const float TURNS = 48.0;          // one rotation every 85 s at 1x
const float SPOT_DRIFT = 6.0;      // the spot pattern wanders a map tile every 11 min at 1x
// How far a cell's centre sits from the middle of its lattice cell, and the size of the loop it
// goes round, both in lattice cells.  Together under a half, so each centre stays in its own
// lattice cell and the 27 nearest cells are always enough.
const float JITTER = 0.5;
const float ORBIT = 0.22;
// Half a lane's width, in lattice cells along the surface: anything this close to a cell's edge is
// lane.  About a sixth of the surface, a thin line round each cell.
const float LANE_EDGE = 0.04;
// The darkness of a lane between cells, and its cooler, oranger tint.
const vec3 LANE = vec3(0.58, 0.46, 0.36);
// A spot's outer ring: darker, and browner, being cooler.
const vec3 PENUMBRA = vec3(0.72, 0.62, 0.52);
// The cells' average tone, what they blur into: the mean of the plates and lanes over the surface
// (tests/verify_sun_surface.gd measures it), so the disc neither brightens nor darkens when the
// detail goes.
const vec3 CELL_MEAN = vec3(0.93, 0.91, 0.89);
// Limb darkening per channel, I = 1 - u (1 - mu): the Sun's own coefficients in red, green and
// blue are about these, which is why its edge is dimmer and more orange than its middle.
const vec3 LIMB_U = vec3(0.45, 0.60, 0.72);
// How much brighter than base_color the disc is drawn, before the clip at 1.
const float GAIN = 1.4;
// Lattice cells per pixel at which the cells start to fade to their average, and are gone: a cell
// a few pixels across is no longer a cell but shimmer.
const vec2 FADE = vec2(0.15, 0.35);

varying vec3 surf;

void vertex() {
	// The surface turns about the star's axis.  Rotating each vertex rather than each fragment
	// costs nothing per pixel, and rotation is linear, so the interpolation agrees.
	float a = TAU * TURNS * phase;
	float c = cos(a);
	float s = sin(a);
	surf = vec3(c * VERTEX.x + s * VERTEX.z, VERTEX.y, -s * VERTEX.x + c * VERTEX.z);
}

// Three numbers in 0..1 from a lattice cell, the same every frame (Dave Hoskins' hash without
// sine, which holds up in single precision).
vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

// Where the lattice cell `cell`'s centre is at this phase, from the cell's corner.  It sits
// JITTER-scattered about the cell's middle and goes round a loop ORBIT across, a whole number of
// times per animation loop.
vec3 centre(vec3 cell) {
	vec3 h = hash33(cell);
	// The loop's speed and its start on each axis, stirred out of the same three numbers rather
	// than hashed again.
	vec3 g = fract(h.yzx * 7.31 + h.zxy * 3.17);
	float k = floor(CELL_CYCLES * (0.75 + 0.75 * g.x));
	vec3 turn = fract(k * phase + g);
	return vec3(0.5) + JITTER * (h - 0.5) + ORBIT * sin(TAU * turn);
}

// How far `p`, on the sphere of radius cell_scale whose normal there is `n`, is from the edge of
// its cell, measured along the surface, in lattice cells.  The gap between the distances to the
// nearest and second-nearest centre is 0 on the boundary between them; divided by how fast it grows
// along the surface it is the distance to that boundary.  The gap alone made a lane wide wherever a
// boundary met the surface at a glancing angle, since it grows slowly there.
float cell_edge(vec3 p, vec3 n) {
	vec3 c = floor(p);
	vec3 f = p - c;
	float d1 = 9.0;
	float d2 = 9.0;
	vec3 r1 = vec3(1.0);
	vec3 r2 = vec3(1.0);
	for (int z = -1; z <= 1; z++) {
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec3 o = vec3(float(x), float(y), float(z));
				vec3 r = o + centre(c + o) - f;
				float d = dot(r, r);
				bool nearest = d < d1;
				bool second = d < d2;
				r2 = nearest ? r1 : (second ? r : r2);
				d2 = nearest ? d1 : (second ? d : d2);
				r1 = nearest ? r : r1;
				d1 = nearest ? d : d1;
			}
		}
	}
	float l1 = sqrt(d1);
	float l2 = sqrt(d2);
	vec3 grow = r1 / l1 - r2 / l2;
	grow -= n * dot(grow, n);
	return (l2 - l1) / max(length(grow), 1.0e-3);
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

// What the cells and spots make of the star's colour at direction `n` from the centre: 1 on a
// cell, less on the lanes between cells and in the spots.
vec3 surface(vec3 n) {
	// How many lattice cells a pixel spans here, worked out before any branch so the derivative is
	// sound.  The distance to a cell's edge changes by one per lattice cell.
	vec3 p = n * cell_scale;
	float px = length(fwidth(p));
	float detail = 1.0 - smoothstep(FADE.x, FADE.y, px);
	vec3 cells = CELL_MEAN;
	if (detail > 0.0) {
		float aa = max(px, 1.0e-4);
		float plate = smoothstep(LANE_EDGE - aa, LANE_EDGE + aa, cell_edge(p, n));
		cells = mix(CELL_MEAN, mix(LANE, vec3(1.0), plate), detail);
	}
	vec3 f = mix(vec3(1.0), cells, cell_contrast);

	// Spots: the rare high peaks of the smooth map, kept to the belts either side of the
	// equator where sunspots form, with a dark core inside a browner ring.  The map is laid on
	// three ways and blended (triplanar); being smooth, it blends without a seam.
	vec3 w = tri_weights(n);
	float sp = tri(spot_tex, n * 1.4, w, vec2(3.0, 2.0) / 3.0 * SPOT_DRIFT * phase);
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
