// The elkhound's coat (DogModel), shared by dog.gdshader (the body itself) and
// dog_shell.gdshader (#define SHELL: the fur). The fur is a stack of shells: copies of
// the skin pushed out along the normal and combed back and down, where only single
// hairs are drawn - so the outline is soft and the coat has depth: long in the ruff,
// on the thighs and the tail, short on the face and the legs.
// COLOR.rgb is the base colour (as meant to be seen), COLOR.a what the surface is
// (1 fur, 0.4 wet nose, 0.3 lips, 0.2 eye). UV is the rest-pose (z, y) and UV2.x the
// rest-pose x, in metres, so the hair rides with the skin; UV2.y is how long the coat
// is there (m).
#include "res://shaders/atmo.gdshaderinc"

uniform sampler2D hair_tex : filter_linear_mipmap, repeat_enable;
uniform float layer = 0.0;           // shells: 0 at the skin .. 1 at the tips

varying vec3 rest;
varying vec3 mnrm;                   // rest-pose normal: which way the hair is laid on
varying vec3 wpos;
varying float kind;
varying float cloud_v;
varying float spec_v;
varying float fur_len;
varying float dist_v;
varying float rim_k;                 // no glowing outline on the bare face

void vertex() {
	rest = vec3(UV2.x, UV.y, UV.x);
	mnrm = NORMAL;
	kind = COLOR.a;
	fur_len = UV2.y;
#ifdef SHELL
	// out along the normal, the tips combed back towards the tail and down
	float h = layer;
	vec3 comb = vec3(0.0, -0.2, 0.3) * h * h;
	VERTEX += (NORMAL * h + comb) * fur_len * step(0.9, kind);
#endif
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	cloud_v = atmo_cloud_sun(wpos);
	dist_v = length(wpos - CAMERA_POSITION_WORLD);
}

// The hair pattern: fine streaks laid the way the coat grows - back along the body,
// down the chest and the legs - taken on whichever plane the skin faces most.
// r: single hairs, g: locks of hair, b: broad tone
vec3 hair(vec3 p, vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	float legk = (1.0 - smoothstep(0.2, 0.3, p.y)) * smoothstep(0.04, 0.09, abs(p.x));
	// (short strands: drawn much longer, single hairs stand off the outline like needles)
	vec3 side = texture(hair_tex, vec2(p.z * 4.0 + p.y * 0.8, p.y * 8.0)).rgb;      // flanks: back and a little down
	vec3 top = texture(hair_tex, vec2(p.z * 4.0 + 0.31, p.x * 8.0)).rgb;            // back and belly
	vec3 front = texture(hair_tex, vec2(p.x * 8.0 + 0.63, p.y * 4.0)).rgb;          // chest and face: down
	vec3 body = side * w.x + top * w.y + front * w.z;
	vec3 leg = texture(hair_tex, vec2((p.x + p.z) * 8.0 + 0.17, p.y * 4.0)).rgb;    // legs: down
	return mix(body, leg, legk);
}

void fragment() {
	vec3 col = COLOR.rgb * COLOR.rgb;
	float rough = 0.95;
	float spec = 0.08;
#ifdef SHELL
	if (kind < 0.9 || fur_len < 0.003 || dist_v > 32.0) {
		discard;
	}
#endif
	if (kind > 0.9) {
		vec3 hr = hair(rest, normalize(mnrm));
		vec3 locks = texture(hair_tex, rest.zy * 0.9 + rest.x * 0.7 + 0.5).rgb;
#ifdef SHELL
		// only single hairs out here, fewer and finer towards the tips, in locks
		float strand = hr.r * 0.7 + locks.g * 0.45;
		if (strand < 0.33 + layer * 0.62) {
			discard;
		}
		// deep in the coat it is darker; the tips of the guard hairs are black over the
		// saddle and silver over the rest
		// (every guard hair is black-tipped: darker over the saddle, a grey sheen over the
		// rest; the legs and belly stay pale)
		float dark = 1.0 - smoothstep(0.08, 0.17, dot(col, vec3(0.333)));
		float body = smoothstep(0.26, 0.34, rest.y);
		col *= mix(0.74, 1.05, layer);
		col = mix(col, col * mix(mix(1.05, 0.85, body), 0.55, dark), layer * layer);
		// single black-tipped guard hairs, scattered, thickest on the saddle
		float tip = step(0.78 - 0.12 * dark, texture(hair_tex, rest.zy * 17.0 + rest.x * 11.0).r) * layer * body;
		col *= 1.0 - 0.7 * tip;
#else
		col *= 0.66 + 0.5 * hr.r;
#endif
		col *= 0.86 + 0.28 * hr.b;
		// the line of the mouth along the side of the muzzle, from the corner to the nose
		// (rest-pose metres, as DogModel builds it after lowering it on the legs)
		float ym = 0.544 + 0.004 * (1.0 - smoothstep(-0.455, -0.43, rest.z)) - 0.0025 * smoothstep(-0.415, -0.403, rest.z);
		float lip_w = mix(0.0015, 0.0008, 1.0 - smoothstep(-0.455, -0.43, rest.z));
		float mouth = (1.0 - smoothstep(lip_w, lip_w * 2.0, abs(rest.y - ym))) * (1.0 - smoothstep(-0.41, -0.401, rest.z)) * smoothstep(-0.462, -0.44, rest.z);
		col = mix(col, vec3(0.015), mouth * 0.6);
		// a little shade under the body and between the legs
		col *= mix(0.8, 1.0, smoothstep(0.17, 0.4, rest.y));
		rough = 0.95;
		spec = 0.05;
	} else if (kind > 0.35) {
		rough = 0.55;          // the nose: damp leather, two nostrils
		spec = 0.2;
		vec2 nd = vec2(abs(rest.x) - 0.0075, rest.y - 0.5795);   // (the nose's own kind: no z test)
		col *= mix(0.25, 1.0, smoothstep(0.002, 0.0038, length(nd * vec2(1.0, 1.6))));
	} else if (kind > 0.25) {
		rough = 0.95;          // lips and the skin round the eyes: dark and dull
		spec = 0.02;
	} else {
		rough = 0.28;          // eye: dark brown and moist, a small point of light
		spec = 0.4;
	}
	rim_k = smoothstep(-0.355, -0.305, rest.z);
	vec4 haze = atmo_fogging(wpos, CAMERA_POSITION_WORLD);
	ALBEDO = col * atmo_keep(haze.a);
	ROUGHNESS = rough;
	SPECULAR = spec * (1.0 - haze.a);
	spec_v = SPECULAR;
	// light bounced up from the ground into the undersides, and a little open sky into
	// the shade (greyed, or the grey coat turns blue)
	vec3 wn = normalize((INV_VIEW_MATRIX * vec4(normalize(NORMAL), 0.0)).xyz);
	vec3 sky_c = mix(vec3(dot(mix(atmo_horizon, atmo_top, 0.3), vec3(0.333))), mix(atmo_horizon, atmo_top, 0.3), 0.15);
	vec3 ground_c = vec3(0.38, 0.38, 0.37);
	float day = 0.3 + 0.7 * clamp(dot(atmo_sun_col, vec3(0.33)), 0.0, 1.0);
	vec3 fill = ground_c * ground_c * (1.0 - smoothstep(-0.8, 0.1, wn.y)) * day + sky_c * sky_c * 0.26 * (0.6 + 0.4 * wn.y) * day;
	EMISSION = atmo_emit(haze, col * fill);
}

void light() {
	float cl = LIGHT_IS_DIRECTIONAL ? cloud_v : 1.0;
	vec3 rad = LIGHT_COLOR * ATTENUATION * cl;
	if (kind > 0.9) {
		// fur: light creeps round into the shade; with the sun behind, the outline glows
		// through the hair tips
		float ndl = dot(NORMAL, LIGHT);
		float wrap = clamp((ndl + 0.35) / 1.35, 0.0, 1.0);
		float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float rim = pow(1.0 - ndv, 5.0) * smoothstep(0.3, 0.9, dot(LIGHT, -VIEW)) * (1.0 - smoothstep(15.0, 30.0, dist_v)) * rim_k;
		DIFFUSE_LIGHT += rad * wrap * wrap * 0.95 / PI;
		SPECULAR_LIGHT += rad * vec3(1.0, 0.95, 0.88) * rim * 0.35;
	} else {
		vec3 dl = vec3(0.0);
		vec3 sl = vec3(0.0);
		atmo_light(NORMAL, LIGHT, VIEW, rad, ROUGHNESS, METALLIC, spec_v, ALBEDO, SPECULAR_AMOUNT, 1, true, dl, sl);
		DIFFUSE_LIGHT += dl;
		SPECULAR_LIGHT += sl;
	}
}
