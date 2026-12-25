shader_type spatial;
// The simulation boundary as a Trion wall (TokyoCity._build_frame): columns
// of blocky digital glyphs raining down a translucent wall standing on the
// zone border, a scan band sweeping up it, faint cell lines, and a seam of
// light pulsing along its foot. Unshaded and see-through: one cheap shader,
// no lighting (WebGL 2 friendly). Alpha-blended rather than additive, so it
// still reads in front of the white facades that line most borders.
//
// UV.x: metres along the border (so glyph columns run on unbroken round
// corners), UV.y: 0 at the street, 1 at the top of the wall.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float rain_top = 1.0;   // the glyphs fall in this lower share of the wall
uniform vec4 tint : source_color = vec4(1.0, 0.16, 0.1, 1.0);
uniform vec4 hot : source_color = vec4(1.0, 0.85, 0.75, 1.0);
// Wall height (m) and the size of one glyph cell (m).
uniform float height = 12.0;
uniform float cell = 0.5;
uniform float strength = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float h = clamp(UV.y, 0.0, 1.0);
	vec2 g = vec2(UV.x / cell, h * height / cell);
	vec2 id = floor(g);
	vec2 f = fract(g);
	float rows = height / cell;

	// Digital rain: each column has its own speed, trail length and phase.
	float speed = 2.0 + hash(vec2(id.x, 1.7)) * 4.0;          // cells per second
	float trail_len = 4.0 + hash(vec2(id.x, 2.3)) * 7.0;      // cells
	float span = rows + trail_len + 6.0;
	float head = mod(TIME * speed + hash(vec2(id.x, 3.1)) * span, span);
	float behind = head - (rows - id.y);                       // cells behind the head
	float in_trail = step(0.0, behind) * step(behind, trail_len);
	float trail = in_trail * (1.0 - behind / trail_len);
	float is_head = step(0.0, behind) * step(behind, 1.0);
	// A glyph: a few lit sub-blocks of the cell, re-rolled now and then.
	vec2 sub = floor(f * vec2(2.0, 3.0));
	float roll = floor(TIME * (3.0 + hash(id) * 5.0) + hash(id * 1.3) * 10.0);
	float glyph = step(0.4, hash(id * 7.31 + sub * 1.97 + roll * 0.173)) * step(id.y, rows * rain_top);
	float inside_cell = step(0.1, f.x) * step(f.x, 0.9) * step(0.08, f.y) * step(f.y, 0.92);
	float rain = glyph * inside_cell * trail;

	// Faint cell lines (the "grid" of the wall), a scan band rising, and a
	// seam of light along the foot that pulses as it runs along the border.
	float lines = (1.0 - inside_cell) * 0.06;
	float band_at = fract(TIME * 0.18);
	float band = smoothstep(0.05, 0.0, abs(h - band_at)) * 0.55;
	float pulse = 0.7 + 0.3 * sin(TIME * 3.2 - UV.x * 0.45);
	float seam = smoothstep(0.09, 0.0, h) * 1.6 * pulse;

	// A faint red veil fading out toward the top, the glyphs and band over it.
	float fade = 1.0 - h;
	float lit_head = is_head * glyph * inside_cell;
	float a = (0.035 + lines * 0.6 + rain * 0.45 + band * 0.35) * fade + lit_head * 0.7 * fade + seam * 0.7;
	vec3 c = mix(tint.rgb, hot.rgb, clamp(lit_head + band * 0.4, 0.0, 1.0));
	// Over 1.0 on the seam and glyph heads, so the board's glow blooms them.
	c *= 1.0 + seam * 0.8 + lit_head * 0.6;
	ALBEDO = c;
	ALPHA = clamp(a * strength, 0.0, 1.0);
}
