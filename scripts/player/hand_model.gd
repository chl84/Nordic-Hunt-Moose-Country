class_name HandModel
extends Node3D
## A gloved hand and the sleeve behind it: one skin over a small skeleton, so the fingers
## really close round a grip, a bolt knob or a cartridge. The left hand is the mirror image
## of the right. Hand space (right hand, palm down): the wrist at the origin, the fingers
## along -Z, the thumb on -X, the back of the hand +Y.

## Joint where the finger leaves the palm, bone lengths, radii at the joints (mm)
const FINGERS := [
	{"at": Vector3(-27, 3, -92), "len": [44, 26, 20], "rad": [10.2, 9.3, 8.5, 7.3]},       # index
	{"at": Vector3(-8, 5.5, -96), "len": [49, 30, 21], "rad": [10.5, 9.5, 8.6, 7.4]},      # middle
	{"at": Vector3(11, 4, -91), "len": [45, 28, 20], "rad": [9.9, 9.0, 8.1, 7.0]},         # ring
	{"at": Vector3(28.5, 0, -82), "len": [36, 21, 18], "rad": [9.0, 8.0, 7.2, 6.2]},       # little
]
const THUMB := {"at": Vector3(-19, -8, -22), "len": [46, 32, 24], "rad": [13.0, 11.0, 10.0, 8.2]}
## The thumb stands across the palm: the way its first bone points, and its back
const THUMB_DIR := Vector3(-0.60, -0.28, -0.75)
const THUMB_BACK := Vector3(-0.62, 0.68, 0.10)

## The palm: capsules [from, to, radius, radius] (mm)
const PALM := [
	[Vector3(-14, 0, -8), Vector3(-27, 2, -90), 13.0, 10.6],
	[Vector3(-5, 1, -8), Vector3(-8, 4, -94), 14.0, 11.0],
	[Vector3(5, 1, -8), Vector3(11, 3, -89), 14.0, 10.6],
	[Vector3(13, 0, -8), Vector3(28, -1, -80), 13.0, 10.0],
	[Vector3(-13, -9, -18), Vector3(-26, -12, -46), 14.5, 12.0],          # ball of the thumb
	[Vector3(17, -8, -16), Vector3(26, -8, -62), 13.5, 11.0],             # heel of the hand
	[Vector3(-9, 0, 22), Vector3(-10, 0, -8), 18.0, 17.5],                # wrist
	[Vector3(9, 0, 22), Vector3(10, 0, -8), 18.0, 17.5],
]

## How the hand is modelled: loosely open. Fingers [spread, knuckle, middle, end joint],
## thumb [spread, bend, twist, middle, end joint], in degrees.
const REST := {"thumb": [0.0, 0.0, 0.0, 10.0, 8.0], "index": [9.0, 18.0, 16.0, 8.0], "middle": [1.0, 18.0, 16.0, 8.0],
	"ring": [-7.0, 18.0, 16.0, 8.0], "little": [-15.0, 18.0, 16.0, 8.0]}
const NAMES := ["index", "middle", "ring", "little"]

const CLOTH := Color(0.205, 0.215, 0.180)        # the back of the glove: grey-green softshell
const LEATHER := Color(0.315, 0.255, 0.190)      # palm, fingertips and knuckle guard
const JACKET := Color(0.285, 0.280, 0.185)

## How the hands close round things
const POSES := {
	# round the pistol grip, the trigger finger straight along the guard; then on the trigger, and squeezing
	"grip": {"thumb": [-6.0, 46.0, 14.0, 34.0, 34.0], "index": [3.0, -15.0, 9.0, 5.0], "middle": [3.0, 62.0, 82.0, 46.0], "ring": [-1.0, 66.0, 84.0, 48.0], "little": [-6.0, 70.0, 82.0, 48.0]},
	"trigger": {"thumb": [-6.0, 46.0, 14.0, 34.0, 34.0], "index": [-9.0, -7.0, 44.0, 26.0], "middle": [3.0, 62.0, 82.0, 46.0], "ring": [-1.0, 66.0, 84.0, 48.0], "little": [-6.0, 70.0, 82.0, 48.0]},
	"squeeze": {"thumb": [-6.0, 46.0, 14.0, 34.0, 34.0], "index": [-9.0, -6.0, 53.0, 34.0], "middle": [3.0, 62.0, 82.0, 46.0], "ring": [-1.0, 66.0, 84.0, 48.0], "little": [-6.0, 70.0, 82.0, 48.0]},
	# through the loop of the lever, the thumb over the wrist of the stock
	"loop": {"thumb": [-6.0, 42.0, 14.0, 32.0, 32.0], "index": [6.0, -8.0, 16.0, 8.0], "middle": [2.0, 52.0, 74.0, 44.0], "ring": [-3.0, 54.0, 76.0, 46.0], "little": [-8.0, 56.0, 74.0, 46.0]},
	"loop_trigger": {"thumb": [-6.0, 42.0, 14.0, 32.0, 32.0], "index": [2.0, 8.0, 44.0, 26.0], "middle": [2.0, 52.0, 74.0, 44.0], "ring": [-3.0, 54.0, 76.0, 46.0], "little": [-8.0, 56.0, 74.0, 46.0]},
	"loop_squeeze": {"thumb": [-6.0, 42.0, 14.0, 32.0, 32.0], "index": [2.0, 9.0, 54.0, 34.0], "middle": [2.0, 52.0, 74.0, 44.0], "ring": [-3.0, 54.0, 76.0, 46.0], "little": [-8.0, 56.0, 74.0, 46.0]},
	# the thumb on the top lever of the double
	"thumb": {"thumb": [10.0, 18.0, 6.0, 14.0, 10.0], "index": [4.0, 10.0, 30.0, 14.0], "middle": [3.0, 58.0, 78.0, 44.0], "ring": [-1.0, 62.0, 80.0, 46.0], "little": [-6.0, 66.0, 78.0, 46.0]},
	# a cartridge pushed home with the thumb
	"push": {"thumb": [4.0, 22.0, 0.0, 10.0, 6.0], "index": [5.0, 52.0, 56.0, 30.0], "middle": [1.0, 58.0, 60.0, 34.0], "ring": [-4.0, 64.0, 66.0, 38.0], "little": [-9.0, 66.0, 66.0, 38.0]},
	# under the forend: it lies across the fingers, their ends up the far side, the thumb along the near one
	"forend": {"thumb": [-22.0, 20.0, 0.0, 14.0, 14.0], "index": [4.0, 20.0, 84.0, 66.0], "middle": [1.0, 22.0, 86.0, 66.0], "ring": [-3.0, 24.0, 86.0, 66.0], "little": [-7.0, 26.0, 82.0, 62.0]},
	# the bolt knob between the thumb and the first two fingers
	"knob": {"thumb": [6.0, 30.0, 6.0, 18.0, 16.0], "index": [5.0, 40.0, 50.0, 26.0], "middle": [1.0, 48.0, 54.0, 28.0], "ring": [-4.0, 58.0, 62.0, 34.0], "little": [-9.0, 62.0, 62.0, 34.0]},
	# a magazine held by its sides
	"mag": {"thumb": [2.0, 34.0, 0.0, 18.0, 14.0], "index": [5.0, 36.0, 34.0, 18.0], "middle": [1.0, 40.0, 38.0, 20.0], "ring": [-4.0, 44.0, 42.0, 22.0], "little": [-9.0, 48.0, 46.0, 24.0]},
	# a cartridge pinched between thumb and fingertips
	"pinch": {"thumb": [2.0, 40.0, 0.0, 24.0, 20.0], "index": [4.0, 46.0, 40.0, 22.0], "middle": [0.0, 50.0, 44.0, 24.0], "ring": [-5.0, 58.0, 60.0, 34.0], "little": [-10.0, 62.0, 64.0, 36.0]},
}

static var _hand_mesh: ArrayMesh
static var _sleeve_mesh: ArrayMesh

var skel: Skeleton3D
var arm: Node3D                      ## the forearm, turned towards the elbow every frame
var mirrored := false

static func clear_cache() -> void:
	_hand_mesh = null
	_sleeve_mesh = null

# --------------------------------------------------------------- skeleton
## Transforms of the three bones of a digit (0 thumb, 1..4 fingers) and its tip, in metres.
static func _digit(d: int, a: Array) -> Array:
	var spec: Dictionary = THUMB if d == 0 else FINGERS[d - 1]
	var l: Array = spec["len"]
	var base: Basis
	var b1: float
	var b2: float
	if d == 0:
		var z := -THUMB_DIR.normalized()
		var x := THUMB_BACK.cross(z).normalized()
		base = Basis(x, z.cross(x), z) * Basis(Vector3.UP, deg_to_rad(a[0])) * Basis(Vector3.RIGHT, -deg_to_rad(a[1])) * Basis(Vector3.BACK, deg_to_rad(a[2]))
		b1 = a[3]
		b2 = a[4]
	else:
		base = Basis(Vector3.UP, deg_to_rad(a[0])) * Basis(Vector3.RIGHT, -deg_to_rad(a[1]))
		b1 = a[2]
		b2 = a[3]
	var t0 := Transform3D(base, (spec["at"] as Vector3) * 0.001)
	var t1 := t0 * Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(b1)), Vector3(0, 0, -l[0] * 0.001))
	var t2 := t1 * Transform3D(Basis(Vector3.RIGHT, -deg_to_rad(b2)), Vector3(0, 0, -l[1] * 0.001))
	return [t0, t1, t2, t2 * Vector3(0, 0, -l[2] * 0.001)]

static func _angles(pose: Dictionary, d: int) -> Array:
	return pose["thumb"] if d == 0 else pose[NAMES[d - 1]]

static func _make_skeleton() -> Skeleton3D:
	var sk := Skeleton3D.new()
	sk.add_bone("palm")
	for d in 5:
		var c := _digit(d, _angles(REST, d))
		for j in 3:
			var b := sk.get_bone_count()
			sk.add_bone("%d_%d" % [d, j])
			sk.set_bone_parent(b, 0 if j == 0 else b - 1)
			sk.set_bone_rest(b, c[j] if j == 0 else (c[j - 1] as Transform3D).affine_inverse() * (c[j] as Transform3D))
	sk.reset_bone_poses()
	return sk

func _init(p_mirrored := false) -> void:
	mirrored = p_mirrored
	var side := Node3D.new()
	side.scale = Vector3(-1, 1, 1) if mirrored else Vector3.ONE
	add_child(side)
	skel = _make_skeleton()
	side.add_child(skel)
	var mi := MeshInstance3D.new()
	mi.mesh = hand_mesh()
	mi.skin = skel.create_skin_from_rest_transforms()
	skel.add_child(mi)
	mi.skeleton = NodePath("..")
	arm = Node3D.new()
	side.add_child(arm)
	var sl := MeshInstance3D.new()
	sl.mesh = sleeve_mesh()
	arm.add_child(sl)
	for m in [mi, sl]:
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		m.extra_cull_margin = 4.0

## Bend the fingers: a blend of poses, [[pose, weight], ...] (weights adding up to 1).
func pose(blend: Array) -> void:
	for d in 5:
		var a := []
		for e in blend:
			var src := _angles(e[0], d)
			if a.is_empty():
				a.resize(src.size())
				a.fill(0.0)
			for i in src.size():
				a[i] += float(src[i]) * float(e[1])
		var c := _digit(d, a)
		var b := 1 + d * 3
		skel.set_bone_pose(b, c[0])
		skel.set_bone_pose(b + 1, (c[0] as Transform3D).affine_inverse() * (c[1] as Transform3D))
		skel.set_bone_pose(b + 2, (c[1] as Transform3D).affine_inverse() * (c[2] as Transform3D))

## Turn the forearm towards the elbow (a point in this node's parent's space).
func reach(elbow: Vector3) -> void:
	var to := transform.affine_inverse() * elbow
	if mirrored:
		to.x = -to.x
	var z := to.normalized()
	var x := Vector3.UP.cross(z).normalized()
	arm.transform = Transform3D(Basis(x, z.cross(x), z), Vector3(0, 0, 0.004))

## A knuckle (0 index .. 3 little) in hand space, in metres.
static func knuckle(i: int) -> Vector3:
	return (FINGERS[i]["at"] as Vector3) * 0.001

## The hand turned so that its fingers point along `fingers` and its back faces `back`.
static func facing(fingers: Vector3, back: Vector3) -> Basis:
	var z := -fingers.normalized()
	var x := back.cross(z).normalized()
	return Basis(x, z.cross(x), z)

# ------------------------------------------------------------------- skin
static func hand_mesh() -> ArrayMesh:
	if _hand_mesh == null:
		_hand_mesh = _build_hand()
	return _hand_mesh

static func sleeve_mesh() -> ArrayMesh:
	if _sleeve_mesh == null:
		_sleeve_mesh = _build_sleeve()
	return _sleeve_mesh

## The hand is grown from a distance field - capsules for the bones and the palm, melted
## together - and skinned along the grid (surface nets).
static func _build_hand() -> ArrayMesh:
	const H := 0.0037                       # grid spacing (m)
	const LO := Vector3(-0.088, -0.066, -0.196)
	const NX := 40
	const NY := 28
	const NZ := 67
	var caps := []                          # [a, b, ra, rb, digit (-1 palm), bone]
	for e in PALM:
		caps.append([(e[0] as Vector3) * 0.001, (e[1] as Vector3) * 0.001, e[2] * 0.001 + 0.0008, e[3] * 0.001 + 0.0008, -1, 0])
	for d in 5:
		var c := _digit(d, _angles(REST, d))
		var rad: Array = THUMB["rad"] if d == 0 else FINGERS[d - 1]["rad"]
		for j in 3:
			var a: Vector3 = (c[j] as Transform3D).origin
			var b: Vector3 = (c[j + 1] as Transform3D).origin if j < 2 else c[3]
			caps.append([a, b, rad[j] * 0.001 + 0.0006, rad[j + 1] * 0.001 + 0.0006, d, 1 + d * 3 + j])
	var palm_f := PackedFloat32Array()
	palm_f.resize(NX * NY * NZ)
	palm_f.fill(0.05)
	var total := PackedFloat32Array()
	var field := PackedFloat32Array()
	for group in range(-1, 5):
		var melt := 0.009 if group == -1 else 0.0035
		if group == 0:
			total = palm_f.duplicate()
		if group >= 0:
			field = PackedFloat32Array()
			field.resize(NX * NY * NZ)
			field.fill(0.05)
		var lo_all := Vector3i(NX, NY, NZ)
		var hi_all := Vector3i.ZERO
		for cp in caps:
			if cp[4] != group:
				continue
			var a: Vector3 = cp[0]
			var ab: Vector3 = (cp[1] as Vector3) - a
			var ra: float = cp[2]
			var rb: float = cp[3]
			var inv := 1.0 / ab.length_squared()
			var reach_m := maxf(ra, rb) + 0.013
			var lo := ((a.min(cp[1]) - Vector3.ONE * reach_m - LO) / H).floor()
			var hi := ((a.max(cp[1]) + Vector3.ONE * reach_m - LO) / H).ceil()
			var x0 := clampi(int(lo.x), 0, NX - 1)
			var x1 := clampi(int(hi.x), 0, NX - 1)
			var y0 := clampi(int(lo.y), 0, NY - 1)
			var y1 := clampi(int(hi.y), 0, NY - 1)
			var z0 := clampi(int(lo.z), 0, NZ - 1)
			var z1 := clampi(int(hi.z), 0, NZ - 1)
			lo_all = Vector3i(mini(lo_all.x, x0), mini(lo_all.y, y0), mini(lo_all.z, z0))
			hi_all = Vector3i(maxi(hi_all.x, x1), maxi(hi_all.y, y1), maxi(hi_all.z, z1))
			var f := palm_f if group == -1 else field
			for z in range(z0, z1 + 1):
				for y in range(y0, y1 + 1):
					var i := (z * NY + y) * NX + x0
					var pa := LO + Vector3(x0, y, z) * H - a
					for x in range(x0, x1 + 1):
						var h := clampf(pa.dot(ab) * inv, 0.0, 1.0)
						var dist := (pa - ab * h).length() - (ra + (rb - ra) * h)
						var o := f[i]
						var k := maxf(melt - absf(o - dist), 0.0) / melt
						f[i] = minf(o, dist) - k * k * melt * 0.25
						i += 1
						pa.x += H
			if group == -1:
				palm_f = f
			else:
				field = f
		if group >= 0:                      # melt the finger into the palm, but not into its neighbour
			for z in range(lo_all.z, hi_all.z + 1):
				for y in range(lo_all.y, hi_all.y + 1):
					for x in range(lo_all.x, hi_all.x + 1):
						var i := (z * NY + y) * NX + x
						var p := palm_f[i]
						var q := field[i]
						var k := maxf(0.009 - absf(p - q), 0.0) / 0.009
						var one := minf(p, q) - k * k * 0.009 * 0.25
						var t := total[i]
						k = maxf(0.0015 - absf(t - one), 0.0) / 0.0015
						total[i] = minf(t, one) - k * k * 0.0015 * 0.25
	# surface nets: a vertex in every cell the skin passes through
	var g := GunKit.new()
	g.skinned = true
	g.kind = WeaponModels.K.GLOVE
	var cell := PackedInt32Array()
	cell.resize(NX * NY * NZ)
	cell.fill(-1)
	var sx := 1
	var sy := NX
	var sz := NX * NY
	var off := [0, sx, sy, sx + sy, sz, sx + sz, sy + sz, sx + sy + sz]
	var edges := [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]
	var corner := [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(0, 1, 1), Vector3(1, 1, 1)]
	for z in NZ - 1:
		for y in NY - 1:
			for x in NX - 1:
				var i := (z * NY + y) * NX + x
				if total[i] > 0.007:
					continue
				var inside := 0
				for c in 8:
					if total[i + off[c]] < 0.0:
						inside += 1
				if inside == 0 or inside == 8:
					continue
				var sum := Vector3.ZERO
				var n := 0
				for e in edges:
					var va := total[i + off[e[0]]]
					var vb := total[i + off[e[1]]]
					if (va < 0.0) != (vb < 0.0):
						sum += (corner[e[0]] as Vector3).lerp(corner[e[1]], va / (va - vb))
						n += 1
				var q := Vector3(x, y, z) + sum / n
				var nn := _slope(total, q, NX, NY, NZ)
				q -= nn * clampf(_field_at(total, q, NX, NY, NZ) / H, -0.5, 0.5)      # onto the skin itself
				var p := LO + q * H
				var part := _weigh(g, caps, p)
				# leather where the hand grips: palm, the inside and tips of the fingers, and a
				# guard over the knuckles; cloth on the back. UV2.y marks how near the seam is.
				var inside_k := -nn.y - 0.12
				if part.x > 0.5:
					inside_k = maxf(inside_k, part.y - 2.35)
				var guard := 0.0085 - Vector2((p.z + 0.083 - absf(p.x + 0.002) * 0.22) * 0.75, maxf(absf(p.x - 0.001) - 0.030, 0.0)).length()
				if nn.y > 0.1:
					inside_k = maxf(inside_k, guard * 60.0)
				cell[i] = g.vert(p, nn, LEATHER if inside_k > 0.0 else CLOTH, Vector2(p.x, p.y))
				g.uv2[g.uv2.size() - 1] = Vector2(p.z, inside_k)
	for z in range(1, NZ - 1):
		for y in range(1, NY - 1):
			for x in range(1, NX - 1):
				var i := (z * NY + y) * NX + x
				if cell[i] < 0:
					continue
				var v0 := total[i] < 0.0
				if v0 != (total[i + sx] < 0.0):
					_net(g, cell[i], cell[i - sy], cell[i - sy - sz], cell[i - sz], v0)
				if v0 != (total[i + sy] < 0.0):
					_net(g, cell[i], cell[i - sz], cell[i - sz - sx], cell[i - sx], v0)
				if v0 != (total[i + sz] < 0.0):
					_net(g, cell[i], cell[i - sx], cell[i - sx - sy], cell[i - sy], v0)
	return g.commit(WeaponModels.material())

static func _field_at(f: PackedFloat32Array, q: Vector3, nx: int, ny: int, nz: int) -> float:
	var x := clampi(int(q.x), 0, nx - 2)
	var y := clampi(int(q.y), 0, ny - 2)
	var z := clampi(int(q.z), 0, nz - 2)
	var u := q.x - x
	var v := q.y - y
	var w := q.z - z
	var i := (z * ny + y) * nx + x
	var k := nx * ny
	var a := lerpf(lerpf(f[i], f[i + 1], u), lerpf(f[i + nx], f[i + nx + 1], u), v)
	var b := lerpf(lerpf(f[i + k], f[i + k + 1], u), lerpf(f[i + k + nx], f[i + k + nx + 1], u), v)
	return lerpf(a, b, w)

static func _slope(f: PackedFloat32Array, q: Vector3, nx: int, ny: int, nz: int) -> Vector3:
	const E := 0.9
	return Vector3(_field_at(f, q + Vector3(E, 0, 0), nx, ny, nz) - _field_at(f, q - Vector3(E, 0, 0), nx, ny, nz),
		_field_at(f, q + Vector3(0, E, 0), nx, ny, nz) - _field_at(f, q - Vector3(0, E, 0), nx, ny, nz),
		_field_at(f, q + Vector3(0, 0, E), nx, ny, nz) - _field_at(f, q - Vector3(0, 0, E), nx, ny, nz)).normalized()

static func _net(g: GunKit, a: int, b: int, c: int, d: int, out: bool) -> void:
	if a < 0 or b < 0 or c < 0 or d < 0:
		return
	if out:
		g.quad(a, b, c, d)
	else:
		g.quad(a, d, c, b)

## Which bones move the skin at `p`: those of its own finger, and the palm. Returns
## (1 on a finger, 0 on the palm; how far out along the finger, in bones).
static func _weigh(g: GunKit, caps: Array, p: Vector3) -> Vector2:
	var near := PackedFloat32Array()
	near.resize(16)
	near.fill(99.0)
	var along := PackedFloat32Array()
	along.resize(16)
	for cp in caps:
		var a: Vector3 = cp[0]
		var ab: Vector3 = (cp[1] as Vector3) - a
		var h := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var q: float = (p - a - ab * h).length() / lerpf(cp[2], cp[3], h)
		var b: int = cp[5]
		if q < near[b]:
			near[b] = q
			along[b] = h
	var digit := 0
	for d in range(1, 5):
		if minf(near[1 + d * 3], minf(near[2 + d * 3], near[3 + d * 3])) < minf(near[1 + digit * 3], minf(near[2 + digit * 3], near[3 + digit * 3])):
			digit = d
	var ids := [0, 1 + digit * 3, 2 + digit * 3, 3 + digit * 3]
	var best := INF
	for b in ids:
		best = minf(best, near[b])
	var w := []
	for b in ids:
		w.append([pow(maxf(1.0 - (near[b] - best) / 0.42, 0.0), 2.0), b])
	w.sort_custom(func(a, b): return a[0] > b[0])
	g.set_bone(w[0][1], w[0][0], w[1][1], w[1][0], w[2][1], w[2][0])
	var top: int = w[0][1]
	if top == 0:
		return Vector2.ZERO
	return Vector2(1.0, float((top - 1) % 3) + along[top])

## The sleeve of the hunting jacket: a cuff with its strap, and folds pushed up the arm.
static func _build_sleeve() -> ArrayMesh:
	var g := GunKit.new()
	var m := 28
	var nz := FastNoiseLite.new()
	nz.seed = 41
	nz.frequency = 1.0
	var rings := []
	var cols := []
	# [distance up the arm, half width, half height, how much it folds]
	var st := [[0.020, 0.0250, 0.0220, 0.0], [0.008, 0.0330, 0.0290, 0.0], [0.007, 0.0366, 0.0326, 0.0], [0.011, 0.0382, 0.0342, 0.0], [0.038, 0.0386, 0.0346, 0.1], [0.043, 0.0366, 0.0328, 0.1],
		[0.052, 0.0385, 0.0350, 0.3], [0.066, 0.0405, 0.0370, 0.8], [0.082, 0.0392, 0.0360, 1.0], [0.098, 0.0425, 0.0392, 1.0], [0.116, 0.0412, 0.0385, 1.0], [0.136, 0.0448, 0.0420, 1.0],
		[0.160, 0.0438, 0.0418, 1.0], [0.186, 0.0474, 0.0455, 1.0], [0.216, 0.0468, 0.0455, 1.0], [0.250, 0.0505, 0.0492, 1.0], [0.300, 0.0520, 0.0510, 1.0], [0.380, 0.0545, 0.0535, 0.6], [0.460, 0.0560, 0.0550, 0.3]]
	for e in st:
		var ring := PackedVector3Array()
		var row := []
		for i in m:
			var a := TAU * i / m
			var fold := nz.get_noise_3d(cos(a) * 1.3, sin(a) * 1.3, float(e[0]) * 21.0 + sin(a * 2.0) * 0.5)
			var k := 1.0 + fold * 0.16 * float(e[3])
			ring.append(Vector3(cos(a) * float(e[1]) * k, sin(a) * float(e[2]) * k, e[0]))
			row.append(JACKET.darkened(clampf(-fold * 0.5 * float(e[3]), 0.0, 0.4)))
		rings.append(ring)
		cols.append(row)
	g.kind = WeaponModels.K.SLEEVE
	g.loft(rings, cols)
	for i in g.v.size():
		g.uv[i] = Vector2(g.v[i].x, g.v[i].y)
		g.uv2[i] = Vector2(g.v[i].z, 0.0)
	# the strap round the cuff with its button
	var n0 := g.v.size()
	g.kind = WeaponModels.K.SLEEVE
	g.block(Vector3(0.012, 0.0352, 0.026), Vector3(0.034, 0.0035, 0.018), 0.0012, JACKET.darkened(0.25), Basis(Vector3.BACK, -0.28))
	for i in range(n0, g.v.size()):
		g.uv[i] = Vector2(g.v[i].x, g.v[i].y)
		g.uv2[i] = Vector2(g.v[i].z, 0.0)
	return g.commit(WeaponModels.material())
