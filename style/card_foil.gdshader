shader_type canvas_item;
// A trigger card held in the light (FoilCard): the flat pixel card turned in
// space, its dithered shadow, and holographic foil over its art and frame.
//
// The foil is cosmos holo: dots, rings, diamonds, stars and swirls scattered
// from the card's own seed, in three layers that slide over each other as the
// card turns. Every shape has grooves at its own angle and is lit whole, by
// the colour a grating sends to the eye (d (sin L - sin V) = n lambda).
//
// Everything is worked out per art pixel of the card (its texture's pixels)
// in DosStyle's bright colours and four strengths, with a 4x4 ordered dither
// for the film between the shapes, so it reads as pixel art at any size.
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
uniform int pattern = 0;                 // FoilCard.Foil: the shape this card has most of
uniform float seed = 0.0;                // no two cards have the same foil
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

// What grooves at angle `a` show at art pixel `q` of the card: x = place in the
// rainbow (0 red .. 1 violet), y = how strong, z = 1 for the lamp itself.
vec3 grating(vec2 q, float a) {
	// Lamp and eye together, along the card: they shift as it turns.
	vec2 h = (q / card_size - 0.5) * 0.9 + vec2(tilt.x, -tilt.y) * 1.7 + vec2(-0.3, -0.35);
	vec2 along = vec2(cos(a), sin(a));
	float lit = 1.0 - abs(h.x * along.y - h.y * along.x) / 0.3;
	float path = abs(dot(h, along)) * 2800.0;   // grooves 1400 nm apart
	if (path < 330.0) {
		return vec3(0.0, lit, 1.0);
	}
	float wave = path / ceil(path / 700.0);     // the first order that can be seen
	return vec3(clamp((700.0 - wave) / 330.0, 0.0, 0.999), lit, 0.0);
}

// Whether shape `kind` of size `r` covers the pixel `d` from its middle.
bool covers(int kind, vec2 d, float r, float turn) {
	vec2 a = abs(d);
	float far = max(a.x, a.y);
	if (kind == 0) {
		return far < 0.5;                                        // speck
	}
	if (kind == 1) {
		return length(d) < r + 0.3;                              // disc
	}
	if (kind == 2) {
		return abs(length(d) - r) < 0.55;                        // ring
	}
	if (kind == 3) {
		return a.x + a.y < r + 0.5;                              // diamond
	}
	if (kind == 4) {
		return (min(a.x, a.y) < 0.5 && far < r + 0.5) || a.x + a.y < 2.5;    // star of 4
	}
	if (kind == 5) {
		return (min(a.x, a.y) < 0.5 && far < r + 0.5) || (abs(a.x - a.y) < 0.5 && far < r - 0.5);    // star of 8
	}
	for (int k = 0; k < 9; k++) {                                // swirl of specks
		float w = turn + float(k) * 0.85;
		if (distance(d, round(vec2(cos(w), sin(w)) * (0.6 + float(k) * r / 8.0))) < 0.5) {
			return true;
		}
	}
	return false;
}

// The shape of one layer at art pixel `q`: x, y, z as grating(), w = 1 on a
// shape. Each cell of the layer holds at most one, all of it.
vec4 cosmos(vec2 q, float cell, float slide, float salt) {
	vec2 p = q + round(vec2(-tilt.x, tilt.y) * slide);
	float row = floor(p.y / cell);
	p.x += floor(hash(vec2(row, salt + seed)) * cell);
	vec2 at = vec2(floor(p.x / cell), row);
	vec2 id = at + vec2(salt * 17.0 + seed * 3.0, seed * 7.0 + salt);
	float pick = hash(id + 5.0);
	if (hash(id + 71.0) > 0.86) {
		return vec4(0.0);
	}
	int kind = pick < 0.34 ? pattern + 1 : int(hash(id + 13.0) * 7.0);
	if (pattern == 0 && pick < 0.34) {
		kind = pick < 0.2 ? 4 : 5;
	} else if (pattern == 3 && pick < 0.34) {
		kind = 6;
	}
	float most = floor((cell - 1.0) * 0.5);
	float r = kind == 0 ? 0.0 : clamp(floor(1.5 + hash(id + 29.0) * most), kind >= 4 ? min(3.0, most) : 1.0, most);
	vec2 mid = floor(r + vec2(hash(id + 3.0), hash(id + 47.0)) * (cell - 2.0 * r));
	vec2 d = p - at * cell - mid;
	if (!covers(kind, d, r, pick * 40.0)) {
		return vec4(0.0);
	}
	// Lit as one piece: by where its middle is, not this pixel.
	return vec4(grating(q - d, hash(id + 91.0) * 3.1416), 1.0);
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
					where = ink ? 0.8 : 0.0;    // never the picture itself
				} else if (within(q, face)) {
					where = 0.3;
				} else {
					where = ink ? 0.3 : 0.75;
				}
			}
			where *= strength;
			vec3 rgb = c.rgb;
			// The plain film between the shapes: one faint sheen, dithered.
			vec3 film = grating(q, 0.9);
			float amp = floor(clamp(film.y * 0.42, 0.0, 1.0) * 4.0 + th) / 4.0;
			rgb = 1.0 - (1.0 - rgb) * (1.0 - rainbow[int(film.x * 5.0 + th) % 6] * amp * where);
			// The shapes, deepest layer first.
			for (int k = 2; k >= 0; k--) {
				float cell = k == 0 ? 6.0 : (k == 1 ? 10.0 : 15.0);
				vec4 f = cosmos(q, cell, float(k) * 7.0, float(k) + 1.0);
				if (f.w > 0.0) {
					// Out of the light a shape still shows, just.
					float on = f.y > 0.0 ? ceil(f.y * 3.0 + 1.0) / 4.0 : 0.12;
					vec3 shine = f.z > 0.5 ? vec3(1.0) : rainbow[int(f.x * 6.0)];
					rgb = mix(rgb, shine, on * min(1.0, where * 1.25));
				}
			}
			// The specular sweep: a hard white band with a dithered edge.
			float k = abs((q.x + q.y * 0.5) / card_size.x - 0.83 + tilt.x * 2.1 - tilt.y * 0.9);
			float glare = k < 0.04 ? 1.0 : (k < 0.085 ? 0.4 : 0.0);
			if (glare > th || glare == 1.0) {
				rgb = mix(rgb, vec3(1.0), (where > 0.0 ? 0.6 : (within(q, plate) || chips ? 0.0 : 0.2)) * strength);
			}
			if (where > 0.0) {
				rgb = mix(rgb, vec3(1.0), sparkle(q, turn, 22.0) * min(strength, 1.0) * (where > 0.3 ? 1.0 : 0.6));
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
