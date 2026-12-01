shader_type spatial;
// PixelToon outline pass (Forward+ / Mobile only: needs the normal-roughness buffer, absent on WebGL).
// A full-screen quad, drawn in the transparent pass, that inks a pixel wherever its neighbour is much
// farther away (silhouette) or faces another way (crease). The 3D renders at the low pixel-art
// resolution, so every line is exactly one art pixel wide.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest, repeat_disable;
uniform vec3 line_color : source_color = vec3(0.07, 0.05, 0.12);
uniform float silhouette_depth = 0.6; // view-space units a neighbour must be farther by
uniform float crease_threshold = 0.55; // 1 - cos(angle) between neighbouring normals
uniform float crease_strength : hint_range(0.0, 1.0) = 0.55;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0); // full-screen, ignores the camera
}

float view_depth(vec2 uv, mat4 inv_proj) {
	vec4 p = inv_proj * vec4(uv * 2.0 - 1.0, textureLod(depth_tex, uv, 0.0).r, 1.0);
	return -p.z / p.w; // positive distance in front of the camera
}

vec3 view_normal(vec2 uv) {
	return normalize(textureLod(normal_tex, uv, 0.0).xyz * 2.0 - 1.0);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float zc = view_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec3 nc = view_normal(SCREEN_UV);
	float ink = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 o = i == 0 ? vec2(px.x, 0.0) : i == 1 ? vec2(-px.x, 0.0) : i == 2 ? vec2(0.0, px.y) : vec2(0.0, -px.y);
		vec2 uv = SCREEN_UV + o;
		// Ink only the nearer side of a depth step, so silhouettes stay one pixel wide.
		ink = max(ink, step(silhouette_depth, view_depth(uv, INV_PROJECTION_MATRIX) - zc));
		ink = max(ink, step(crease_threshold, 1.0 - dot(nc, view_normal(uv))) * crease_strength);
	}
	ALBEDO = line_color;
	ALPHA = ink;
}
