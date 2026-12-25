shader_type spatial;
// The city as the SpriteStage sees it: depth and no colour, so what stands in
// front of a fighter leaves a hole in its picture and the board shows through.
// `focus` and `cut_camera` open the same cutaway around the selected character
// as tokyo_building.gdshader does (keep the two tests alike).
render_mode unshaded, depth_draw_always, shadows_disabled, fog_disabled;

uniform vec4 focus = vec4(0.0);
uniform vec3 cut_camera = vec3(0.0);

void fragment() {
	if (focus.w > 0.0 && distance(INV_VIEW_MATRIX[3].xyz, cut_camera) < 0.5) {
		vec3 fv = (VIEW_MATRIX * vec4(focus.xyz, 1.0)).xyz;
		if (VERTEX.z > fv.z + 0.4 && length(VERTEX.xy - fv.xy) < focus.w * 0.9) {
			discard;
		}
	}
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
