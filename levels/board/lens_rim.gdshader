shader_type spatial;
// The ring round a lens cutout (LensCutouts), over everything in the 3D
// picture: two steps of the team's colour (the instance's) and one of ink,
// on the same pixel steps as the hole's edge (lens_cutout.gdshaderinc). Where
// lenses overlap the holes join: no ring runs through another one's hole.
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform int lens_n = 0;
uniform vec4 lens_at[6];
uniform float lens_step = 0.1;

varying vec2 off;
varying flat float radius;

void vertex() {
	// The quad is 2 x 2, scaled to the radius and three steps more.
	radius = length(MODEL_MATRIX[0].xyz) - 3.0 * lens_step;
	off = VERTEX.xy * length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	float d = length((floor(off / lens_step) + 0.5) * lens_step);
	if (radius <= 0.0 || d < radius || d >= radius + 3.0 * lens_step) {
		discard;
	}
	for (int i = 0; i < 6; i++) {
		if (i >= lens_n) {
			break;
		}
		vec2 to = VERTEX.xy - (VIEW_MATRIX * vec4(lens_at[i].xyz, 1.0)).xy;
		if (length((floor(to / lens_step) + 0.5) * lens_step) < lens_at[i].w) {
			discard;
		}
	}
	vec3 c = d < radius + 2.0 * lens_step ? COLOR.rgb : vec3(0.0);
	ALBEDO = OUTPUT_IS_SRGB ? c : mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
	ALPHA = 1.0;
}
