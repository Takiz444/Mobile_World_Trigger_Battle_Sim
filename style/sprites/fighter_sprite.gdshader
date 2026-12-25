shader_type spatial;
// A baked character standing on the board (FighterSprite), drawn by the
// SpriteStage's camera only: no light, fog, tone mapping or palette pass
// touches it, so the sheet's colours reach the screen as they are.
//
// The mesh is in sheet pixels (x right, y down, one cell). It always faces
// the camera on screen, but has the depth of an upright figure: what is above
// the feet stands on the vertical plane through them, what is below them lies
// on the ground toward the camera. So a wall behind a fighter never covers
// its head, and a roof never covers its feet.
//
// Several samples per screen pixel vote for shape and average for colour:
// at any zoom every sheet pixel keeps the same size on screen, and a whole
// number of screen pixels per sheet pixel shows it untouched.
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;

uniform sampler2D atlas : filter_nearest, repeat_disable;
uniform vec2 cell = vec2(96.0);      // sheet pixels
uniform vec2 pivot = vec2(48.0, 71.0);
uniform vec2 origin = vec2(0.0);     // the shown picture's corner in the atlas
uniform vec2 texel = vec2(0.025);    // metres per sheet pixel
uniform float pull = 0.4;            // metres toward the camera (depth only)

// Recoloured slots (see team_swap.gdshader).
uniform vec3 key[9];
uniform vec3 tone[9];
uniform vec4 flash = vec4(0.0);      // rgb over the whole figure, a = how much
uniform float solid = 1.0;           // share of the sheet pixels drawn (stealth)

const float BAYER[4] = float[4](0.0, 0.5, 0.75, 0.25);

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

vec4 picture(vec2 at) {
	if (at.x < 0.0 || at.y < 0.0 || at.x >= cell.x || at.y >= cell.y) {
		return vec4(0.0);
	}
	vec4 c = texelFetch(atlas, ivec2(origin + floor(at)), 0);
	for (int i = 0; i < 9; i++) {
		if (distance(c.rgb, key[i]) < 0.02) {
			c.rgb = tone[i];
			break;
		}
	}
	return c;
}

vec3 linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
}

void fragment() {
	vec2 wide = fwidth(UV);
	vec4 sum = vec4(0.0);
	for (int i = 0; i < 9; i++) {
		vec4 c = picture(UV + wide * (vec2(float(i % 3), float(i / 3)) - 1.0) / 3.0);
		sum += vec4(c.rgb * c.a, c.a);
	}
	ivec2 dot_at = ivec2(floor(UV)) & ivec2(1);
	if (sum.a < 4.5 || BAYER[dot_at.y * 2 + dot_at.x] >= solid) {
		discard;
	}
	vec3 c = mix(sum.rgb / sum.a, flash.rgb, flash.a);
	ALBEDO = OUTPUT_IS_SRGB ? c : linear(c);
	ALPHA = 1.0;
}
