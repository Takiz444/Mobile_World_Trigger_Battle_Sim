class_name BaseFx
extends RefCounted
## Animated backdrops for the pre-battle screens: the slowly drifting
## tactical grid behind every page, and the matchmaking radar.


## Full-screen background: deep navy gradient, a faint grid drifting
## diagonally, a soft accent glow, and a vignette. One cheap canvas shader
## (works on the web / Compatibility renderer).
static func backdrop() -> ColorRect:
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.color = UiTheme.BG_DEEP
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec4 top_col : source_color = vec4(0.045, 0.063, 0.11, 1.0);
uniform vec4 bottom_col : source_color = vec4(0.022, 0.03, 0.055, 1.0);
uniform vec4 accent : source_color = vec4(0.36, 0.78, 1.0, 1.0);
uniform float cell = 56.0;

float grid(vec2 p, float w) {
	vec2 g = abs(fract(p) - 0.5);
	return smoothstep(0.5 - w, 0.5, max(g.x, g.y));
}

void fragment() {
	vec2 uv = UV;
	vec3 col = mix(top_col.rgb, bottom_col.rgb, uv.y);
	vec2 p = FRAGCOORD.xy / cell + vec2(TIME * 0.035, TIME * 0.018);
	float lines = grid(p, 0.018) * 0.05 + grid(p * 0.25, 0.006) * 0.05;
	// Grid fades out toward the bottom-left so text stays calm.
	lines *= smoothstep(1.25, 0.15, distance(uv, vec2(0.85, 0.1)));
	col += accent.rgb * lines;
	float glow = smoothstep(0.75, 0.0, distance(uv, vec2(0.92, -0.05)));
	col += accent.rgb * glow * 0.07;
	float vig = smoothstep(1.15, 0.45, distance(uv, vec2(0.5)));
	col *= mix(0.72, 1.0, vig);
	COLOR = vec4(col, 1.0);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	r.material = mat
	return r


## The matchmaking radar: range rings, a rotating sweep, ripples from the
## centre, and your three units orbiting as colored blips.
class Radar extends Control:
	var blip_colors: Array[Color] = []
	var accent := UiTheme.ACCENT
	var found := false:
		set(v):
			found = v
			_found_t = 0.0
	var _t := 0.0
	var _found_t := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(320, 320)

	func _process(delta: float) -> void:
		_t += delta
		_found_t += delta
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 6.0
		var ring := Color(UiTheme.LINE, 0.9)
		var col := UiTheme.GOOD if found else accent
		# Rings and crosshair ticks.
		for k in [1.0, 0.72, 0.44]:
			draw_arc(c, r * k, 0.0, TAU, 96, ring, 1.5, true)
		for i in 12:
			var a := TAU * i / 12.0
			var d := Vector2(cos(a), sin(a))
			draw_line(c + d * (r - 8.0), c + d * r, Color(ring, 0.8), 1.5, true)
		# Ripples.
		for i in 3:
			var k := fmod(_t * 0.45 + i / 3.0, 1.0)
			draw_arc(c, r * 0.3 + r * 0.7 * k, 0.0, TAU, 96, Color(col, 0.22 * (1.0 - k)), 2.0, true)
		# Sweep: a fading wedge behind a bright leading edge.
		var lead := _t * (2.6 if found else 1.4)
		var steps := 28
		for i in steps:
			var a0 := lead - 0.9 * float(i + 1) / steps
			var a1 := lead - 0.9 * float(i) / steps
			var pts := PackedVector2Array([c, c + Vector2(cos(a0), sin(a0)) * r, c + Vector2(cos(a1), sin(a1)) * r])
			draw_colored_polygon(pts, Color(col, 0.16 * (1.0 - float(i) / steps)))
		draw_line(c, c + Vector2(cos(lead), sin(lead)) * r, Color(col, 0.9), 2.5, true)
		draw_arc(c, r, lead - 0.9, lead, 24, col, 3.0, true)
		# Blips: the squad orbiting at different radii.
		for i in blip_colors.size():
			var speed := 0.55 + 0.18 * i
			var a := _t * speed * (1.0 if i % 2 == 0 else -1.0) + i * 2.1
			var rad := r * (0.86 - 0.2 * i)
			var p := c + Vector2(cos(a), sin(a)) * rad
			for j in 6:
				var ta := a - (0.06 * (j + 1)) * (1.0 if i % 2 == 0 else -1.0)
				draw_circle(c + Vector2(cos(ta), sin(ta)) * rad, 4.0 - j * 0.5, Color(blip_colors[i], 0.25 - j * 0.04))
			draw_circle(p, 8.0, Color(blip_colors[i], 0.22))
			draw_circle(p, 5.0, blip_colors[i])
		# Found: a burst from the centre.
		if found and _found_t < 0.8:
			var k := _found_t / 0.8
			draw_arc(c, r * k * 1.1, 0.0, TAU, 96, Color(col, 1.0 - k), 6.0 * (1.0 - k) + 1.0, true)
