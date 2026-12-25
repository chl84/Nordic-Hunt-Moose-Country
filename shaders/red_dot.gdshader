shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, fog_disabled, depth_draw_never;
// The glass of the red dot sight. The dot is focused at infinity: it is seen wherever the
// line from the eye runs along the sight's own axis, so it stays on the target when the
// eye moves - and is not seen at all from beside the rifle.
#include "res://shaders/atmo.gdshaderinc"

uniform float view_fov = 54.0;
uniform float depth_scale = 0.35;
uniform float dot_size = 0.00125;      // radians: about four minutes of angle across, and its glow
uniform float brightness = 1.0;

varying vec3 opos;
varying vec3 eye;

void vertex() {
	opos = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	if (view_fov > 0.0) {
		float aspect = PROJECTION_MATRIX[1][1] / PROJECTION_MATRIX[0][0];
		float f = sign(PROJECTION_MATRIX[1][1]) / tan(view_fov * PI / 360.0);
		PROJECTION_MATRIX[0][0] = f / aspect;
		PROJECTION_MATRIX[1][1] = f;
		Z_CLIP_SCALE = depth_scale;
	}
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	if (r > 1.0) {
		discard;
	}
	vec3 d = normalize(opos - eye);
	float off = length(d.xy) / max(-d.z, 0.001);
	float px = fwidth(off);
	float spot = 1.0 - smoothstep(dot_size - px, dot_size + px, off);
	float glow = exp(-off * off / (dot_size * dot_size * 14.0)) * 0.35;
	// a faint blue-green cast, a little stronger towards the rim
	vec3 tint = mix(atmo_horizon, vec3(0.45, 0.62, 0.66), 0.6);
	float a = 0.05 + 0.10 * r * r;
	float red = clamp(spot + glow, 0.0, 1.0) * brightness;
	ALBEDO = mix(tint, vec3(1.0, 0.10, 0.04), clamp(red / max(red + a, 0.001), 0.0, 1.0));
	ALPHA = max(a, red);
}
