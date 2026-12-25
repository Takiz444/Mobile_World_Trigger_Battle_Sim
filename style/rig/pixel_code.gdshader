shader_type spatial;
// First pass of a character sprite: flat toon light from a sun fixed to the
// camera (upper left, in front), written as numbers instead of colours:
//   R  slot % 6, in steps of 48
//   G  slot / 6 * 3 + tone (light 0, base 1, shade 2), in steps of 21
//   B  distance from the camera, 3 m around the character's feet
// The wide steps survive the rounding renderers do near black.
// pixel_compose.gdshader turns that into palette colours and ink. Unlit and
// free of depth or normal buffers, so it draws the same on every renderer.
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform float slot = 0.0;
uniform float feet_distance = 10.0;  // camera to the character's origin, metres
uniform vec3 sun = vec3(-0.5, 0.45, 0.74);
uniform float light_from = 0.55;
uniform float shade_below = 0.08;
uniform bool encoded = true;         // the renderer turns linear colour into sRGB when it
                                     // writes (Forward+ does, Compatibility does not)
uniform bool trail = false;          // a blade trail: the tone comes from UV

vec3 as_written(vec3 c) {            // undoes the renderer's linear -> sRGB step
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void fragment() {
	float lit = dot(normalize(NORMAL), normalize(sun));
	float tone = lit > light_from ? 0.0 : (lit > shade_below ? 1.0 : 2.0);
	if (trail) {
		// White at the cutting edge, team colour behind it, darker at the tail.
		tone = UV.x < 0.05 || UV.y > 0.62 + 0.6 * UV.x ? 0.0 : (UV.x < 0.6 ? 1.0 : 2.0);
	}
	float depth = clamp((-VERTEX.z - feet_distance) / 3.0 + 0.5, 0.0, 1.0);
	vec3 code = vec3(mod(slot, 6.0) * 48.0, (floor(slot / 6.0) * 3.0 + tone) * 21.0, 40.0 + depth * 215.0) / 255.0;
	ALBEDO = encoded ? as_written(code) : code;
}
