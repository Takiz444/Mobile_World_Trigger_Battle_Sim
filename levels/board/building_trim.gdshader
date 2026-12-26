shader_type spatial;
// Parapets and rooftop equipment of the legacy sheet city (CityBuildings):
// one plain colour, with the lens cutout.

#include "res://levels/board/lens_cutout.gdshaderinc"

uniform vec3 albedo : source_color = vec3(0.58, 0.6, 0.64);
uniform float roughness_value = 0.8;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (lens_cuts(wpos, VERTEX, VIEW_MATRIX, INV_VIEW_MATRIX[3].xyz)) {
		discard;
	}
	ALBEDO = albedo;
	ROUGHNESS = roughness_value;
}
