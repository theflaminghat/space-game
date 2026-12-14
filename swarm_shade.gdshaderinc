// The Dyson swarm's shade: how much of the star's light gets past the swarm's rings to a point.
//
// Each ring is a band round the star, as tall as its widest panel, and covers `coverage` of it on
// average: its panels' share of the ring's length (SwarmShade, DysonSwarm.lane_coverage).  Light
// leaving the star in a direction inside a band gets through the band's gaps, 1 - coverage of it,
// and light inside several bands through each in turn.  Judged by direction from the star's CENTRE,
// as the swarm itself is laid out: a closed ring stops everything in its band, and a closed swarm
// everything.  The star is drawn far larger than the swarm's radius allows for — its lamps sit two
// thirds of the way out to the innermost ring — so a shadow cast from the lamps themselves could
// never be complete: the lamps above and below a closed ecliptic ring would light the planets past it.
//
// Set by SwarmShade on every material whose shader includes this, and left at no rings otherwise.

#define SWARM_MAX_RINGS 32

uniform int swarm_ring_count = 0;
uniform vec3 swarm_center = vec3(0.0);
// xyz: the normal of the ring's plane, in world space.  w: how much of its band it covers.
uniform vec4 swarm_ring[SWARM_MAX_RINGS];
// x: the sine of the angle the band spans either side of its plane, seen from the star.
// y: the ring's radius, in world units; nothing inside it is in its shade.
uniform vec2 swarm_band[SWARM_MAX_RINGS];

// How much of the star's light reaches `world_pos`: 1 in the open, 0 behind a closed ring.  The
// band's edge is drawn across a pixel, so it does not crawl.
float swarm_transmission(vec3 world_pos) {
	vec3 rel = world_pos - swarm_center;
	float dist = max(length(rel), 1e-6);
	vec3 d = rel / dist;
	// Taken out here: a derivative inside the loop, whose count comes from a uniform but whose
	// branches do not, is undefined.
	float px = max(length(fwidth(d)), 1e-5);
	float t = 1.0;
	for (int k = 0; k < swarm_ring_count; k++) {
		vec4 ring = swarm_ring[k];
		vec2 band = swarm_band[k];
		float inside = 1.0 - smoothstep(band.x - px, band.x + px, abs(dot(d, ring.xyz)));
		inside *= step(band.y, dist);
		t *= 1.0 - ring.w * inside;
	}
	return t;
}
