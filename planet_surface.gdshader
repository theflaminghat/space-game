shader_type spatial;

// A planet's surface map, mapped so that the poles of the sphere mesh do not smear it.
//
// A SphereMesh has a fan of triangles at each pole whose vertices all sit on the pole itself but
// carry different u coordinates, so each triangle smears one slice of the map into a wedge and
// the pole shows a star of streaks.  Here the map coordinates are not interpolated from the
// vertices at all: each fragment works out its own longitude and latitude from its direction from
// the planet's centre, using the same layout SphereMesh generates (u = atan(x, z) / TAU,
// v = acos(y) / PI), so the map lands exactly where it did and is continuous right up to the pole.
//
// Near a pole each row of texels is squeezed into a small ring, so a pixel spans many texels along
// latitude and few along longitude.  The map is filtered anisotropically (16x, project.godot),
// which samples along the long side of that footprint and picks its level of detail from the short
// side, so the poles stay as sharp as the rest of the map up to 86 degrees of latitude, where the
// squeeze passes 16:1.  This used to average each sample over a blurrier mip level from 70 degrees
// upward, which washed out the polar regions.
//
// Otherwise a plain lit surface, matching the StandardMaterial3D it replaces (see planet.gd).
// Also used for moons.
//
// In the Dyson swarm's shade (swarm_shade.gdshaderinc): the star's light on it is what gets past the
// swarm's rings, so a body behind a closed ring is dark.  Its own light — a moon's self-light, the
// glow of a world taken apart — is not the star's, and is left as it is.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
// Faint self-light, as a fraction of the surface colour, so a small body stays readable on its
// night side (the moons use it; the planets leave it at 0).
uniform float self_light : hint_range(0.0, 1.0) = 0.0;

// ── A world being taken apart ────────────────────────────────────────────────
//
// The surface map is the body's outermost layer — its crust, or a giant's cloud tops — and it goes
// with that layer.  strip_mix is how much of the layer has been taken: the map is eaten away in
// patches that spread as it climbs, and at 1 nothing of it is left.  Nothing of it is carried
// down either.  The exposed material, hot silicate and then iron, takes its structure from a noise
// field on the body itself (object space, so it turns with the planet) rather than a flat colour,
// which would read as a billiard ball: cooling plates with hot seams between them while the mantle
// is open, and grain in the metal once the core comes up.
//
// Driven from disassembly.gd's look().  All zero on an untouched world, which is every world in
// a run that never does this.
uniform float strip_mix : hint_range(0.0, 1.0) = 0.0;
uniform vec4 strip_color : source_color = vec4(1.0);
uniform float strip_glow : hint_range(0.0, 1.0) = 0.0;
uniform float strip_metallic : hint_range(0.0, 1.0) = 0.0;

#include "res://swarm_shade.gdshaderinc"

varying vec3 local_pos;

// Value noise and a few octaves of it, for the exposed material.  Only ever evaluated on a body
// being taken apart: the strip branch below is skipped outright on every other.
float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash13(i), hash13(i + vec3(1.0, 0.0, 0.0)), u.x),
			mix(hash13(i + vec3(0.0, 1.0, 0.0)), hash13(i + vec3(1.0, 1.0, 0.0)), u.x), u.y),
		mix(mix(hash13(i + vec3(0.0, 0.0, 1.0)), hash13(i + vec3(1.0, 0.0, 1.0)), u.x),
			mix(hash13(i + vec3(0.0, 1.0, 1.0)), hash13(i + vec3(1.0, 1.0, 1.0)), u.x), u.y),
		u.z);
}

float fbm(vec3 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int o = 0; o < 4; o++) {
		sum += amp * vnoise(p);
		p = p * 2.03 + vec3(17.1, 5.3, 9.7);
		amp *= 0.5;
	}
	return sum / 0.9375;           // the four amplitudes' sum, so it spans 0..1
}

void vertex() {
	local_pos = VERTEX;          // object space, so the map turns with the planet
}

void fragment() {
	// Before any branch: it takes a derivative.  There is no ambient light here, so scaling what the
	// surface reflects scales all the starlight on it; the highlight is scaled with it.
	float shade = swarm_transmission((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	SPECULAR = 0.5 * shade;
	vec3 n = normalize(local_pos);
	// Longitude is undefined exactly on the axis; any value will do there.
	float theta = length(n.xz) > 1e-6 ? atan(n.x, n.z) / TAU : 0.0;   // -0.5 .. 0.5
	vec2 uv = vec2(fract(theta), acos(clamp(n.y, -1.0, 1.0)) / PI);

	// Screen-space derivatives for the filtering.  u jumps from 1 back to 0 at the map's seam,
	// which would read as an enormous derivative and draw a blurred line down it, so u is also
	// measured with the jump moved to the far side of the planet and the smaller of the two
	// derivatives is kept.
	float ua = fract(theta);
	float ub = theta;                                        // seam at ±0.5 instead of 0/1
	vec2 dx = vec2(abs(dFdx(ua)) < abs(dFdx(ub)) ? dFdx(ua) : dFdx(ub), dFdx(uv.y));
	vec2 dy = vec2(abs(dFdy(ua)) < abs(dFdy(ub)) ? dFdy(ua) : dFdy(ub), dFdy(uv.y));
	// Right on a pole a pixel quad can straddle the axis, and u then differs across it by up to
	// half the ring.  Taken at face value that selects the map's last mip level, the average of
	// the whole planet, and paints a grey speck on the pole.  The footprint along latitude is held
	// to the 16:1 the filtering samples, so the level comes from the footprint along longitude.
	vec2 size = vec2(textureSize(albedo_tex, 0));
	float du_max = 16.0 * max(abs(dx.y), abs(dy.y)) * size.y / size.x;
	dx.x = clamp(dx.x, -du_max, du_max);
	dy.x = clamp(dy.x, -du_max, du_max);

	vec4 tex = textureGrad(albedo_tex, uv, dx, dy);
	vec3 surf = albedo_color.rgb * tex.rgb;
	if (strip_mix <= 0.0) {
		ALBEDO = surf * shade;
		EMISSION = surf * self_light;
		ROUGHNESS = 1.0;
		METALLIC = 0.0;
	} else {
		// Where the surface has been taken yet.  A threshold on a noise field, so it goes in
		// patches that spread and join; offset so that none of it is gone at 0 and all of it at 1.
		float patches = fbm(n * 3.0 + vec3(11.0));
		float gone = smoothstep(patches - 0.06, patches + 0.06, strip_mix * 1.12 - 0.06);
		// What is under it, from the noise and not from the map: plates, the seams between
		// them, and a finer grain over both.
		float plates = fbm(n * 5.0);
		float seam = 1.0 - smoothstep(0.0, 0.07, abs(plates - 0.5));
		float grain = fbm(n * 24.0 + vec3(3.7));
		vec3 exposed = strip_color.rgb * (0.70 + 0.55 * grain);
		vec3 albedo = mix(surf, exposed, gone);
		ALBEDO = albedo * shade;
		// The seams glow hottest and the plates between them have crusted over.  strip_glow is
		// zero by the time the core is up, so the metal does not glow at all.
		float heat = strip_glow * gone * (0.35 + 1.6 * seam);
		EMISSION = albedo * max(self_light, heat);
		// Exposed rock is rough; exposed iron is not.
		ROUGHNESS = mix(1.0, 0.35, strip_metallic * gone);
		METALLIC = strip_metallic * gone;
	}
}
