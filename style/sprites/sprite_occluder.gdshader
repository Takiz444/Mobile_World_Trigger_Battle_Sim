shader_type spatial;
// The city as the SpriteStage sees it: depth and no colour, so what stands in
// front of a fighter leaves a hole in its picture and the board shows through.
// The lens cutouts open here exactly as in the city's own shaders.
render_mode unshaded, depth_draw_always, shadows_disabled, fog_disabled;

#include "res://levels/board/lens_cutout.gdshaderinc"

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (lens_cuts(wpos, VERTEX, VIEW_MATRIX, INV_VIEW_MATRIX[3].xyz)) {
		discard;
	}
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
