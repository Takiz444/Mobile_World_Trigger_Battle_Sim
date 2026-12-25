shader_type canvas_item;
// PixelToon palette pass: snaps the rendered 3D world (and its effects) to the
// 16 DOS colors of DosStyle.PALETTE and the world's 16 mid-tones
// (DosStyle.WORLD_TONES), one art pixel at a time, with optional 4x4 ordered
// (Bayer) dithering between the two nearest colors. Drawn on a CanvasLayer
// under the HUD, so UI keeps its exact palette colors. Menus use the first 16
// only, and leave the others where they already are. test/dos_style_test checks this table against DosStyle.
// Plain canvas_item + screen texture: works on Forward+ and WebGL 2.

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float pixel = 3.0;           // window pixels per art pixel (PixelToon.PIXEL_SIZE)
uniform float dither = 0.22;         // 0 = flat posterize (EGA look), 1 = full ordered dither
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform float lift = 1.0;            // brightness before snapping
uniform float saturate = 1.35;       // push mid-tones toward the palette's colors, away from greys
uniform int colors = 16;             // how much of the table to use: 16 (menus) or 32 (world)

const vec3 PAL[32] = vec3[32](
	vec3(0.0, 0.0, 0.0), vec3(0.0, 0.0, 0.667), vec3(0.0, 0.667, 0.0), vec3(0.0, 0.667, 0.667),
	vec3(0.667, 0.0, 0.0), vec3(0.667, 0.0, 0.667), vec3(0.667, 0.333, 0.0), vec3(0.667, 0.667, 0.667),
	vec3(0.333, 0.333, 0.333), vec3(0.333, 0.333, 1.0), vec3(0.333, 1.0, 0.333), vec3(0.333, 1.0, 1.0),
	vec3(1.0, 0.333, 0.333), vec3(1.0, 0.333, 1.0), vec3(1.0, 1.0, 0.333), vec3(1.0, 1.0, 1.0),
	vec3(0.149, 0.153, 0.176), vec3(0.208, 0.212, 0.239), vec3(0.278, 0.278, 0.310), vec3(0.400, 0.392, 0.373),
	vec3(0.490, 0.478, 0.447), vec3(0.596, 0.580, 0.541), vec3(0.173, 0.290, 0.173), vec3(0.247, 0.384, 0.220),
	vec3(0.345, 0.486, 0.282), vec3(0.353, 0.227, 0.188), vec3(0.514, 0.333, 0.267), vec3(1.000, 0.733, 0.533),
	vec3(0.800, 0.467, 0.333), vec3(0.114, 0.129, 0.251), vec3(0.212, 0.235, 0.400), vec3(0.337, 0.416, 0.471)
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
	vec3 seen = texture(screen_tex, (cell + 0.5) * art).rgb;
	vec3 col = seen * lift;
	float grey = dot(col, vec3(0.299, 0.587, 0.114));
	col = clamp(mix(vec3(grey), col, saturate), 0.0, 1.0);

	// The two nearest palette colors, and how far between them col sits.
	int i0 = 0;
	int i1 = 0;
	float d0 = 1e9;
	float d1 = 1e9;
	for (int i = 0; i < 32; i++) {
		if (i >= colors) {
			break;
		}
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
	// A 3D picture inside a menu (the map preview) has been through its own
	// pass: it keeps the world's mid-tones.
	bool done = false;
	for (int i = colors; i < 32; i++) {
		if (distance(seen, PAL[i]) < 0.004) {
			i0 = i;
			done = true;
		}
	}
	float threshold = (BAYER[by * 4 + bx] + 0.5) / 16.0;
	float t = sqrt(d0) / max(sqrt(d0) + sqrt(d1), 1e-5); // 0 at the nearest, 0.5 halfway
	vec3 snapped = (!done && t * 2.0 * dither > threshold) ? PAL[i1] : PAL[i0];
	COLOR = vec4(mix(texture(screen_tex, SCREEN_UV).rgb, snapped, strength), 1.0);
}
