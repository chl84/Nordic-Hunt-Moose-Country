shader_type spatial;
render_mode cull_back, fog_disabled, ambient_light_disabled;
// The hunter's rifles, and the hands that hold them. COLOR.rgb is the base colour (as
// meant to be seen), COLOR.a (x 32) what the surface is - WeaponModels.K. UV2.x is 1 on
// an edge, where the finish rubs off, UV2.y the distance (m) into a panel of checkering;
// on the hands UV and UV2.x are the rest-pose position instead, so the cloth rides along.
// Steel is mostly what it reflects, so the surroundings are worked out here: the day's
// own sky (atmo), the ground, and the line of the forest between them. What stands close -
// the scope over the action, the hands on the stock - shades it: `occ_a` / `occ_b` are
// capsules in world space, kept up to date by WeaponRig.
#include "res://shaders/atmo.gdshaderinc"

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D engraving : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float view_fov = 54.0;       // drawn with a field of view of its own (0: the camera's)
uniform float depth_scale = 0.35;    // pulled towards the camera, so it never pokes into a tree
uniform float canopy = 0.0;          // 1 deep in the forest: trees where the sky would be
uniform vec4 occ_a[8];               // xyz = one end, w = radius
uniform vec4 occ_b[8];               // xyz = other end
uniform int occ_n = 0;               // how many are in use

varying vec3 opos;
varying vec3 onrm;
varying vec3 wpos;
varying flat int kind;
varying flat vec3 ground_v;          // light coming up off the ground
varying flat vec3 trees_v;           // the dark band of forest round the horizon
varying vec3 f0_v;
varying float rough_v;
varying float occ_v;
varying float open_v;                // how much of the surroundings is left open here

vec3 lin(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 seen(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

// How much of the surroundings the capsules leave open at p (inigo quilez' capsule occlusion).
float open_sky(vec3 p, vec3 n) {
	float k = 1.0;
	for (int i = 0; i < occ_n; i++) {
		vec3 ba = occ_b[i].xyz - occ_a[i].xyz;
		vec3 pa = p - occ_a[i].xyz;
		vec3 d = pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
		float l = max(length(d), occ_a[i].w * 1.001);
		float o = 1.0 - max(0.0, dot(-d, n)) * occ_a[i].w * occ_a[i].w / (l * l * l);
		k *= sqrt(max(o * o * o, 0.0));
	}
	return k;
}

void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
	kind = int(COLOR.a * 32.0);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	open_v = open_sky(wpos + wn * 0.0008, wn);
	vec3 falling = lin(atmo_sun_col) * max(atmo_sun_dir.y, 0.05) + lin(mix(atmo_horizon, atmo_top, 0.4)) * 0.8;
	ground_v = mix(vec3(0.115, 0.098, 0.055), vec3(0.62, 0.65, 0.7), atmo_weather.y) * falling * mix(1.0, 0.45, canopy);
	trees_v = mix(vec3(0.022, 0.03, 0.014), vec3(0.2, 0.22, 0.24), atmo_weather.y * 0.6) * falling;
	if (view_fov > 0.0) {
		float aspect = PROJECTION_MATRIX[1][1] / PROJECTION_MATRIX[0][0];
		float f = sign(PROJECTION_MATRIX[1][1]) / tan(view_fov * PI / 360.0);
		PROJECTION_MATRIX[0][0] = f / aspect;
		PROJECTION_MATRIX[1][1] = f;
		Z_CLIP_SCALE = depth_scale;
	}
}

// What a surface sees in direction `d`, softened by its roughness.
vec3 around(vec3 d, float rough) {
	float soft = 0.025 + rough * rough * 1.1;
	vec3 sky = lin(atmo_sky(normalize(vec3(d.x, max(d.y, 0.02 + soft * 0.3), d.z))));
	// (the bare gradient is bluer than any real sky: there are clouds and haze in it)
	float cloud = texture(noise_tex, d.xz / (abs(d.y) + 0.35) * 0.21 + 0.13).g;
	float grey = dot(sky, vec3(0.3, 0.5, 0.2));
	sky = mix(sky, vec3(grey) * vec3(1.02, 1.0, 0.98), 0.55) * mix(1.0, 0.72 + 0.6 * smoothstep(0.35, 0.7, cloud), 1.0 - smoothstep(0.12, 0.5, rough));
	// the tree line: ragged, higher when standing among the trees
	float az = atan(d.x, -d.z);
	float ragged = texture(noise_tex, vec2(az * 0.9, 0.37)).r;
	float top = mix(0.05, 0.5, canopy) + (ragged - 0.4) * mix(0.09, 0.5, canopy) * (1.0 - rough);
	vec3 up = mix(trees_v, sky, smoothstep(top - soft, top + soft, d.y) * mix(1.0, 0.55, canopy));
	return mix(ground_v, up, smoothstep(-0.03 - soft, 0.0 + soft * 0.6, d.y));
}

// Soft light from all round on a matte surface facing `n`.
vec3 soft_light(vec3 n) {
	vec3 sky = lin(mix(atmo_horizon, atmo_top, 0.45)) * mix(0.95, 0.42, canopy);
	return mix(ground_v, sky, 0.5 + 0.5 * n.y);
}

// Their shadows in the sun, sharper the closer they stand.
float sun_clear(vec3 p, vec3 s) {
	float k = 1.0;
	for (int i = 0; i < occ_n; i++) {
		vec3 ba = occ_b[i].xyz - occ_a[i].xyz;
		vec3 oa = p - occ_a[i].xyz;
		float oad = dot(oa, s);
		float dba = dot(s, ba);
		float baba = dot(ba, ba);
		float oaba = dot(oa, ba);
		vec2 th = vec2(-oad * baba + dba * oaba, oaba - oad * dba) / max(baba - dba * dba, 1e-7);
		th.x = max(th.x, 1e-4);
		th.y = clamp(th.y, 0.0, 1.0);
		float d = length(occ_a[i].xyz + ba * th.y - p - s * th.x) - occ_a[i].w;
		float q = clamp(18.0 * d / th.x + 0.5, 0.0, 1.0);
		k *= q * q * (3.0 - 2.0 * q);
	}
	return k;
}

vec3 nz(vec2 p) {
	return texture(noise_tex, p).rgb;
}

void fragment() {
	vec3 n = normalize(onrm);
	vec3 col = lin(COLOR.rgb);       // diffuse colour, or the reflection of a metal
	bool metal = false;
	float f0 = 0.04;
	float rough = 0.6;
	float shade = 1.0;               // hollows that light does not reach
	vec3 bend = vec3(0.0);
	float wear = UV2.x;
	vec3 an = abs(n);
	if (kind == 1 || kind == 19) {
		// blued steel: a thin dark skin with a cold sheen, polished lengthwise; rubbed
		// through to the bare metal on the edges
		vec2 c = an.x > an.y ? opos.zy : opos.zx;
		float fine = nz(c * vec2(2.0, 38.0)).r - 0.5;
		float broad = nz(opos.zy * 3.1 + opos.x * 2.0).g;
		float patchy = nz(opos.zy * 9.0 + opos.x * 13.0).b;
		float rub = smoothstep(0.55, 0.85, wear * (patchy * 0.75 + broad * 0.45));
		vec3 blue = mix(vec3(0.058, 0.061, 0.070), vec3(0.070, 0.070, 0.072), broad) * (kind == 19 ? 0.8 : 1.0);
		col = mix(blue, vec3(0.34, 0.34, 0.33), rub * 0.55);
		metal = true;
		rough = (kind == 19 ? 0.42 : 0.27) + fine * 0.10 + broad * 0.06;
		bend = vec3(0.0, fine, 0.0) * 0.025;
	} else if (kind == 2 || kind == 18) {
		// bare steel: polished bolt (2), bead-blasted stainless (18)
		vec2 c = an.x > an.y ? opos.zy : opos.zx;
		float fine = nz(c * vec2(3.0, 46.0)).r - 0.5;
		float broad = nz(opos.zy * 4.0).g - 0.5;
		metal = true;
		col *= 1.0 + broad * 0.14;
		rough = (kind == 2 ? 0.24 : 0.44) + fine * 0.12 + broad * 0.05;
		bend = vec3(0.0, fine, 0.0) * (kind == 2 ? 0.03 : 0.015);
	} else if (kind == 3) {
		// matte anodised metal and hard plastic: fine-grained, shiny only where it is handled
		float g = nz((opos.zy + opos.x) * 41.0).r - 0.5;
		float rub = smoothstep(0.6, 0.9, wear * (nz(opos.zy * 8.0 + opos.x * 11.0).b * 0.8 + 0.35));
		col = mix(col, vec3(0.07), rub * 0.25);
		rough = 0.50 + g * 0.16 - rub * 0.12;
		bend = vec3(g, nz((opos.yz - opos.x) * 37.0).g - 0.5, 0.0) * 0.05;
	} else if (kind == 4) {
		// rubber: stippled, light-swallowing
		float g = nz(opos.zy * 60.0 + opos.x * 47.0).r - 0.5;
		col *= 0.85 + g * 0.7;
		f0 = 0.03;
		rough = 0.86;
		bend = vec3(g, g, -g) * 0.25;
	} else if (kind == 5) {
		// oiled walnut, cut out of the solid: growth rings about an axis beside the stock,
		// so the grain runs on round every curve; a few darker streaks, fine open pores
		vec3 p = opos;
		float flow = nz(vec2(p.z * 0.30, p.y * 0.55 + p.x * 0.4) + 0.21).r - 0.5;
		float flow2 = nz(vec2(p.z * 0.95, p.y * 1.4 - p.x) + 0.63).g - 0.5;
		float r = length(p.xy - vec2(0.085, -0.16)) + p.z * 0.035 + flow * 0.030 + flow2 * 0.006;
		float streak = nz(vec2(p.z * 0.16, r * 3.4) + 0.17).g;
		float ring = nz(vec2(p.z * 0.10 + 0.5, r * 13.0)).r;
		float fibre = nz(vec2(p.z * 1.5, r * 52.0)).r;
		float pore = nz(vec2(p.z * 4.2, r * 105.0) + 0.4).b;
		vec3 dark = col * vec3(0.30, 0.24, 0.21);
		vec3 warm = col * vec3(1.22, 1.08, 0.90);
		col = mix(warm, col * 0.82, smoothstep(0.34, 0.62, ring));
		col = mix(col, dark, smoothstep(0.50, 0.74, streak) * 0.72);
		col *= 0.84 + 0.32 * fibre;
		col *= 1.0 - 0.38 * smoothstep(0.60, 0.8, pore);
		rough = 0.50 + (fibre - 0.5) * 0.16 + 0.1 * smoothstep(0.62, 0.8, pore);
		f0 = 0.042;
		bend = vec3(0.0, fibre - 0.5, 0.0) * 0.06;
	} else if (kind == 6) {
		// laminated birch: thin veneers standing on edge, stained in turn, cut across by
		// every curve of the stock; a satin lacquer
		float lay = opos.x / 0.0016 + (textureLod(noise_tex, opos.zy * 0.35, 3.0).r - 0.5) * 1.6;
		float which = fract(lay * 0.5);
		float aa = clamp(fwidth(lay) * 0.5, 0.02, 0.5);
		float t = smoothstep(0.25 - aa * 0.5, 0.25 + aa * 0.5, which) - smoothstep(0.75 - aa * 0.5, 0.75 + aa * 0.5, which);
		float third = step(0.66, fract(floor(lay * 0.5) * 0.381));
		float fibre = nz(vec2(opos.z * 2.2, opos.y * 48.0 + floor(lay) * 0.37)).r;
		vec3 a = col;
		vec3 b = mix(vec3(0.028, 0.028, 0.026), col * vec3(0.45, 0.5, 0.42), third);
		col = mix(a, b, t) * (0.72 + 0.5 * fibre);
		rough = 0.42 + (fibre - 0.5) * 0.12;
		f0 = 0.045;
	} else if (kind == 7 || kind == 8) {
		// brass and copper, a little tarnished
		float g = nz(opos.zy * 7.0 + UV.x).g;
		metal = true;
		col *= 0.78 + 0.34 * g;
		rough = 0.27 + (1.0 - g) * 0.2;
	} else if (kind == 9) {
		// coated glass over a black tube: dark, with a green and purple bloom
		vec3 wn0 = normalize((MODEL_MATRIX * vec4(n, 0.0)).xyz);
		float ndv = abs(dot(wn0, normalize(CAMERA_POSITION_WORLD - wpos)));
		col = vec3(0.002);
		f0 = 0.02 + 0.05 * (1.0 - ndv);
		rough = 0.05;
	} else if (kind == 10) {
		// the inside of barrels, ports and tubes
		col *= 0.35;
		f0 = 0.01;
		rough = 0.8;
		shade = 0.35;
	} else if (kind == 11) {
		// coin-finished action, engraved by hand
		vec2 c = an.y > 0.7 ? opos.zx : opos.zy;
		vec4 e = texture(engraving, c * 24.0);
		metal = true;
		col *= mix(1.0, 0.30, e.a * (1.0 - wear));
		bend = vec3(0.0, e.y - 0.5, 0.5 - e.x) * 0.5 * (1.0 - wear);
		rough = 0.30 + 0.2 * e.a + (nz(c * 5.0).g - 0.5) * 0.12;
	} else if (kind == 12) {
		// knurling: UV.x counts the ridges round, UV.y is metres along
		float u = UV.x;
		float aa = fwidth(u);
		float ridge = abs(fract(u) - 0.5) * 2.0;
		float fade = 1.0 - smoothstep(0.35, 0.9, aa);
		shade = mix(0.8, 0.45 + 0.65 * ridge, fade);
		rough = 0.5;
	} else if (kind == 13) {
		// shooting gloves: grained leather on the palm, brushed softshell on the back,
		// stitched together along the seam (UV2.y = 0)
		vec3 q = vec3(UV.x, UV.y, UV2.x);
		float leather = smoothstep(-0.02, 0.02, UV2.y);
		float g = nz(q.xz * 9.0 + q.y * 3.0).r;
		float crease = nz(vec2(q.z * 11.0, q.x * 3.0 + q.y * 5.0) + 0.3).g;
		float grain = nz(q.xz * 40.0 + q.y * 31.0).b - 0.5;
		float weave = nz(vec2(q.x * 46.0 + q.z * 21.0, q.z * 44.0 - q.x * 23.0 + q.y * 30.0)).g - 0.5;
		col *= mix(0.80 + 0.3 * g + weave * 0.45, 0.70 + 0.5 * g, leather);
		col *= 1.0 - 0.3 * smoothstep(0.55, 0.8, crease) * leather;
		bend = mix(vec3(weave, weave, -weave) * 0.22, vec3(grain, 0.0, (crease - 0.5) * 1.6) * 0.25, leather);
		float seam = 1.0 - smoothstep(0.02, 0.075, abs(UV2.y));
		shade *= 1.0 - 0.5 * seam;
		rough = mix(0.92, 0.58 - g * 0.1, leather);
		f0 = mix(0.02, 0.036, leather);
	} else if (kind == 14) {
		// the hunting jacket: a dense brushed twill
		vec3 q = vec3(UV.x, UV.y, UV2.x);
		float g = nz(q.xz * 5.0 + q.y * 2.0).r;
		float tw = nz(vec2(q.z * 55.0 + q.x * 30.0, q.x * 40.0 - q.z * 20.0 + q.y * 36.0)).g - 0.5;
		col *= (0.75 + 0.45 * g) * (1.0 + tw * 0.55);
		bend = vec3(tw, tw, -tw) * 0.3;
		rough = 0.95;
		f0 = 0.02;
	} else if (kind == 16) {
		rough = 0.35;                // beads, dots, painted marks: plain and bright
	} else if (kind == 17) {
		// colour case-hardening: soft clouds of blue, straw and plum on grey steel
		vec2 c = (an.x > 0.6 ? opos.zy : opos.zx + 0.3) + opos.x * 0.7;
		vec2 wave = (nz(c * 0.9).rg - 0.5) * 0.05;
		float a = nz((c + wave) * 1.1).g;
		float b = nz((c - wave) * 1.6 + 0.4).r;
		float d = nz(c * 0.8 + 0.7).b;
		vec3 q = mix(vec3(0.205, 0.208, 0.212), vec3(0.105, 0.125, 0.168), smoothstep(0.30, 0.72, a));
		q = mix(q, vec3(0.215, 0.168, 0.118), smoothstep(0.42, 0.80, b) * 0.65);
		q = mix(q, vec3(0.135, 0.105, 0.128), smoothstep(0.45, 0.8, d) * 0.55);
		metal = true;
		col = mix(q, vec3(0.32), smoothstep(0.55, 0.9, wear * (0.5 + b * 0.6)) * 0.5);
		rough = 0.38 + (b - 0.5) * 0.10;
	}
	// checkering: rows of small pyramids cut into the wood, a border line round the panel
	if (UV2.y > -0.003 && (kind == 5 || kind == 6)) {
		vec2 c = an.y > 0.8 ? opos.zx : opos.zy;
		const float pitch = 0.0021;
		float a = (c.x * 0.53 + c.y * 0.85) / pitch;
		float b = (c.x * 0.53 - c.y * 0.85) / pitch;
		float aa = max(fwidth(a), fwidth(b));
		float fade = 1.0 - smoothstep(0.35, 0.85, aa);
		float in_panel = smoothstep(0.0, 0.0004, UV2.y);
		float ta = fract(a) - 0.5;
		float tb = fract(b) - 0.5;
		float groove = max(abs(ta), abs(tb)) * 2.0;            // 1 down in the grooves
		vec2 slope = abs(ta) > abs(tb) ? vec2(0.53, 0.85) * sign(ta) : vec2(0.53, -0.85) * sign(tb);
		vec3 tilt = an.y > 0.8 ? vec3(slope.y, 0.0, slope.x) : vec3(0.0, slope.y, slope.x);
		bend = mix(bend, tilt * 0.75 * fade, in_panel);
		shade *= mix(1.0, mix(0.62, 1.0 - 0.75 * smoothstep(0.55, 1.0, groove), fade), in_panel);
		rough = mix(rough, 0.6, in_panel);
		float line = 1.0 - smoothstep(0.0003, 0.0008, abs(UV2.y));
		shade *= 1.0 - 0.6 * line;
	}
	vec3 wn = normalize((MODEL_MATRIX * vec4(normalize(n + bend), 0.0)).xyz);
	vec3 v = normalize(CAMERA_POSITION_WORLD - wpos);
	// rain leaves everything darker and shinier
	float wet = atmo_weather.z * 0.6;
	if (!metal) {
		col *= 1.0 - 0.3 * wet;
	}
	rough = clamp(mix(rough, 0.22, wet * 0.7), 0.04, 1.0);
	float ndv = clamp(dot(wn, v), 0.02, 1.0);
	occ_v = shade * open_v;
	vec3 f = metal ? col : vec3(f0);
	float fr = pow(1.0 - ndv, 5.0) * (1.0 - rough * 0.75);
	vec3 refl = f + (max(vec3(1.0 - rough), f) - f) * fr;
	vec3 r = reflect(-v, wn);
	vec3 light = around(r, rough) * refl * mix(1.0, occ_v, 0.85);
	if (kind == 9) {
		// the coating's bloom shifts with the angle
		light += around(r, rough) * mix(vec3(0.006, 0.016, 0.010), vec3(0.014, 0.007, 0.016), smoothstep(0.55, 0.95, ndv));
	}
	if (kind == 16) {
		light += soft_light(vec3(0.0, 1.0, 0.0)) * col;        // beads and marks are there to be seen
	} else if (!metal) {
		light += soft_light(wn) * col * occ_v;
	}
	f0_v = f;
	rough_v = rough;
	ALBEDO = metal ? vec3(0.0) : seen(col);
	METALLIC = 0.0;
	ROUGHNESS = rough;
	SPECULAR = 0.5;
	EMISSION = seen(light);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (ndl > 0.0) {
		float at = ATTENUATION;
		if (LIGHT_IS_DIRECTIONAL) {
			at *= sun_clear(wpos, atmo_sun_dir);
		}
		at *= mix(0.35, 1.0, clamp(occ_v * 1.6, 0.0, 1.0));
		vec3 rad = LIGHT_COLOR * at;
		DIFFUSE_LIGHT += rad * ndl / PI;
		float ndv = max(dot(NORMAL, VIEW), 1e-3);
		vec3 h = normalize(VIEW + LIGHT);
		float ndh = clamp(dot(NORMAL, h), 0.0, 1.0);
		float ldh = clamp(dot(LIGHT, h), 0.0, 1.0);
		float a = rough_v * rough_v;
		float am = ndh * a;
		float q = a / max(1.0 - ndh * ndh + am * am, 1e-6);
		float g = 0.5 / max(mix(2.0 * ndl * ndv, ndl + ndv, a), 1e-4);
		SPECULAR_LIGHT += rad * min(ndl * q * q / PI * g, 60.0) * (f0_v + (1.0 - f0_v) * pow(1.0 - ldh, 5.0));
	}
}
