shader_type canvas_item;
// Second pass of a character sprite: reads the numbers pixel_code.gdshader
// wrote and draws one palette colour per sprite pixel. No blending anywhere:
//   vote     the code image is `over` times larger; the samples under a pixel
//            vote and the winner fills it whole (thin parts count for more)
//   ink      empty pixels beside the figure become its black outline
//   overlap  where one part passes in front of another, the one behind takes
//            its dark line tone, so an arm stays readable against the chest
// 2D only, no screen or depth texture: works on every renderer.
render_mode blend_disabled, unshaded;

const int SLOTS = 24;

uniform sampler2D code : filter_nearest, repeat_disable;
uniform int over = 4;
uniform vec3 tones[96];              // slot * 4 + (light, base, shade, line)
uniform float weight[24];            // votes per sample
uniform float cover[24];             // share of a pixel a slot needs to fill it alone
uniform int trail_slot = -1;         // light, not matter: no ink around it
uniform float overlap = 0.075;       // metres between two parts that earns a line

struct Px { int slot; int tone; float depth; };

Px vote(ivec2 at) {
	Px px = Px(-1, 0, 0.0);
	ivec2 size = textureSize(code, 0);
	if (at.x < 0 || at.y < 0 || at.x * over >= size.x || at.y * over >= size.y) {
		return px;
	}
	float votes[24];
	float near[24];
	ivec3 tone[24];
	for (int i = 0; i < SLOTS; i++) {
		votes[i] = 0.0;
		near[i] = 9.0;
		tone[i] = ivec3(0);
	}
	float filled = 0.0;
	for (int y = 0; y < over; y++) {
		for (int x = 0; x < over; x++) {
			vec4 c = texelFetch(code, at * over + ivec2(x, y), 0);
			if (c.a < 0.5) {
				continue;
			}
			int g = int(round(c.g * 255.0 / 21.0));
			int s = clamp(g / 3 * 6 + int(round(c.r * 255.0 / 48.0)), 0, SLOTS - 1);
			int t = g % 3;
			votes[s] += weight[s];
			tone[s][t] += 1;
			near[s] = min(near[s], c.b);
			filled += 1.0 / cover[s];
		}
	}
	if (filled < float(over * over)) {
		return px;
	}
	float best = 0.0;
	for (int i = 0; i < SLOTS; i++) {
		if (votes[i] > best) {
			best = votes[i];
			px.slot = i;
		}
	}
	ivec3 t = tone[px.slot];
	px.tone = t.y >= t.x && t.y >= t.z ? 1 : (t.x >= t.z ? 0 : 2);
	px.depth = near[px.slot] * 255.0 / 215.0 * 3.0;
	return px;
}

void fragment() {
	ivec2 at = ivec2(UV * vec2(textureSize(code, 0)) / float(over));
	Px me = vote(at);
	bool solid_beside = false;
	bool behind = false;
	for (int i = 0; i < 4; i++) {
		ivec2 step_to = i == 0 ? ivec2(1, 0) : i == 1 ? ivec2(-1, 0) : i == 2 ? ivec2(0, 1) : ivec2(0, -1);
		Px other = vote(at + step_to);
		if (other.slot >= 0 && other.slot != trail_slot) {
			solid_beside = true;
			behind = behind || other.depth < me.depth - overlap;
		}
	}
	if (me.slot < 0) {
		COLOR = vec4(0.0, 0.0, 0.0, solid_beside ? 1.0 : 0.0);
	} else {
		int t = behind && me.slot != trail_slot ? 3 : me.tone;
		COLOR = vec4(tones[me.slot * 4 + t], 1.0);
	}
}
