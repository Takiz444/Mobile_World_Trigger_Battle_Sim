shader_type canvas_item;
// The logo (ui/logo/*.png) on the menus. Two jobs:
//  - ray_fix (pixel look): the menus' palette pass (dos_palette.gdshader)
//    snaps the logo's light rays to cyan, but the lower rays are painted a
//    little dimmer and bluer and land just short of it: they came out hollow
//    and speckled with blue. Outside the hexagon, ray pixels that the pass
//    would turn grey / blue / black are given that same cyan, so every ray
//    reads alike, and stray blue specks (soft edges) take the grey around
//    them. Everything else (disc, sword, hexagon, sparkles) is left to the
//    pass as before.
//  - sweep: the intro's light band down the blade (-1 = off).

uniform bool ray_fix = false;
uniform float sweep = -1.0;

// DosStyle.PALETTE and the pass's colour match (saturate 1.35, weighted).
const vec3 PAL[16] = vec3[16](
	vec3(0.0, 0.0, 0.0), vec3(0.0, 0.0, 0.667), vec3(0.0, 0.667, 0.0), vec3(0.0, 0.667, 0.667),
	vec3(0.667, 0.0, 0.0), vec3(0.667, 0.0, 0.667), vec3(0.667, 0.333, 0.0), vec3(0.667, 0.667, 0.667),
	vec3(0.333, 0.333, 0.333), vec3(0.333, 0.333, 1.0), vec3(0.333, 1.0, 0.333), vec3(0.333, 1.0, 1.0),
	vec3(1.0, 0.333, 0.333), vec3(1.0, 0.333, 1.0), vec3(1.0, 1.0, 0.333), vec3(1.0, 1.0, 1.0)
);

int nearest(vec3 col) {
	float grey = dot(col, vec3(0.299, 0.587, 0.114));
	col = clamp(mix(vec3(grey), col, 1.35), 0.0, 1.0);
	int best = 0;
	float best_d = 1e9;
	for (int i = 0; i < 16; i++) {
		vec3 d = col - PAL[i];
		float dd = 2.0 * d.r * d.r + 4.0 * d.g * d.g + 3.0 * d.b * d.b;
		if (dd < best_d) {
			best_d = dd;
			best = i;
		}
	}
	return best;
}

void fragment() {
	vec4 col = COLOR;
	if (ray_fix && col.a > 0.0) {
		vec3 c = col.rgb * col.a;
		float lum = dot(c, vec3(0.299, 0.587, 0.114));
		// Distance from the centre to the hexagon's sides (pointy top).
		vec2 d = UV - 0.5;
		float h = max(abs(d.x), max(abs(d.x * 0.5 + d.y * 0.8660254), abs(d.x * 0.5 - d.y * 0.8660254)));
		int i = nearest(c);
		bool short_of_cyan = i == 0 || i == 1 || i == 8 || i == 9;
		bool ray = h > 0.262 && lum > 58.0 / 255.0 && lum < 115.0 / 255.0;
		if (ray && short_of_cyan) {
			col.rgb = PAL[3];
		} else if (i == 1 || i == 9) {
			// Soft edges between the grey and the cyan lines land on blue:
			// specks the art doesn't have. Give them the grey around them.
			col.rgb = PAL[8];
		}
	}
	float s = (UV.x + (1.0 - UV.y)) * 0.5;
	float band = smoothstep(0.09, 0.0, abs(s - sweep));
	col.rgb += vec3(band * 0.6) * col.a;
	COLOR = col;
}
