shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, world_vertex_coords;
// Lean shadow-only shader for near-tree foliage cards (boughs, needle clusters,
// leaf sprays): wind sway + alpha scissor only, no cloud-shadow or fog math.
#include "res://shaders/atmo.gdshaderinc"

uniform sampler2D card_tex : filter_linear_mipmap, repeat_disable;
uniform float wind_strength = 1.0;

void vertex() {
	float sway = COLOR.a;
	vec3 wp = VERTEX;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float my = (wp.y - origin.y) / max(length(MODEL_MATRIX[1].xyz), 0.001);
	float phase = origin.x * 0.31 + origin.z * 0.27;
	float gust = sin(TIME * 0.9 + phase) * 0.6 + sin(TIME * 2.3 + phase * 1.7 + wp.y * 0.4) * 0.4;
	float flutter = sin(TIME * 5.1 + wp.x * 2.1 + wp.z * 1.7) * 0.25;
	VERTEX = wp + vec3(atmo_wind.x, 0.0, atmo_wind.y) * atmo_wind.z * (gust + flutter * sway) * 0.07 * sway * wind_strength * (0.4 + my * 0.09);
}

void fragment() {
	float a = texture(card_tex, UV).a;
	if (a < 0.5) {
		discard;
	}
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALBEDO = vec3(0.0);
}
