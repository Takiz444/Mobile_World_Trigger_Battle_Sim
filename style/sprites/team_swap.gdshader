shader_type canvas_item;
// Recolours a character sheet's key colours (RigTones.TEAM_KEY) to a team's
// tones; every other pixel passes through. One sheet serves both teams, and
// any other colour a skin or an effect asks for.

uniform vec3 key[4];
uniform vec3 tone[4];

void fragment() {
	for (int i = 0; i < 4; i++) {
		if (distance(COLOR.rgb, key[i]) < 0.02) {
			COLOR.rgb = tone[i];
			break;
		}
	}
}
