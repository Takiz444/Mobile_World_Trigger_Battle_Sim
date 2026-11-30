shader_type canvas_item;
// PixelToon palette pass: snaps the rendered 3D world (and its effects) to the
// 16 DOS colors of DosStyle.PALETTE, one art pixel at a time, with 4x4
// ordered (Bayer) dithering between the two nearest colors. Drawn on a
// CanvasLayer under the HUD, so UI keeps its exact palette colors.
// Plain canvas_item + screen texture: works on Forward+ and WebGL 2.

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float pixel = 3.0;           // window pixels per art pixel (PixelToon.PIXEL_SIZE)
uniform float dither = 0.22;         // 0 = flat posterize (EGA look), 1 = full ordered dither
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform float lift = 1.0;            // brightness before snapping
uniform float saturate = 1.35;       // push mid-tones toward the palette's colors, away from greys

const vec3 PAL[16] = vec3[16](
	vec3(0.0, 0.0, 0.0), vec3(0.0, 0.0, 0.667), vec3(0.0, 0.667, 0.0), vec3(0.0, 0.667, 0.667),
	vec3(0.667, 0.0, 0.0), vec3(0.667, 0.0, 0.667), vec3(0.667, 0.333, 0.0), vec3(0.667, 0.667, 0.667),
	vec3(0.333, 0.333, 0.333), vec3(0.333, 0.333, 1.0), vec3(0.333, 1.0, 0.333), vec3(0.333, 1.0, 1.0),
	vec3(1.0, 0.333, 0.333), vec3(1.0, 0.333, 1.0), vec3(1.0, 1.0, 0.333), vec3(1.0, 1.0, 1.0)
);

const float BAYER[16] = float[16](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
);

float dist2(vec3 a, vec3 b) {
	vec3 d = a - b;
	return 2.0 * d.r * d.r + 4.0 * d.g * d.g + 3.0 * d.b * d.b;
}

void fragment() {
	vec2 art = SCREEN_PIXEL_SIZE * pixel;
	vec2 cell = floor(SCREEN_UV / art);
	vec3 col = texture(screen_tex, (cell + 0.5) * art).rgb * lift;
	float grey = dot(col, vec3(0.299, 0.587, 0.114));
	col = clamp(mix(vec3(grey), col, saturate), 0.0, 1.0);

	// The two nearest palette colors, and how far between them col sits.
	int i0 = 0;
	int i1 = 0;
	float d0 = 1e9;
	float d1 = 1e9;
	for (int i = 0; i < 16; i++) {
		float d = dist2(col, PAL[i]);
		if (d < d0) {
			d1 = d0; i1 = i0;
			d0 = d; i0 = i;
		} else if (d < d1) {
			d1 = d; i1 = i;
		}
	}
	int bx = int(mod(cell.x, 4.0));
	int by = int(mod(cell.y, 4.0));
	float threshold = (BAYER[by * 4 + bx] + 0.5) / 16.0;
	float t = sqrt(d0) / max(sqrt(d0) + sqrt(d1), 1e-5); // 0 at the nearest, 0.5 halfway
	vec3 snapped = (t * 2.0 * dither > threshold) ? PAL[i1] : PAL[i0];
	COLOR = vec4(mix(texture(screen_tex, SCREEN_UV).rgb, snapped, strength), 1.0);
}
