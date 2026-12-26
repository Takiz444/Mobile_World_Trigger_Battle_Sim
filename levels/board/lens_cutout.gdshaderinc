// The lens cutout (LensCutouts): a round hole in whatever stands between the
// camera and a hidden fighter. Included by everything that can hide one, and
// by the depth-only copies of it the sprites are drawn with
// (sprite_occluder.gdshader): both must cut the same. lens_rim.gdshader draws
// the ring round it.
//
// Only what is in front of the fighter goes: nearer to the camera than the
// upright plane it stands in, and higher than what it stands on. So a wall
// behind it, the street and the roof under its feet stay whole.

const int LENS_MAX = 6;              // LensCutouts.MAX
const float LENS_FRONT = 0.2;        // metres in front of the fighter's plane
const float LENS_CLEAR = 0.12;       // metres above its feet

uniform int lens_n = 0;
uniform vec4 lens_at[6];             // world centre, w = radius (metres)
uniform float lens_floor[6];         // height of the feet
uniform vec2 lens_back = vec2(0.0);  // toward the camera, level, unit length
uniform float lens_step = 0.1;       // the edge's pixel size (metres)
// The camera the holes are for: shadow passes render from the light and must
// not cut holes in the shadows.
uniform vec3 lens_camera = vec3(0.0);

// Whether the fragment at `wpos` (world) / `vpos` (view space) is cut away.
bool lens_cuts(vec3 wpos, vec3 vpos, mat4 view, vec3 camera) {
	if (lens_n == 0 || distance(camera, lens_camera) > 0.5) {
		return false;
	}
	for (int i = 0; i < LENS_MAX; i++) {
		if (i >= lens_n) {
			break;
		}
		vec4 at = lens_at[i];
		if (wpos.y < lens_floor[i] + LENS_CLEAR || dot(wpos.xz - at.xz, lens_back) < LENS_FRONT) {
			continue;
		}
		vec2 off = vpos.xy - (view * vec4(at.xyz, 1.0)).xy;
		if (length((floor(off / lens_step) + 0.5) * lens_step) < at.w) {
			return true;
		}
	}
	return false;
}
