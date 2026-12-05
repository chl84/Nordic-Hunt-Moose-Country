class_name DogModel
extends RefCounted
## Procedural grey Norwegian elkhound: skeleton and skinned mesh, built like the moose
## (MooseModel) and drawn with its own coat shader (dog.gdshader) and a stack of fur
## shells (dog_shell.gdshader). Model space as the moose's: nose towards -Z, +Y up,
## paws on y = 0; all bones rest un-rotated.
## About 52 cm at the withers: square and compact, a deep chest, short thick neck in a
## ruff, a wedge-shaped head with small erect ears, and the tail in a tight fat curl on
## the back. Grey with a darker saddle and black-tipped guard hairs, a pale harness mark
## behind the shoulder, silver-cream legs, chest and belly, and a dark mask.

enum B { ROOT, HIPS, CHEST, NECK, HEAD, JAW, TAIL, FL_U, FL_L, FR_U, FR_L, HL_T, HL_S, HL_C, HR_T, HR_S, HR_C }

## name, parent, rest position (model space)
const BONES := [
	["root", -1, Vector3(0, 0, 0)],
	["hips", 0, Vector3(0, 0.41, 0.14)],
	["chest", 1, Vector3(0, 0.41, -0.12)],
	["neck", 2, Vector3(0, 0.45, -0.25)],
	["head", 3, Vector3(0, 0.61, -0.345)],
	["jaw", 4, Vector3(0, 0.565, -0.42)],
	["tail", 1, Vector3(0, 0.49, 0.235)],
	["fl_upper", 2, Vector3(-0.075, 0.37, -0.19)],
	["fl_lower", 7, Vector3(-0.075, 0.235, -0.195)],
	["fr_upper", 2, Vector3(0.075, 0.37, -0.19)],
	["fr_lower", 9, Vector3(0.075, 0.235, -0.195)],
	["hl_thigh", 1, Vector3(-0.08, 0.39, 0.168)],
	["hl_shin", 11, Vector3(-0.08, 0.245, 0.11)],
	["hl_hock", 12, Vector3(-0.08, 0.125, 0.215)],
	["hr_thigh", 1, Vector3(0.08, 0.39, 0.168)],
	["hr_shin", 14, Vector3(0.08, 0.245, 0.11)],
	["hr_hock", 15, Vector3(0.08, 0.125, 0.215)],
]

const SHELLS := 10               ## fur shells over the skin

const FUR := 1.0
const NOSE := 0.4
const LIP := 0.3
const EYE := 0.2

const GREY := Color(0.45, 0.445, 0.435)
const SADDLE := Color(0.22, 0.22, 0.218)
const PALE := Color(0.69, 0.675, 0.635)
const RUFF := Color(0.59, 0.585, 0.57)
const MASK := Color(0.19, 0.185, 0.18)

static var _mesh: ArrayMesh
static var _material: ShaderMaterial
static var _material_far: ShaderMaterial

static func clear_cache() -> void:
	_mesh = null
	_material = null
	_material_far = null

const DROP := 0.03               ## how much shorter in the leg than the tables below
const NECK_IN := 0.025           ## and how much shorter in the neck (the head comes back)

## The tables are laid out a little long in the leg: everything above the paws comes
## down by up to DROP, the legs taking it up evenly.
static func _squash(p: Vector3) -> Vector3:
	var z := p.z * (0.9 if p.z > 0.0 else 1.0) + NECK_IN * smoothstep(-0.24, -0.34, p.z)
	return Vector3(p.x, p.y - DROP * smoothstep(0.0, 0.42, p.y), z)

static func rest(b: int) -> Vector3:
	return _squash(BONES[b][2])

static func make_skeleton() -> Skeleton3D:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton"
	for i in BONES.size():
		var b: Array = BONES[i]
		skel.add_bone(b[0])
		var parent: int = b[1]
		if parent >= 0:
			skel.set_bone_parent(i, parent)
			skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, rest(i) - rest(parent)))
		else:
			skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, rest(i)))
	skel.reset_bone_poses()
	return skel

## The coat, with the fur shells chained on as further passes.
static func material() -> ShaderMaterial:
	if _material == null:
		var hair := WorldUtil.noise_texture(256, 515, [0.22, 0.09, 0.03])
		_material = ShaderMaterial.new()
		_material.shader = load("res://shaders/dog.gdshader")
		_material.set_shader_parameter("hair_tex", hair)
		var prev := _material
		var shell := load("res://shaders/dog_shell.gdshader")
		for i in SHELLS:
			var m := ShaderMaterial.new()
			m.shader = shell
			m.set_shader_parameter("hair_tex", hair)
			m.set_shader_parameter("layer", float(i + 1) / SHELLS)
			prev.next_pass = m
			prev = m
	return _material

## Single-pass coat without fur shells for distances past the shell cutoff (>32 m).
static func material_far() -> ShaderMaterial:
	if _material_far == null:
		var hair := WorldUtil.noise_texture(256, 515, [0.22, 0.09, 0.03])
		_material_far = ShaderMaterial.new()
		_material_far.shader = load("res://shaders/dog.gdshader")
		_material_far.set_shader_parameter("hair_tex", hair)
	return _material_far

static func mesh() -> ArrayMesh:
	if _mesh == null:
		_mesh = _build()
	return _mesh

static func _c(c: Color, kind: float) -> Color:
	return Color(c.r, c.g, c.b, kind)

static func _build() -> ArrayMesh:
	var k := MeshKit.new(true)
	var fur := PackedFloat32Array()      # coat length per vertex, filled part by part
	var sides := 18
	# ---- body, neck and head as one skin
	# z, top y, bottom y, half width, bones, mask 0..1, pinch, squareness
	var st := [
		[0.252, 0.47, 0.4, 0.03, [B.HIPS, 1.0], 0.0, 0.2, 2.0],
		[0.242, 0.495, 0.335, 0.088, [B.HIPS, 1.0], 0.0, 0.22, 2.1],
		[0.22, 0.508, 0.295, 0.128, [B.HIPS, 1.0], 0.0, 0.22, 2.2],
		[0.176, 0.512, 0.278, 0.142, [B.HIPS, 1.0], 0.0, 0.2, 2.2],
		[0.12, 0.508, 0.29, 0.137, [B.HIPS, 1.0], 0.0, 0.2, 2.1],
		[0.06, 0.506, 0.325, 0.13, [B.HIPS, 1.0], 0.0, 0.18, 2.1],
		[-0.004, 0.509, 0.29, 0.137, [B.HIPS, 0.5, B.CHEST, 0.5], 0.0, 0.16, 2.1],
		[-0.065, 0.516, 0.25, 0.162, [B.CHEST, 1.0], 0.0, 0.16, 2.2],
		[-0.14, 0.526, 0.236, 0.172, [B.CHEST, 1.0], 0.0, 0.17, 2.2],
		[-0.2, 0.537, 0.244, 0.166, [B.CHEST, 1.0], 0.0, 0.2, 2.2],
		[-0.245, 0.56, 0.27, 0.153, [B.CHEST, 0.6, B.NECK, 0.4], 0.0, 0.2, 2.1],
		[-0.267, 0.595, 0.318, 0.148, [B.NECK, 1.0], 0.0, 0.16, 2.0],
		[-0.295, 0.63, 0.385, 0.137, [B.NECK, 0.6, B.HEAD, 0.4], 0.0, 0.14, 2.0],
		[-0.318, 0.656, 0.448, 0.113, [B.NECK, 0.2, B.HEAD, 0.8], 0.0, 0.14, 2.0],
		[-0.341, 0.675, 0.503, 0.108, [B.HEAD, 1.0], 0.0, 0.18, 2.1],
		[-0.365, 0.693, 0.52, 0.11, [B.HEAD, 1.0], 0.0, 0.18, 2.2],
		[-0.39, 0.7, 0.528, 0.106, [B.HEAD, 1.0], 0.0, 0.16, 2.2],
		[-0.413, 0.687, 0.533, 0.092, [B.HEAD, 1.0], 0.0, 0.14, 2.2],
		[-0.429, 0.648, 0.536, 0.072, [B.HEAD, 1.0], 0.12, 0.12, 2.3],
		[-0.447, 0.637, 0.538, 0.064, [B.HEAD, 1.0], 0.32, 0.1, 2.4],
		[-0.466, 0.634, 0.541, 0.056, [B.HEAD, 1.0], 0.55, 0.08, 2.4],
		[-0.484, 0.627, 0.545, 0.048, [B.HEAD, 1.0], 0.78, 0.06, 2.4],
		[-0.498, 0.62, 0.551, 0.038, [B.HEAD, 1.0], 0.93, 0.05, 2.3],
		[-0.508, 0.613, 0.562, 0.023, [B.HEAD, 1.0], 1.0, 0.04, 2.0],
	]
	var rings := []
	var cols := []
	var bw := []
	var jaw_flags := []        # per ring vertex: below the mouth line, so it moves with the jaw
	for s in st:
		var z: float = s[0]
		rings.append(MooseModel._torso_ring(z, s[1], s[2], s[3], sides, s[6], 0.0, s[7]))
		var head_k := smoothstep(-0.315, -0.345, z)
		var mask: float = s[5]
		var rc := []
		for i in sides:
			var up := sin(TAU * float(i) / sides)
			# cream under the belly, grey on the sides, the dark saddle over the back
			var c := PALE.lerp(GREY, smoothstep(-0.65, -0.2, up))
			c = c.lerp(SADDLE, smoothstep(-0.1, 0.9, up) * smoothstep(-0.34, -0.22, z) * smoothstep(0.17, 0.06, z) * 0.85)
			# the pale harness mark: a band behind the shoulder, from the elbow to the withers
			c = c.lerp(PALE, (1.0 - smoothstep(0.012, 0.055, absf(z + 0.12 + up * 0.07))) * smoothstep(-0.55, -0.25, up) * smoothstep(0.97, 0.7, up) * 0.6)
			# pale breeches on the backs of the thighs, round under the tail
			c = c.lerp(PALE.lerp(GREY, 0.3), smoothstep(0.13, 0.22, z) * smoothstep(0.35, -0.3, up) * 0.85)
			# a thick lighter ruff round the neck, darker along its top; a cream bib in front
			# (a long soft run from the saddle into the ruff, dark along the top of the neck)
			var neck_k := smoothstep(-0.17, -0.3, z) * (1.0 - head_k)
			c = c.lerp(RUFF.lerp(SADDLE, smoothstep(0.45, 0.95, up) * 0.75), neck_k * smoothstep(0.98, 0.3, up) * 0.85)
			c = c.lerp(PALE.lerp(GREY, 0.35), smoothstep(-0.2, -0.27, z) * (1.0 - head_k) * smoothstep(0.15, -0.55, up))
			# a pale throat, up under the jaw
			c = c.lerp(PALE, smoothstep(-0.26, -0.3, z) * smoothstep(-0.44, -0.4, z) * smoothstep(-0.2, -0.6, up) * 0.8)
			# the head grey with paler cheeks and throat, the muzzle in a dark mask, and
			# a thin dark line of lips along the bottom of the muzzle
			var hc := GREY.lerp(PALE, 0.22 + smoothstep(-0.05, -0.7, up) * 0.45)
			# paler cheeks under the eyes
			hc = hc.lerp(PALE, smoothstep(0.55, 0.0, absf(up + 0.05)) * smoothstep(-0.36, -0.39, z) * smoothstep(-0.46, -0.43, z) * 0.6)
			hc = hc.lerp(PALE, smoothstep(0.45, 0.75, up) * smoothstep(0.98, 0.85, up) * smoothstep(-0.39, -0.41, z) * smoothstep(-0.44, -0.42, z) * 0.45)
			c = c.lerp(hc, head_k)
			c = c.lerp(MASK.lerp(GREY, 0.05 + 0.25 * smoothstep(0.6, 1.0, up)), mask * (0.75 + 0.25 * smoothstep(-0.5, 0.2, up)))
			var kind := FUR
			# the lower jaw under the mask too, dark grey
			if z < -0.43 and up < -0.3:
				c = c.lerp(GREY, 0.35)
			rc.append(_c(c, kind))
			jaw_flags.append(z < -0.425 and up < -0.2)
		cols.append(rc)
		bw.append(s[4])
	var t0 := k.count()
	k.loft(rings, cols, true, true, bw)
	for i in range(t0, k.count()):
		fur.append(_torso_fur(k.v[i]))
	# the lower jaw is the bottom of the muzzle below the mouth line: it hangs from the
	# jaw bone (half way at the corner of the mouth), so the mouth opens to bark
	for j in jaw_flags.size():
		if jaw_flags[j]:
			var vi := t0 + j
			var w := 0.5 if k.v[vi].z > -0.44 else 1.0
			k.bones[vi * 4] = B.JAW
			k.weights[vi * 4] = w
			k.bones[vi * 4 + 1] = B.HEAD
			k.weights[vi * 4 + 1] = 1.0 - w
			k.weights[vi * 4 + 2] = 0.0
			k.weights[vi * 4 + 3] = 0.0
	# ---- legs: strong and straight in front, well bent behind, silver-cream below
	for side in [-1.0, 1.0]:
		var up_b := B.FL_U if side < 0 else B.FR_U
		var lo_b := B.FL_L if side < 0 else B.FR_L
		var x: float = side * 0.075
		var fl := [
			[0.4, -0.186, 0.066, 0.097, [B.CHEST, 1.0], side * 0.07],
			[0.33, -0.188, 0.062, 0.088, [up_b, 1.0], side * 0.073],
			[0.27, -0.183, 0.05, 0.072, [up_b, 1.0]],
			[0.235, -0.191, 0.045, 0.06, [up_b, 0.5, lo_b, 0.5]],
			[0.18, -0.197, 0.039, 0.045, [lo_b, 1.0]],
			[0.12, -0.2, 0.03, 0.034, [lo_b, 1.0]],
			[0.088, -0.201, 0.032, 0.036, [lo_b, 1.0]],
			[0.062, -0.206, 0.026, 0.029, [lo_b, 1.0]],
			[0.04, -0.213, 0.029, 0.034, [lo_b, 1.0]],
		]
		t0 = k.count()
		_leg(k, x, fl, 0.27, GREY.lerp(PALE, 0.45))
		for i in range(t0, k.count()):
			var y: float = k.v[i].y
			# the back of the foreleg carries a little feathering
			fur.append(lerpf(0.002, 0.024, smoothstep(0.22, 0.36, y)) + 0.005 * smoothstep(-0.19, -0.16, k.v[i].z) * smoothstep(0.12, 0.2, y))
		t0 = k.count()
		_paw(k, Vector3(x, 0.0, -0.218), lo_b)
		for i in range(t0, k.count()):
			fur.append(0.004)
		var th := B.HL_T if side < 0 else B.HR_T
		var sh := B.HL_S if side < 0 else B.HR_S
		var hk := B.HL_C if side < 0 else B.HR_C
		var hx: float = side * 0.08
		var hl := [
			[0.42, 0.165, 0.06, 0.11, [B.HIPS, 1.0], side * 0.066],
			[0.35, 0.15, 0.076, 0.112, [th, 1.0], side * 0.084],
			[0.29, 0.128, 0.066, 0.098, [th, 1.0]],
			[0.247, 0.112, 0.05, 0.066, [th, 0.5, sh, 0.5]],
			[0.2, 0.14, 0.043, 0.062, [sh, 1.0]],
			[0.155, 0.18, 0.036, 0.048, [sh, 1.0]],
			[0.128, 0.209, 0.033, 0.042, [sh, 0.5, hk, 0.5]],
			[0.095, 0.204, 0.024, 0.027, [hk, 1.0]],
			[0.05, 0.2, 0.024, 0.026, [hk, 1.0]],
			[0.032, 0.197, 0.028, 0.033, [hk, 1.0]],
		]
		t0 = k.count()
		_leg(k, hx, hl, 0.2)
		for i in range(t0, k.count()):
			var y: float = k.v[i].y
			# thick breeches on the backs of the thighs
			fur.append(lerpf(0.002, 0.015, smoothstep(0.2, 0.33, y)) + 0.004 * smoothstep(0.24, 0.32, y) * smoothstep(0.14, 0.19, k.v[i].z))
		t0 = k.count()
		_paw(k, Vector3(hx, 0.0, 0.192), hk)
		for i in range(t0, k.count()):
			fur.append(0.004)
	# ---- the points of the elbows and the hocks
	t0 = k.count()
	for side in [-1.0, 1.0]:
		k.set_bone(B.FL_U if side < 0 else B.FR_U)
		k.sphere(Vector3(side * 0.075, 0.262, -0.168), Vector3(0.028, 0.03, 0.026), 8, 4, _c(GREY.lerp(PALE, 0.4), FUR))
		k.set_bone(B.HL_C if side < 0 else B.HR_C)
		k.sphere(Vector3(side * 0.08, 0.132, 0.226), Vector3(0.022, 0.028, 0.024), 8, 4, _c(PALE, FUR))
	for i in range(t0, k.count()):
		fur.append(0.008)
	# ---- ears: short, wide-based and pricked, set wide apart; grey with dark edges
	t0 = k.count()
	for side in [-1.0, 1.0]:
		k.set_bone(B.HEAD)
		var base := Vector3(side * 0.054, 0.676, -0.37)
		var along := Vector3(side * 0.32, 1.0, 0.08).normalized()
		var hollow := Vector3(side * 0.45, 0.0, -1.0)
		hollow = (hollow - along * hollow.dot(along)).normalized()
		_ear(k, base, along, hollow, 0.07, 0.046, 0.014, 0.034)
	for i in range(t0, k.count()):
		fur.append(0.0)       # (shells off a thin plate float beside it as stray outlines)
	# ---- eyes: dark brown almonds in a rim of dark skin, under a brow
	t0 = k.count()
	for side in [-1.0, 1.0]:
		k.set_bone(B.HEAD)
		var eb := Basis(Vector3.UP, side * 0.38) * Basis(Vector3.FORWARD, side * -0.2)
		k.sphere(Vector3(side * 0.045, 0.645, -0.421), Vector3(0.0158, 0.0088, 0.0088), 12, 6, _c(MASK, LIP), null, eb)
		k.sphere(Vector3(side * 0.047, 0.644, -0.423), Vector3(0.0118, 0.0082, 0.0083), 12, 6, _c(Color(0.16, 0.09, 0.045), EYE), null, eb)
		# the upper lid, drawn down over the top of the eye
		k.sphere(Vector3(side * 0.0464, 0.6496, -0.4226), Vector3(0.0142, 0.0045, 0.0094), 12, 6, _c(MASK.lerp(GREY, 0.35), LIP), null, eb)
	for i in range(t0, k.count()):
		fur.append(0.0)
	# ---- a black, wet nose
	t0 = k.count()
	k.set_bone(B.HEAD)
	k.sphere(Vector3(0, 0.612, -0.506), Vector3(0.02, 0.0122, 0.0068), 12, 6, _c(Color(0.05, 0.05, 0.05), NOSE), null, Basis(Vector3.RIGHT, 0.35))
	for i in range(t0, k.count()):
		fur.append(0.0)
	# ---- the tail, curled tight and fat over the back
	t0 = k.count()
	_tail(k)
	for i in range(t0, k.count()):
		fur.append(0.034)
	for i in k.count():
		k.v[i] = _squash(k.v[i])
	# rest-pose position for the coat shader, and the coat's length
	k.uv2.resize(k.count())
	for i in k.count():
		var p := k.v[i]
		k.uv[i] = Vector2(p.z, p.y)
		k.uv2[i] = Vector2(p.x, fur[i] if i < fur.size() else 0.0)
	return k.commit(material())

## How long the coat is on the body, neck and head: a thick ruff round the neck and a
## bib in front, a full coat on the back, short on the head and shorter on the muzzle.
static func _torso_fur(p: Vector3) -> float:
	var f := 0.022 + 0.006 * smoothstep(0.4, 0.5, p.y)
	f += 0.011 * smoothstep(-0.12, -0.27, p.z)                                        # the ruff
	f += 0.01 * smoothstep(-0.2, -0.26, p.z) * smoothstep(0.42, 0.3, p.y)              # the bib
	f -= 0.006 * smoothstep(0.32, 0.26, p.y)                                          # belly
	var head := smoothstep(-0.29, -0.38, p.z)
	f = lerpf(f, 0.006, head)
	f = lerpf(f, 0.0035, smoothstep(-0.42, -0.45, p.z))
	return f

static func _leg(k: MeshKit, x: float, stations: Array, body_y: float, top := GREY) -> void:
	var rings := []
	var cols := []
	var bw := []
	for s in stations:
		var lx: float = s[5] if s.size() > 5 else x
		rings.append(MooseModel._leg_ring(Vector3(lx, s[0], s[1]), s[2], s[3], 10))
		var y: float = s[0]
		# silver-cream below, running up into the grey of the body's lower flank
		cols.append(_c(PALE.lerp(top, smoothstep(body_y, body_y + 0.1, y)), FUR))
		bw.append(s[4])
	k.loft(rings, cols, false, true, bw)

## A compact oval foot with its two middle toes showing in front.
static func _paw(k: MeshKit, at: Vector3, bone: int) -> void:
	k.set_bone(bone)
	var c := _c(PALE, FUR)
	var under := _c(PALE.darkened(0.12), FUR)
	k.sphere(at + Vector3(0, 0.02, -0.01), Vector3(0.033, 0.021, 0.043), 10, 5, c, under)
	for t in [-1.0, 1.0]:
		k.sphere(at + Vector3(t * 0.014, 0.014, -0.045), Vector3(0.013, 0.013, 0.015), 6, 3, c, under)

## A pricked ear: widest at the root, the hollow facing `hollow`; grey with dark edges
## behind, paler inside.
static func _ear(k: MeshKit, base: Vector3, along: Vector3, hollow: Vector3, length: float, width: float, cup: float, thick: float) -> void:
	var across := along.cross(hollow).normalized()
	var nu := 5
	var nv := 6
	var grid := []
	for iu in nu + 1:
		var u := float(iu) / nu
		var hw := width * pow(1.0 - u, 0.8) + 0.002
		for iv in nv + 1:
			var v := float(iv) / nv * 2.0 - 1.0
			grid.append([base + along * (length * u) + across * (v * hw) - hollow * (cup * (1.0 - v * v) * (1.0 - u)), u, absf(v)])
	for face_i in 2:
		var sgn := 1.0 if face_i == 0 else -1.0
		var first := k.count()
		var t0 := k.idx.size()
		for g in grid:
			var edge := smoothstep(0.8, 1.0, float(g[2])) + smoothstep(0.82, 1.0, float(g[1]))
			var c: Color
			if face_i == 0:
				c = PALE.lerp(GREY, 0.3).lerp(MASK, clampf(edge, 0.0, 1.0) * 0.75)
			else:
				c = GREY.lerp(SADDLE, 0.45).lerp(MASK, clampf(edge, 0.0, 1.0) * 0.9)
			# (the two faces meet at the rim: a closed ear, no loose edge to catch the eye)
			var swell := (1.0 - 0.7 * float(g[1])) * (1.0 - pow(float(g[2]), 2.0)) * (1.0 - pow(float(g[1]), 3.0))
			k.vert(g[0] + hollow * (thick * 0.5 * sgn * swell), hollow * sgn, _c(c, FUR))
		for iu in nu:
			for iv in nv:
				var a := first + iu * (nv + 1) + iv
				if face_i == 0:
					k.quad(a, a + 1, a + nv + 2, a + nv + 1)
				else:
					k.quad(a, a + nv + 1, a + nv + 2, a + 1)
		k.smooth_normals(first, t0)
		for i in range(first, k.count()):
			if k.n[i].dot(hollow * sgn) < 0.0:
				k.n[i] = -k.n[i]

## The tail: up from the rump, over and forward, lying in a tight fat ring on the back.
## A bushy tube along a curve, dark grey on top with black tips, cream underneath.
static func _tail(k: MeshKit) -> void:
	var pts := [Vector3(0, 0.495, 0.228), Vector3(0, 0.54, 0.243), Vector3(0, 0.572, 0.222), Vector3(0, 0.58, 0.19),
		Vector3(0.006, 0.571, 0.158), Vector3(0.014, 0.552, 0.14), Vector3(0.022, 0.535, 0.138), Vector3(0.027, 0.527, 0.15), Vector3(0.029, 0.528, 0.165)]
	var radii := [0.052, 0.058, 0.058, 0.055, 0.05, 0.044, 0.036, 0.026, 0.012]
	var rings := []
	var cols := []
	var bw := []
	var u := Vector3.RIGHT
	for i in pts.size():
		var p: Vector3 = pts[i]
		var t: Vector3 = ((pts[mini(i + 1, pts.size() - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)).normalized()
		# carry the frame along the curve so the rings don't twist
		u = (u - t * u.dot(t)).normalized()
		var w := t.cross(u).normalized()
		var r: float = radii[i]
		var ring := MeshKit.ring_uw(p, u, w, r * 1.12, r, 10)
		rings.append(ring)
		var rc := []
		for q in ring:
			var o: Vector3 = (q - p).normalized()
			var c := GREY.lerp(SADDLE, 0.35).lerp(PALE.lerp(GREY, 0.2), smoothstep(0.1, -0.6, o.y))
			c = c.lerp(MASK, smoothstep(0.65, 1.0, float(i) / (pts.size() - 1)) * smoothstep(-0.3, 0.4, o.y))
			rc.append(_c(c, FUR))
		cols.append(rc)
		bw.append([B.HIPS, 1.0] if i == 0 else [B.TAIL, 1.0])
	k.loft(rings, cols, true, true, bw)
