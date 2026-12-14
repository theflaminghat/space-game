shader_type spatial;

// The belts' rocks (AsteroidBelt._make_asteroid_material): plain rough rock in each one's own
// colour, its MultiMesh instance colour, as the StandardMaterial3D they replace was — and in the
// Dyson swarm's shade, as the planets are, so a belt does not stay lit round a star the swarm has
// closed.

#include "res://swarm_shade.gdshaderinc"

void fragment() {
	float shade = swarm_transmission((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	ALBEDO = COLOR.rgb * shade;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	SPECULAR = 0.5 * shade;
}
