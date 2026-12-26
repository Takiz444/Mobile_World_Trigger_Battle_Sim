shader_type spatial;
// Lit, vertex-colored low-poly surfaces of the Tokyo city (ground, water,
// street furniture, landmarks). Vertex / MultiMesh instance colors are sRGB.
// Outside the play area everything is shaded out (tokyo_common).

#include "res://levels/board/tokyo_common.gdshaderinc"
#include "res://levels/board/lens_cutout.gdshaderinc"

uniform float roughness_value = 0.85;
uniform float specular_value = 0.3;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (lens_cuts(wpos, VERTEX, VIEW_MATRIX, INV_VIEW_MATRIX[3].xyz)) {
		discard;
	}
	vec3 alb;
	vec3 em;
	fog_out(outside_shade(grade(COLOR.rgb), wpos), vec3(0.0), wpos, alb, em);
	ALBEDO = alb;
	EMISSION = em;
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
}

// PixelToon: banded diffuse, no smooth specular (see toon_light_add in tokyo_common).
void light() {
	toon_light_add(NORMAL, LIGHT, LIGHT_COLOR, ATTENUATION, DIFFUSE_LIGHT);
}
