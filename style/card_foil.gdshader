shader_type canvas_item;
// A trigger card held in the light (FoilCard): the flat pixel card turned in
// space, its dithered shadow, and holographic foil over its art and frame.
//
// Everything is worked out per art pixel of the card (its texture's pixels):
// the foil picks from DosStyle's bright colours, mixes neighbours with a 4x4
// ordered dither and has four strengths, so it reads as pixel art at any
// size. `tilt` moves the light: bands run, facets and sparkles light up.
//
// Plain canvas_item: works on Forward+ and WebGL 2.

uniform sampler2D card_tex : filter_nearest, repeat_disable;
uniform vec2 tex_size = vec2(108.0, 136.0);
uniform vec2 margin = vec2(12.0);        // the card's corner in the texture
uniform vec2 card_size = vec2(84.0, 112.0);
uniform vec2 area = vec2(300.0, 400.0);  // this control's size
uniform float px = 3.0;                  // size of an art pixel
uniform vec2 tilt = vec2(0.0);           // radians about the upright and the level axis
uniform float bob = 0.0;                 // how far the card floats up
uniform float time = 0.0;
uniform float strength = 1.0;
uniform int pattern = 0;                 // FoilCard.Foil
uniform vec4 face = vec4(0.0);           // PixelCard.parts: position, end
uniform vec4 window = vec4(0.0);
uniform vec4 plate = vec4(0.0);
uniform float chip_w = 26.0;             // the corner chips keep their numbers clear
uniform vec3 rainbow[6];                 // DosStyle's bright colours
uniform vec3 table = vec3(0.0, 0.0, 0.667);   // the lit table under the card

const float EYE = 900.0;                 // distance of the eye, in pixels at px = 3

const float BAYER[16] = float[16](
	0.0, 8.0, 2.0, 10.0,
	12.0, 4.0, 14.0, 6.0,
	3.0, 11.0, 1.0, 9.0,
	15.0, 7.0, 13.0, 5.0
);

float bayer(vec2 q) {
	return (BAYER[int(mod(q.y, 4.0)) * 4 + int(mod(q.x, 4.0))] + 0.5) / 16.0;
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

bool within(vec2 q, vec4 r) {
	return q.x >= r.x && q.y >= r.y && q.x < r.z && q.y < r.w;
}

// Where the line of sight through screen point `s` meets the turned card, in
// art pixels from its centre.
vec2 on_card(vec2 s, vec2 turn, float eye) {
	float cx = cos(turn.x);
	float sx = sin(turn.x);
	float cy = cos(turn.y);
	float sy = sin(turn.y);
	// The card's own axes in space (x right, y down, z away from the eye).
	vec3 u = vec3(cx, 0.0, sx);
	vec3 v = vec3(-sx * sy, cy, cx * sy);
	mat2 m = mat2(vec2(eye * u.x - s.x * u.z, eye * u.y - s.y * u.z), vec2(eye * v.x - s.x * v.z, eye * v.y - s.y * v.z));
	float det = m[0].x * m[1].y - m[1].x * m[0].y;
	vec2 b = eye * s;
	return vec2(b.x * m[1].y - m[1].x * b.y, m[0].x * b.y - b.x * m[0].y) / det / px;
}

// The foil at art pixel `q`: hue in steps of the rainbow, y = how strong.
vec2 foil(vec2 q, float turn) {
	if (pattern == 0) {
		// Diagonal bands.
		float t = (q.x + q.y) / 46.0 + turn * 1.3;
		return vec2(t * 6.0, 0.62 + 0.38 * sin(t * 6.2832 * 1.5));
	}
	if (pattern == 1) {
		// Galaxy: a board of small squares, each catching the light on its own.
		vec2 cell = floor(q / 4.0);
		float a = hash(cell);
		float lit = 0.5 + 0.5 * cos(6.2832 * (hash(cell + 41.0) + turn * 1.6));
		return vec2(a * 3.0 + (q.x - q.y) / 30.0 + turn * 7.0, 0.22 + 0.78 * lit * lit);
	}
	if (pattern == 2) {
		// Prism: scan lines, the colours lying across them in waves.
		float line = mod(floor(q.y / 2.0), 2.0);
		return vec2(q.y / 13.0 + sin(q.x / 12.0 + turn * 5.0) * 1.2 + turn * 6.0, line < 0.5 ? 0.9 : 0.28);
	}
	// Facets: cut like a crystal, every face turned its own way.
	vec2 d = vec2(q.x + q.y, q.x - q.y) / 13.0;
	vec2 cell = floor(d);
	vec2 in_cell = fract(d);
	float half_face = in_cell.x > in_cell.y ? 0.5 : 0.0;
	float a = hash(cell + half_face * 37.0);
	float lit = 0.5 + 0.5 * cos(6.2832 * (a + turn * (0.8 + a)));
	return vec2(a * 6.0 + turn * 5.0, 0.12 + 0.88 * lit);
}

// A sparkle at art pixel `q`: a small cross that grows as the light finds it.
float sparkle(vec2 q, float turn, float every) {
	vec2 cell = floor(q / every);
	vec2 at = floor(vec2(hash(cell + 7.0), hash(cell + 19.0)) * (every - 4.0)) + 2.0;
	vec2 d = abs(q - cell * every - at);
	float lit = cos(6.2832 * (hash(cell + 3.0) + turn * 2.2 + time * 0.09));
	float arm = lit > 0.97 ? 3.0 : (lit > 0.9 ? 2.0 : (lit > 0.78 ? 1.0 : (lit > 0.6 ? 0.0 : -1.0)));
	return (d.x < 0.5 && d.y <= arm) || (d.y < 0.5 && d.x <= arm) ? 1.0 : 0.0;
}

void fragment() {
	vec2 s = (UV - 0.5) * area;
	float eye = EYE * px / 3.0;

	// A pool of light on the table, and the card's shadow in it: darker close
	// to the card, both dithered out.
	vec2 spot = floor((s - vec2(0.0, 6.0 * px)) / px);
	float pool = 0.9 * (1.0 - smoothstep(0.45, 1.0, length(spot / (area / px * 0.5))));
	vec4 col = vec4(table, 1.0) * vec4(vec3(1.0), floor(pool * 4.0 + bayer(spot)) / 4.0);
	vec2 ground = on_card(s - vec2(tilt.x * -26.0, 15.0 + bob * 0.6) * px / 3.0, tilt * 0.55, eye);
	vec2 far = max(abs(ground) - card_size * 0.5 + 5.0, vec2(0.0));
	float dark = 0.8 * (1.0 - clamp(length(far) / (11.0 + bob * 0.4), 0.0, 1.0));
	col.rgb *= 1.0 - floor(dark * 4.0 + bayer(floor(ground))) / 4.0;

	vec2 at = on_card(s + vec2(0.0, bob * px / 3.0), tilt, eye) + card_size * 0.5;
	vec2 texel = floor(at + margin);
	if (texel.x >= 0.0 && texel.y >= 0.0 && texel.x < tex_size.x && texel.y < tex_size.y) {
		vec4 c = texelFetch(card_tex, ivec2(texel), 0);
		if (c.a > 0.9) {
			vec2 q = floor(at);
			bool chips = q.y < 13.0 && (q.x < chip_w - 2.0 || q.x >= card_size.x - chip_w + 2.0);
			bool card = within(q, vec4(0.0, 0.0, card_size));
			float turn = tilt.x * 0.9 + tilt.y * 0.7;
			float th = bayer(q);
			// Foil on the art and the frame; a breath of it on the plain face,
			// none on the name and the numbers.
			float where = 0.0;
			bool ink = dot(c.rgb, vec3(0.3, 0.59, 0.11)) < 0.12;
			if (card && !chips && !within(q, plate)) {
				if (within(q, window)) {
					where = ink ? (pattern == 1 ? 0.6 : 0.8) : 0.28;
				} else if (within(q, face)) {
					where = 0.3;
				} else {
					where = ink ? 0.3 : 0.75;
				}
			}
			where *= strength;
			// The light falls on one part of the card and moves across it.
			vec2 lit_at = card_size * (vec2(0.5) + vec2(-tilt.x, tilt.y) * 1.5);
			float near = 1.0 - clamp(distance(q, lit_at) / 120.0, 0.0, 1.0);
			vec2 f = foil(q, turn);
			float amp = floor(clamp(f.y * (0.45 + 0.75 * near), 0.0, 1.0) * 4.0 + th) / 4.0;
			float hue = f.x + 60.0;
			int step_at = int(floor(hue)) % 6;
			vec3 shine = fract(hue) > 0.5 + 0.5 * th ? rainbow[(step_at + 1) % 6] : rainbow[step_at];
			vec3 rgb = 1.0 - (1.0 - c.rgb) * (1.0 - shine * amp * where);
			// The specular sweep: a hard white band with a dithered edge.
			float k = abs((q.x + q.y * 0.5) / card_size.x - 0.83 + tilt.x * 2.1 - tilt.y * 0.9);
			float glare = k < 0.04 ? 1.0 : (k < 0.085 ? 0.4 : 0.0);
			if (glare > th || glare == 1.0) {
				rgb = mix(rgb, vec3(1.0), (where > 0.0 ? 0.6 : 0.0) * strength);
			}
			if (where > 0.0) {
				rgb = mix(rgb, vec3(1.0), sparkle(q, turn, pattern == 1 ? 10.0 : 16.0) * min(strength, 1.0) * (where > 0.3 ? 1.0 : 0.6));
			}
			// Turned from the light, the whole card darkens a step.
			rgb *= 1.0 - floor(clamp(tilt.x * 0.6 - tilt.y * 0.4, 0.0, 0.5) * 8.0) / 8.0 * 0.5;
			col = vec4(rgb, 1.0);
		} else if (c.a > 0.0) {
			col.rgb *= 0.25;   // the card's own hard shadow
		}
	}
	COLOR = col;
}
