shader_type spatial;
render_mode cull_disabled, fog_disabled, world_vertex_coords;
// Distant trees: one upright card per tree that turns to face the viewer and
// shows a picture of the full model (see Impostors). Each kind has two pictures;
// a tree picks one, and whether to mirror it, from where it stands.
// Multiple kinds sharing a silhouette class batch into one MultiMesh via INSTANCE_CUSTOM:
//   r = tile_u (or < 0 to use uniform tile_u), g = kind index (0..4), b = y0, a = height.
#include "res://shaders/atmo.gdshaderinc"

uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
uniform vec2 atlas_size = vec2(5120.0, 1024.0);
uniform float tile_u = 0.0;       // fallback left edge when INSTANCE_CUSTOM.a <= 0
uniform float tile_w = 0.1;       // width of one picture
uniform float lod_cut[60];        // alpha cut-off per mip level (up to 5 kinds x 12 levels)
uniform float wind_strength = 1.0;

varying vec3 tint;
varying vec3 glow;
varying vec3 right_w;
varying vec3 fwd_w;
varying float across;
varying float cloud_v;              // sun let through the clouds (see atmo_cloud_sun)
varying float snow_v;               // snow on the upper boughs (the day's weather)
varying float keep_v;
varying flat int kind_off;

// (world_vertex_coords: VERTEX arrives in world space; the card's own x and y are
// read back off the instance's axes, and the turned card is written out directly)
void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 bx = MODEL_MATRIX[0].xyz;
	vec3 up = MODEL_MATRIX[1].xyz;
	float sx = length(bx);
	// Per-instance species override when batched across species sharing a silhouette class
	float mx;
	float my;
	float use_tu = tile_u;
	kind_off = 0;
	if (INSTANCE_CUSTOM.a > 0.0) {
		use_tu = INSTANCE_CUSTOM.r;
		kind_off = clamp(int(INSTANCE_CUSTOM.g + 0.5), 0, 4) * 12;
		float h_sp = INSTANCE_CUSTOM.a;
		mx = (UV.x - 0.5) * 0.5 * h_sp;
		my = INSTANCE_CUSTOM.b + (1.0 - UV.y) * h_sp;
	} else {
		vec3 rel = VERTEX - origin;
		mx = dot(rel, bx) / max(sx * sx, 1e-6);
		my = dot(rel, up) / max(dot(up, up), 1e-6);
	}
	vec3 to_cam = CAMERA_POSITION_WORLD - origin;
	to_cam.y = 0.0;
	fwd_w = normalize(to_cam + vec3(0.0001, 0.0, 0.0));
	right_w = cross(vec3(0.0, 1.0, 0.0), fwd_w);
	float h1 = fract(sin(dot(origin.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float h2 = fract(h1 * 7.31 + 0.137);
	vec3 wp = origin + right_w * (mx * sx) + up * my;
	float phase = origin.x * 0.31 + origin.z * 0.27;
	float gust = sin(TIME * 0.9 + phase) * 0.6 + sin(TIME * 2.3 + phase * 1.7) * 0.4;
	float top = 1.0 - UV.y;
	wp += vec3(atmo_wind.x, 0.0, atmo_wind.y) * atmo_wind.z * gust * 0.07 * wind_strength * top * top * (0.4 + my * 0.09);
	VERTEX = wp;
	cloud_v = atmo_cloud_sun(origin);
	vec4 haze = atmo_fogging(wp, CAMERA_POSITION_WORLD);
	keep_v = atmo_keep(haze.a);
	tint = pow(COLOR.rgb, vec3(1.3)) * keep_v * (1.0 - 0.2 * atmo_weather.x);
	snow_v = atmo_weather.y * 0.6 * smoothstep(0.05, 0.6, top);
	glow = atmo_emit(haze, vec3(0.0));
	across = UV.x * 2.0 - 1.0;
	float u = h2 < 0.5 ? UV.x : 1.0 - UV.x;
	UV = vec2(use_tu + (h1 < 0.5 ? 0.0 : tile_w) + u * tile_w, UV.y);
}

void fragment() {
	vec4 t = texture(atlas, UV);
	// Screen-space derivatives must run before any discard/branch.
	vec2 texel = UV * atlas_size;
	vec2 dx = dFdx(texel);
	vec2 dy = dFdy(texel);
	// Impostors._level_cuts() clamps every cut-off to [0.06, 0.50]: skip log2 + dynamic
	// lod_cut[] lookup on 100% of empty background pixels (<0.06) and solid interior (>=0.5).
	if (t.a < 0.06) {
		discard;
	}
	if (t.a < 0.5) {
		float lod = clamp(0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-6)), 0.0, 10.999);
		int l0 = int(lod);
		float cut = mix(lod_cut[kind_off + l0], lod_cut[kind_off + l0 + 1], fract(lod));
		if (t.a < cut) {
			discard;
		}
	}
	ALPHA = 1.0;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	// the pictures blend towards transparent black at their edges: undo that
	float inv_a = 1.0 / max(t.a, 0.08);
	ALBEDO = t.rgb * inv_a * tint;
	// the sunlit tops of the boughs in the picture take the snow
	if (snow_v > 0.001) {
		ALBEDO = mix(ALBEDO, vec3(0.8, 0.82, 0.86) * keep_v, snow_v * smoothstep(0.04, 0.2, t.g * inv_a));
	}
	ROUGHNESS = 0.9;
	SPECULAR = 0.0;
	EMISSION = glow;
	// lit as a rounded column, so the sunny side and the shaded side read at a distance
	vec3 nw = normalize(right_w * across * 0.85 + fwd_w * sqrt(max(1.0 - across * across * 0.72, 0.0)) + vec3(0.0, 0.3, 0.0));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrap = clamp((ndl + 0.45) / 1.45, 0.0, 1.0);
	float tl = clamp(dot(VIEW, -LIGHT), 0.0, 1.0);
	float through = tl * tl * tl * clamp(0.6 - ndl * 0.5, 0.0, 1.0) * 0.5;
	float cl = LIGHT_IS_DIRECTIONAL ? cloud_v : 1.0;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * cl * (wrap + through) / PI;
}
