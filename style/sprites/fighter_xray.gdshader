shader_type spatial;
// The part of a FighterSprite that something hides: its shape in every other
// sheet pixel, in the team colour, so a character inside or behind a building
// stays trackable (unit_xray.gdshader does this for the 3D figures). Drawn
// after the buildings and before any fighter: only buildings and props count
// as "in front".
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_inverted, shadows_disabled, fog_disabled;

uniform sampler2D atlas : filter_nearest, repeat_disable;
uniform vec2 cell = vec2(96.0);
uniform vec2 pivot = vec2(48.0, 71.0);
uniform vec2 origin = vec2(0.0);
uniform vec2 texel = vec2(0.025);
uniform float pull = 0.4;
uniform vec4 color : source_color = vec4(0.33, 1.0, 1.0, 1.0);

void vertex() {
	vec2 p = (VERTEX.xy - pivot) * texel;
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 back = INV_VIEW_MATRIX[2].xyz;
	float level = max(length(back.xz), 0.05);
	vec3 at = MODEL_MATRIX[3].xyz + right * p.x;
	at += p.y < 0.0 ? vec3(0.0, -p.y / level, 0.0) : vec3(back.x, 0.0, back.z) / level * p.y / max(back.y, 0.05);
	vec4 v = VIEW_MATRIX * vec4(at, 1.0);
	v.z += pull;
	POSITION = PROJECTION_MATRIX * v;
	UV = VERTEX.xy;
}

void fragment() {
	ivec2 at = ivec2(floor(UV));
	if (texelFetch(atlas, ivec2(origin) + clamp(at, ivec2(0), ivec2(cell) - 1), 0).a < 0.5 || ((at.x + at.y) & 1) == 1) {
		discard;
	}
	ALBEDO = color.rgb;
	ALPHA = 1.0;
}
