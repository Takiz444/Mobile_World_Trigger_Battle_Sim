shader_type spatial;
// A character's x-ray silhouette (BoardUnits): drawn only where something
// stands between it and the camera (inverted depth test), so a character
// inside or behind a building stays trackable. The surface is pulled toward
// the camera first (`pull`, metres), so the character's own parts (an arm in
// front of the torso, a cape behind it) never count as "in front": only
// buildings and props further away do.
render_mode unshaded, depth_draw_never, depth_test_inverted, cull_back, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.33, 1.0, 1.0, 0.45);
uniform float pull = 0.7;

void vertex() {
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v.z += pull;
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
