shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled, world_vertex_coords;
// Lean shadow-only shader for distant/near tree stand-in casters: only wind sway,
// no cloud-shadow texture fetches, no bark textures, no fog or lighting.
#include "res://shaders/atmo.gdshaderinc"

uniform float wind_strength = 1.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	// Sub-texel dead twigs (UV.y >= 500) do not resolve in shadow maps; collapse them.
	if (UV.y >= 500.0) {
		VERTEX = origin;
	} else {
		float sway = COLOR.a;
		vec3 wp = VERTEX;
		float my = (wp.y - origin.y) / max(length(MODEL_MATRIX[1].xyz), 0.001);
		float phase = origin.x * 0.31 + origin.z * 0.27;
		float gust = sin(TIME * 0.9 + phase) * 0.6 + sin(TIME * 2.3 + phase * 1.7 + wp.y * 0.4) * 0.4;
		VERTEX = wp + vec3(atmo_wind.x, 0.0, atmo_wind.y) * atmo_wind.z * gust * 0.07 * sway * wind_strength * (0.4 + my * 0.09);
	}
}

void fragment() {
	ALBEDO = vec3(0.0);
}
