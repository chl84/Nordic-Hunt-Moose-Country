class_name WeaponModels
extends RefCounted
## The hunter's rifles, built to the measure of real ones. Model space: muzzle towards
## -Z, +Y up, the origin on the bore axis at the breech face. `f` below means metres
## forward of the origin; side views are (f, y).

## What a surface is (COLOR.a of the mesh, read by weapon.gdshader)
enum K { BLUED = 1, STEEL = 2, MATTE = 3, RUBBER = 4, WALNUT = 5, LAMINATE = 6, BRASS = 7, COPPER = 8,
	LENS = 9, BORE = 10, ENGRAVED = 11, KNURL = 12, GLOVE = 13, SLEEVE = 14, LEAD = 15, MARK = 16,
	CASE = 17, STAINLESS = 18, SATIN = 19 }

const VIEW_FOV := 54.0
const FWD := Vector3(0, 0, -1)

const BLUE := Color(0.30, 0.31, 0.34)          # (the shader has its own colour for blueing)
const BRIGHT := Color(0.76, 0.76, 0.75)
const INOX := Color(0.66, 0.66, 0.65)
const BLACK := Color(0.115, 0.115, 0.12)
const DEEP := Color(0.03, 0.03, 0.03)
const WALNUT := Color(0.405, 0.285, 0.198)

static var _mat: ShaderMaterial
static var _engraving: ImageTexture

static func clear_cache() -> void:
	_mat = null
	_engraving = null

static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://shaders/weapon.gdshader")
		_mat.set_shader_parameter("noise_tex", WorldUtil.noise_texture(256, 3117, [0.07, 0.05, 0.11]))
		_mat.set_shader_parameter("view_fov", VIEW_FOV)
		_mat.set_shader_parameter("engraving", _engraved())
	return _mat

## English scroll, as cut into the action of a best gun: tight spirals with small leaves
## over a stippled ground. RG: the slope of the cuts, A: the cuts themselves. Tiles.
static func _engraved() -> ImageTexture:
	if _engraving:
		return _engraving
	const N := 192
	var cut := PackedFloat32Array()
	cut.resize(N * N)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1905
	var dab := func(x: float, y: float, w: float, k: float) -> void:
		var ix := floori(x)
		var iy := floori(y)
		for dy in range(-1, 3):
			for dx in range(-1, 3):
				var d := Vector2(ix + dx + 0.5 - x, iy + dy + 0.5 - y).length()
				var a := clampf(w + 0.5 - d, 0.0, 1.0) * k
				if a > 0.0:
					var i := posmod(iy + dy, N) * N + posmod(ix + dx, N)
					cut[i] = maxf(cut[i], a)
	for i in N * 5:
		dab.call(rng.randf() * N, rng.randf() * N, 0.25, 0.4)
	for gy in 5:
		for gx in 5:
			var c := Vector2(gx + (0.5 if gy % 2 == 1 else 0.0), gy) * (N / 5.0) + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
			var turn := 1.0 if (gx + gy) % 2 == 0 else -1.0
			var a0 := rng.randf() * TAU
			var big := rng.randf_range(17.0, 20.5)
			for s in 120:
				var t := s / 120.0
				var a := a0 + turn * t * TAU * 1.7
				var r := big * pow(1.0 - t, 0.85) + 1.2
				var q := c + Vector2.from_angle(a) * r
				dab.call(q.x, q.y, 0.85 - 0.45 * t, 1.0)
				if s % 9 == 4 and t < 0.75:         # a leaf curling off the stem
					for l in 9:
						var u := l / 9.0
						var ql := c + Vector2.from_angle(a - turn * u * 0.42) * (r - u * (4.6 - 3.0 * t))
						dab.call(ql.x, ql.y, 0.75 * (1.0 - u * 0.7), 0.9)
	var px := PackedByteArray()
	px.resize(N * N * 4)
	for y in N:
		for x in N:
			var i := y * N + x
			var dx := cut[y * N + (x + 1) % N] - cut[y * N + (x + N - 1) % N]
			var dy := cut[((y + 1) % N) * N + x] - cut[((y + N - 1) % N) * N + x]
			px[i * 4] = int(clampf(0.5 + dx * 0.5, 0.0, 1.0) * 255.0)
			px[i * 4 + 1] = int(clampf(0.5 + dy * 0.5, 0.0, 1.0) * 255.0)
			px[i * 4 + 2] = 128
			px[i * 4 + 3] = int(cut[i] * 255.0)
	var img := Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, px)
	img.generate_mipmaps()
	_engraving = ImageTexture.create_from_image(img)
	return _engraving

static func P(f: float, y: float, x := 0.0) -> Vector3:
	return Vector3(x, y, -f)

## A side view given in millimetres: [f, y, f, y, ...].
static func side(mm: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, mm.size(), 2):
		out.append(Vector2(mm[i], mm[i + 1]) * 0.001)
	return out

static func _node(parent: Node3D, node_name: String, pos := Vector3.ZERO) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	parent.add_child(n)
	return n

static func _mesh(parent: Node3D, k: GunKit, node_name := "mesh") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = k.commit(material())
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.extra_cull_margin = 4.0
	parent.add_child(mi)
	return mi

## Builds a rifle: its nodes, where it sits in the view, and where the hands take hold.
static func build(id: String) -> Dictionary:
	var m: Dictionary
	match id:
		"finnskog4570":
			m = _finnskog()
		"storm93":
			m = _storm()
		"tordenskjold":
			m = _tordenskjold()
		"nordlys300":
			m = _nordlys()
		_:
			m = _varg()
	var parts := {}
	var rest := {}
	for n in (m["root"] as Node3D).find_children("*", "Node3D", true, false):
		if not n is MeshInstance3D:
			parts[String(n.name)] = n
			rest[String(n.name)] = n.transform
	m["parts"] = parts
	m["rest"] = rest
	return m

## Points in hand space that things are held at: a bolt knob, a cartridge between thumb and
## fingertips, the hollow of the palm
const KNOB := Vector3(-0.034, -0.040, -0.106)
const PINCH := Vector3(-0.028, -0.062, -0.106)
const PALM := Vector3(-0.002, -0.019, -0.062)

## A place for a hand: `at` is the point on `node` ("" the rifle itself) where the hand's
## point `hp` goes (a knuckle 0..3, or a point in hand space), the fingers along `fingers`,
## the back of the hand facing `back`. `follow`: how much the hand turns along with the part.
static func _hold(node: String, hp, at: Vector3, fingers: Vector3, back: Vector3, left := false, follow := 1.0) -> Dictionary:
	var p: Vector3 = HandModel.knuckle(hp) if typeof(hp) == TYPE_INT else hp
	if left:
		p.x = -p.x
	return {"node": node, "at": at, "hp": p, "basis": HandModel.facing(fingers, back), "follow": follow}

## Where a part of the rifle is now, seen from the rifle (`rest`: where it belongs).
static func part_xf(m: Dictionary, node: String, rest := false) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node3D = m["parts"].get(node)
	while n != null and n != m["root"]:
		xf = (m["rest"][String(n.name)] if rest else n.transform) * xf
		n = n.get_parent() as Node3D
	return xf

## The hand's transform for a hold, seen from the rifle.
static func hold_xf(m: Dictionary, h: Dictionary) -> Transform3D:
	var b: Basis = h["basis"]
	if h["node"] == "":
		return Transform3D(b, (h["at"] as Vector3) - b * (h["hp"] as Vector3))
	var now := part_xf(m, h["node"])
	var was := part_xf(m, h["node"], true)
	var turn := (now.basis * was.basis.inverse()).get_rotation_quaternion()
	b = Basis(Quaternion.IDENTITY.slerp(turn, h["follow"])) * was.basis.orthonormalized() * b
	return Transform3D(b, now * (h["at"] as Vector3) - b * (h["hp"] as Vector3))

# ------------------------------------------------------------- shared parts
## Smooth curve through a table of rows (first column rising or falling) at `x`.
static func _curve(t: Array, x: float) -> Array:
	var n := t.size()
	var i := 0
	var up: bool = t[n - 1][0] > t[0][0]
	while i < n - 2 and (x > t[i + 1][0] if up else x < t[i + 1][0]):
		i += 1
	var x0: float = t[i][0]
	var x1: float = t[i + 1][0]
	var h := x1 - x0
	var u := clampf((x - x0) / h, 0.0, 1.0)
	var out := [x]
	for c in range(1, t[i].size()):
		var y0: float = t[i][c]
		var y1: float = t[i + 1][c]
		var d := (y1 - y0) / h
		# slopes from the neighbours, held so the curve never overshoots a row
		var m0 := d
		var m1 := d
		if i > 0:
			var dp: float = (y0 - float(t[i - 1][c])) / (x0 - float(t[i - 1][0]))
			m0 = 0.0 if dp * d <= 0.0 else 2.0 * dp * d / (dp + d)
		if i < n - 2:
			var dn: float = (float(t[i + 2][c]) - y1) / (float(t[i + 2][0]) - x1)
			m1 = 0.0 if dn * d <= 0.0 else 2.0 * dn * d / (dn + d)
		var u2 := u * u
		var u3 := u2 * u
		out.append((2.0 * u3 - 3.0 * u2 + 1.0) * y0 + (u3 - 2.0 * u2 + u) * h * m0 + (3.0 * u2 - 2.0 * u3) * y1 + (u3 - u2) * h * m1)
	return out

## A stock from a table of cross-sections, all in millimetres, front to back:
## [f, top, bottom, half width, squareness above, below, height of the widest point,
## narrowing upwards, cheekpiece]. Both ends are rounded off and closed.
static func _stock(k: GunKit, t: Array, step: float, color: Color, panels: Array, front_round := 6.0, m := 32) -> void:
	var rings := []
	var f: float = t[0][0]
	var last: float = t[t.size() - 1][0]
	var ring := func(at: float, shrink: float) -> PackedVector3Array:
		var s := _curve(t, at)
		var out := GunKit.stock_ring(at * 0.001, s[1] * 0.001, s[2] * 0.001, s[3] * 0.001, s[4], s[5], s[6] * 0.001, s[7], s[8] * 0.001, m)
		if shrink < 1.0:
			var c := Vector3(0, (s[1] + s[2]) * 0.0005, -at * 0.001)
			for i in out.size():
				out[i] = c + (out[i] - c) * shrink
		return out
	if front_round > 0.0:
		for e in [0.0, 0.14, 0.36, 0.66]:
			rings.append(ring.call(f - front_round * float(e), 0.45 + 0.55 * sqrt(1.0 - pow(1.0 - float(e), 2.0))))
		f -= front_round
	while f > last + step * 0.5:
		rings.append(ring.call(f, 1.0))
		f -= step
	rings.append(ring.call(last, 1.0))
	var base := k.v.size()
	k.skin(rings, color)
	k.cap(rings[0], color, true)
	k.cap(rings[-1], color, false)
	if not panels.is_empty():
		k.checker(base, panels)

## Recoil pad: goes on where the stock table ends.
static func _pad(k: GunKit, row: Array, length: float, color: Color, spacer = null) -> void:
	var ring := func(at: float, s: float) -> PackedVector3Array:
		var r := GunKit.stock_ring(at * 0.001, row[1] * 0.001, row[2] * 0.001, row[3] * 0.001, row[4], row[5], row[6] * 0.001, row[7])
		var c := Vector3(0, (row[1] + row[2]) * 0.0005, -at * 0.001)
		for i in r.size():
			r[i] = c + (r[i] - c) * s
		return r
	var f: float = row[0]
	if spacer != null:
		k.use(K.MATTE)
		k.skin([ring.call(f + 0.2, 1.006), ring.call(f - 1.2, 1.006)], spacer)
		f -= 1.2
	k.use(K.RUBBER)
	var rings := [ring.call(f, 1.004), ring.call(f - length * 0.8, 1.0), ring.call(f - length * 0.95, 0.985), ring.call(f - length, 0.95)]
	k.skin(rings, color)
	k.cap(rings[-1], color, false)

static func _bore(k: GunKit, f: float, y: float, x: float, r: float) -> void:
	k.use(K.BORE)
	k.lathe(P(0, y, x), FWD, [[f, r], [f - 0.05, r], [f - 0.05, 0.0]], 12, DEEP)

## Trigger guard: a bent strap, thinning a little at the bow.
static func _guard(k: GunKit, path: PackedVector2Array, w: float, t: float, color: Color) -> void:
	var fine := PackedVector2Array()
	for i in path.size() - 1:
		for s in 3:
			fine.append(path[i].cubic_interpolate(path[i + 1], path[maxi(i - 1, 0)], path[mini(i + 2, path.size() - 1)], s / 3.0))
	fine.append(path[-1])
	k.strip(fine, w, t, 0.0007, color)

static func _trigger(k: GunKit, f: float, y: float, color: Color, x := 0.0) -> void:
	k.strip(PackedVector2Array([Vector2(f + 0.0005, y + 0.004), Vector2(f, y - 0.004), Vector2(f - 0.0016, y - 0.010), Vector2(f - 0.0012, y - 0.0155),
		Vector2(f + 0.0012, y - 0.0205), Vector2(f + 0.0034, y - 0.0235)]), 0.0068, [0.0052, 0.0046, 0.0038, 0.0034, 0.0032, 0.0026], 0.0009, color, x)

## A loaded round lying along -Z with its head at `at`. `c`: see WeaponDB.CALIBRES.
static func cartridge(k: GunKit, at: Vector3, c: Dictionary, bullet := true) -> void:
	var keep := k.kind
	var s := 0.001
	k.use(K.BRASS)
	var brass := Color(0.80, 0.665, 0.41)
	var prof := [[0.0, 0.0], [0.0, 0.0026], [0.0003, 0.0027], [0.0, 0.0028], [0.0, c["rim"] * s, 0.0004], [1.3 * s, c["rim"] * s, 0.0003]]
	if absf(float(c["rim"]) - float(c["head"])) < 0.6:          # rimless: the extractor groove
		prof.append_array([[2.1 * s, (c["head"] - 0.9) * s], [3.0 * s, (c["head"] - 0.9) * s], [4.0 * s, c["head"] * s]])
	else:
		prof.append([1.4 * s, c["head"] * s])
	prof.append_array([[c["shoulder_at"] * s, c["shoulder"] * s], [c["neck_at"] * s, c["neck"] * s], [c["case"] * s, c["neck"] * s]])
	if bullet:
		k.lathe(at, FWD, prof, 14, brass)
		var r: float = c["bullet"]
		var l0: float = c["case"]
		var l1: float = c["total"]
		k.use(K.COPPER)
		var jacket := Color(0.80, 0.50, 0.36)
		var nose := lerpf(l0, l1, 0.28)
		var tip: float = c["tip"]
		k.lathe(at, FWD, [[l0 * s, r * s], [nose * s, r * s], [lerpf(nose, l1, 0.4) * s, r * 0.86 * s], [lerpf(nose, l1, 0.74) * s, lerpf(r * 0.86, tip, 0.5) * s], [lerpf(nose, l1, 0.8) * s, lerpf(r * 0.8, tip, 0.6) * s]], 12, jacket)
		k.use(K.LEAD)
		k.lathe(at, FWD, [[lerpf(nose, l1, 0.8) * s, lerpf(r * 0.8, tip, 0.6) * s], [lerpf(nose, l1, 0.93) * s, lerpf(r * 0.8, tip, 0.88) * s], [l1 * s, tip * 0.7 * s], [l1 * s, 0.0]], 12, Color(0.34, 0.34, 0.36))
	else:
		prof.append_array([[c["case"] * s, (c["neck"] - 0.5) * s], [(c["case"] - 9.0) * s, (c["neck"] - 0.5) * s]])
		k.lathe(at, FWD, prof, 12, brass)
	k.kind = keep

# ------------------------------------------------------------------- scopes
## A riflescope with its axis at height `sy`. `o` (mm): rear, front (the ends), tube,
## eye, bell (radii), saddle (f of the turrets), turret height, side (a focus knob).
static func _scope(k: GunKit, sy: float, o: Dictionary) -> void:
	var s := 0.001
	var at := Vector3(0, sy, 0)
	var r0: float = o["rear"]
	var r1: float = o["front"]
	var tube: float = o["tube"]
	var eye: float = o["eye"]
	var bell: float = o["bell"]
	var blk := BLACK
	k.use(K.MATTE)
	# eyepiece: rubber-edged rim, the body tapering to the fine-focus joint
	k.lathe(at, FWD, [[(r0 + 7) * s, (eye - 3.4) * s], [(r0 + 0.6) * s, (eye - 2.6) * s, 0.0006], [r0 * s, (eye - 0.8) * s, 0.0006], [(r0 + 2.5) * s, eye * s, 0.0008],
		[(r0 + 30) * s, eye * s, 0.0012], [(r0 + 46) * s, (eye - 2.8) * s, 0.0008], [(r0 + 48) * s, (eye - 2.8) * s], [(r0 + 48) * s, (eye - 3.6) * s], [(r0 + 49.5) * s, (eye - 3.6) * s]], 30, blk)
	# magnification ring: ribbed, with a fin to turn it by
	k.use(K.KNURL)
	k.turns = 44
	k.lathe(at, FWD, [[(r0 + 49.5) * s, (eye - 1.2) * s], [(r0 + 63) * s, (eye - 1.2) * s]], 28, blk.lightened(0.02))
	k.turns = 1
	k.use(K.MATTE)
	k.lathe(at, FWD, [[(r0 + 49.5) * s, (eye - 3.6) * s], [(r0 + 49.5) * s, (eye - 1.2) * s, 0.0005], [(r0 + 50.6) * s, (eye - 1.2) * s]], 30, blk)
	k.lathe(at, FWD, [[(r0 + 62) * s, (eye - 1.2) * s], [(r0 + 63) * s, (eye - 1.2) * s, 0.0005], [(r0 + 63) * s, tube * s]], 30, blk)
	k.block(at + P((r0 + 56) * s, (eye + 0.6) * s), Vector3(0.0042, 0.006, 0.0115), 0.0013, blk.lightened(0.03))
	k.use(K.MARK)
	k.block(at + P((r0 + 65.5) * s, (tube + 0.05) * s), Vector3(0.0012, 0.0006, 0.0036), 0.0002, Color(0.86, 0.86, 0.84))
	# main tube, objective bell
	k.use(K.MATTE)
	var b0 := r1 - float(o.get("bell_len", 70))
	k.lathe(at, FWD, [[(r0 + 63) * s, tube * s], [b0 * s, tube * s, 0.001], [(b0 + 27) * s, (bell - 1.0) * s, 0.004], [(b0 + 33) * s, bell * s, 0.002], [(r1 - 6) * s, bell * s, 0.0006],
		[(r1 - 5) * s, (bell - 0.6) * s], [(r1 - 4) * s, (bell - 0.6) * s], [(r1 - 3) * s, bell * s, 0.0005], [r1 * s, bell * s, 0.0008], [r1 * s, (bell - 2.4) * s, 0.0005], [(r1 - 8) * s, (bell - 2.8) * s]], 28, blk)
	# glass, black inside
	k.use(K.LENS)
	k.lathe(at, FWD, [[(r0 + 4.4) * s, 0.0], [(r0 + 5.0) * s, (eye - 8) * s], [(r0 + 6.6) * s, (eye - 3.2) * s]], 28, DEEP)
	k.lathe(at, FWD, [[(r1 - 7.5) * s, (bell - 2.7) * s], [(r1 - 6.0) * s, (bell - 10) * s], [(r1 - 5.4) * s, 0.0]], 28, DEEP)
	# turrets on their saddle: screw caps with ribbed edges
	var sf: float = float(o["saddle"]) * s
	var th: float = float(o["turret"]) * s
	var tr: float = float(o.get("turret_r", 12.0)) * s
	k.use(K.MATTE)
	k.lathe(at + P(sf - 0.0165, 0), FWD, [[0.0, tube * s], [0.003, (tube + 1.6) * s, 0.001], [0.030, (tube + 1.6) * s, 0.001], [0.033, tube * s]], 32, blk)
	var caps := [Vector3.UP, Vector3.RIGHT]
	if o.has("side"):
		caps.append(Vector3.LEFT)
	for d in caps:
		var c := at + P(sf, 0)
		var h: float = th if d != Vector3.LEFT else float(o["side"]) * s
		k.use(K.MATTE)
		k.lathe(c, d, [[(tube - 2) * s, tr * 0.92], [(tube + 2.4) * s, tr * 0.92, 0.0004], [(tube + 2.4) * s, tr * 0.8], [(tube + 3.4) * s, tr * 0.8], [(tube + 3.4) * s, tr, 0.0006], [(tube + 5) * s, tr]], 24, blk)
		k.use(K.KNURL)
		k.turns = 36
		k.lathe(c, d, [[(tube + 5) * s, tr], [(tube - 3) * s + h, tr]], 24, blk.lightened(0.02))
		k.turns = 1
		k.use(K.MATTE)
		k.lathe(c, d, [[(tube - 3) * s + h, tr], [tube * s + h, tr, 0.0014], [tube * s + h, tr * 0.5, 0.0003], [(tube - 0.5) * s + h, tr * 0.46], [(tube - 0.5) * s + h, 0.0]], 24, blk.lightened(0.015))

## One mount: a split ring round the tube with its screws, on a foot that reaches down to `top`.
static func _ring_mount(k: GunKit, f: float, sy: float, tube: float, top: float, foot_w: float, color: Color, p_kind: int) -> void:
	k.use(p_kind)
	var w := 0.0068
	k.lathe(P(f, sy), FWD, [[-w, tube], [-w, tube + 0.0040, 0.0008], [w, tube + 0.0040, 0.0008], [w, tube]], 32, color)
	for sx in [-1.0, 1.0]:
		k.block(P(f, sy, sx * (tube + 0.0052)), Vector3(0.0066, 0.0105, w * 1.9), 0.0009, color)
		k.use(K.BORE)
		k.block(P(f, sy - 0.0002, sx * (tube + 0.0053)), Vector3(0.0068, 0.0007, w * 1.92), 0.0001, DEEP)
		k.use(K.STEEL)
		for e in [-1.0, 1.0]:
			k.pin(P(f + e * w * 0.45, sy + 0.0045, sx * (tube + 0.0054)), P(f + e * w * 0.45, sy + 0.0062, sx * (tube + 0.0054)), 0.0019, 10, BLUE, 0.0004)
		k.use(p_kind)
	var y0 := top - 0.001
	var y1 := sy - tube + 0.003
	k.block(P(f, (y0 + y1) * 0.5), Vector3(foot_w * 0.72, y1 - y0, w * 2.0), 0.0009, color)
	k.block(P(f, top + 0.0022), Vector3(foot_w + 0.007, 0.0065, w * 2.3), 0.0011, color)
	k.use(K.STEEL)
	k.pin(P(f, top + 0.0022, foot_w * 0.5 + 0.003), P(f, top + 0.0022, foot_w * 0.5 + 0.0064), 0.0036, 12, BLUE, 0.0006)
	k.use(p_kind)

static func _root(node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	return n

# --------------------------------------------------------------------- Varg
## Bolt-action sporter: turned and blued barrel, oiled walnut, a 3-6x42 in steel rings.
static func _varg() -> Dictionary:
	var root := _root("Varg")
	var k := GunKit.new()
	var sy := 0.0415
	# barrel: a light sporting contour, crowned
	k.use(K.BLUED)
	k.lathe(Vector3.ZERO, FWD, [[0.020, 0.0], [0.020, 0.0148, 0.0008], [0.052, 0.0146], [0.085, 0.0127], [0.14, 0.0107], [0.25, 0.0095], [0.5665, 0.0080, 0.0014], [0.5680, 0.0058, 0.0006], [0.5668, 0.0044], [0.5668, 0.0040]], 28, BLUE)
	_bore(k, 0.5668, 0.0, 0.0, 0.0040)
	_action_body(k, 0.0305, -0.0775, -0.150, 0.0161)
	# tang and safety
	k.use(K.SATIN)
	k.block(P(-0.158, -0.0062), Vector3(0.021, 0.010, 0.026), 0.0030, BLUE)
	k.use(K.MATTE)
	k.block(P(-0.1545, 0.0012, 0.0168), Vector3(0.0058, 0.0105, 0.0125), 0.0016, BLACK.lightened(0.03), Basis(Vector3.RIGHT, 0.35))
	k.use(K.MARK)
	k.pin(P(-0.1470, -0.0008, 0.0150), P(-0.1470, -0.0008, 0.0170), 0.0011, 8, Color(0.85, 0.10, 0.06), 0.0002)
	# stock
	var t := [
		[262, -2.0, -25.5, 15.8, 6.0, 2.2, -8.5, 0.0, 0.0],
		[240, -2.0, -28.0, 17.2, 7.0, 2.3, -9.0, 0.0, 0.0],
		[190, -2.0, -30.5, 18.6, 7.0, 2.3, -9.5, 0.0, 0.0],
		[120, -2.2, -34.5, 20.2, 7.0, 2.4, -10.5, 0.0, 0.0],
		[50, -3.0, -39.5, 22.0, 7.0, 2.6, -12.5, 0.0, 0.0],
		[0, -4.5, -42.5, 23.2, 7.0, 2.9, -14.5, 0.0, 0.0],
		[-85, -4.5, -42.5, 23.2, 7.0, 2.9, -14.5, 0.0, 0.0],
		[-110, -4.8, -40.5, 22.2, 6.0, 2.6, -15.0, 0.0, 0.0],
		[-136, -6.0, -39.0, 20.4, 4.6, 2.4, -16.0, 0.0, 0.0],
		[-156, -8.5, -40.5, 18.8, 3.2, 2.2, -19.0, 0.0, 0.0],
		[-172, -12.5, -50.0, 17.9, 2.5, 2.1, -26.0, 0.0, 0.0],
		[-187, -17.0, -72.0, 17.6, 2.2, 2.2, -38.0, 0.0, 0.0],
		[-200, -20.0, -88.0, 18.4, 2.1, 2.5, -48.0, 0.0, 0.0],
		[-214, -21.0, -93.5, 18.9, 2.1, 2.7, -53.0, 0.0, 0.0],
		[-228, -19.0, -91.5, 18.6, 2.1, 2.5, -52.0, 0.05, 0.0],
		[-243, -14.8, -80.0, 17.8, 2.1, 2.2, -47.0, 0.12, 0.6],
		[-260, -12.0, -73.5, 17.6, 2.1, 2.1, -44.0, 0.20, 2.2],
		[-290, -11.0, -78.5, 18.6, 2.1, 2.1, -48.0, 0.26, 4.4],
		[-350, -11.2, -93.5, 19.8, 2.1, 2.1, -57.0, 0.28, 5.0],
		[-420, -12.4, -113.0, 20.6, 2.1, 2.1, -68.0, 0.26, 2.6],
		[-472, -13.8, -127.5, 21.0, 2.1, 2.1, -76.0, 0.22, 0.0],
	]
	k.use(K.WALNUT)
	var panels := [
		side([-176, -24, -199, -31, -236, -33, -247, -44, -240, -62, -224, -82, -203, -80, -188, -58]),
		side([232, -9, 96, -10, 84, -19, 98, -31, 226, -26, 240, -17]),
	]
	_stock(k, t, 7.0, WALNUT, panels, 9.0, 36)
	_pad(k, t[-1], 17.0, Color(0.10, 0.10, 0.10), Color(0.09, 0.09, 0.09))
	# trigger, guard, sling studs
	k.use(K.SATIN)
	_guard(k, side([-90, -41.5, -98, -44.5, -103, -53, -112, -60, -129, -63, -146, -61.5, -158, -55.5, -165, -47, -172, -45.5, -181, -56]), 0.0115, 0.0027, BLUE)
	k.use(K.STEEL)
	_trigger(k, -0.1325, -0.0365, INOX)
	_stud(k, 0.222, -0.0290)
	_stud(k, -0.412, -0.1105)
	# scope in its rings
	_scope(k, sy, {"rear": -214.0, "front": 104.0, "tube": 15.0, "eye": 21.4, "bell": 24.6, "saddle": -52.0, "turret": 17.0})
	for f in [0.010, -0.108]:
		_ring_mount(k, f, sy, 0.0151, 0.0149, 0.0174, BLUE, K.SATIN)
	_mesh(root, k, "body")

	# the bolt: turns and slides on the bore axis
	var bolt := _node(root, "bolt")
	var b := GunKit.new()
	_bolt(b, 0.0091, -0.150, -0.1265, false, BRIGHT)
	_mesh(bolt, b)

	var mag := _node(root, "mag", P(-0.041, -0.0305))
	var mk := GunKit.new()
	mk.use(K.MATTE)
	mk.block(P(0, 0.002), Vector3(0.0236, 0.036, 0.0775), 0.0024, BLACK)
	mk.block(P(0, -0.0165), Vector3(0.0268, 0.0085, 0.0830), 0.0028, BLACK.lightened(0.02))
	for sx in [-1.0, 1.0]:          # feed lips
		mk.block(P(0.0, 0.0205, sx * 0.0094), Vector3(0.0034, 0.0060, 0.060), 0.0008, BLACK)
	cartridge(mk, P(-0.0365, 0.0205, 0.0014), WeaponDB.CALIBRES["308"])
	_mesh(mag, mk)

	_node(root, "muzzle", P(0.570, 0.0))
	_node(root, "eject", P(-0.040, 0.006, 0.016))
	return {
		"root": root, "sight_y": sy, "eye_f": -0.300,
		"hip_pos": Vector3(0.118, -0.168, -0.47), "hip_rot": Vector3(0.5, 3.6, -1.5),
		"shade": [[P(-0.20, sy), P(0.045, sy), 0.0145], [P(0.060, sy), P(0.096, sy), 0.0220], [P(0.02, 0.0), P(0.52, 0.0), 0.0085], [P(-0.14, -0.022), P(0.24, -0.016), 0.0145]],
		"holds": {
			"grip": _hold("", 0, P(-0.196, -0.037, 0.0300), Vector3(-0.36, 0.20, -0.90), Vector3(0.90, 0.20, -0.32)),
			"forend": _hold("", 1, P(0.162, -0.0490, -0.0290), Vector3(0.60, 0.28, -0.75), Vector3(0.20, -0.95, -0.21), true),
			"knob": _hold("bolt", KNOB, knob_at(-0.1265), Vector3(-0.38, 0.42, -0.82), Vector3(0.86, 0.32, -0.26), false, 0.25),
			"mag": _hold("mag", PALM, P(0.0, -0.021), Vector3(0.60, 0.30, -0.74), Vector3(0.18, -0.94, -0.28), true),
		},
	}

static func _stud(k: GunKit, f: float, y: float) -> void:
	k.use(K.SATIN)
	k.pin(P(f, y + 0.004), P(f, y - 0.0085), 0.0030, 12, BLUE, 0.0008)
	k.lathe(P(f, y), Vector3.DOWN, [[0.0, 0.0055], [0.0014, 0.0055, 0.0005], [0.0022, 0.0030]], 14, BLUE)
	k.use(K.BORE)
	k.pin(P(f, y - 0.0056, -0.0031), P(f, y - 0.0056, 0.0031), 0.0012, 8, DEEP, 0.0001)

## The receiver of a bolt gun: round below, flat-sided, a dovetail rail along the top, and
## on the right the port cut through to the bolt, which one sees working inside.
static func _action_body(k: GunKit, f1: float, port_back: float, f0: float, hw: float, p_kind := K.SATIN, color := BLUE) -> void:
	k.use(p_kind)
	var top := 0.0149
	var full := func(f: float, s := 1.0) -> PackedVector3Array:
		var pts := [[hw, -0.0065], [hw, 0.0042], [hw * 0.955, 0.0077], [hw * 0.84, 0.0106], [0.0106, 0.0127], [0.0087, 0.0127], [0.0087, top - 0.0006], [0.0081, top],
			[-0.0081, top], [-0.0087, top - 0.0006], [-0.0087, 0.0127], [-0.0106, 0.0127], [-hw * 0.84, 0.0106], [-hw * 0.955, 0.0077], [-hw, 0.0042], [-hw, -0.0065], [-hw * 0.7, -0.0135], [hw * 0.7, -0.0135]]
		var r := PackedVector3Array()
		for e in pts:
			r.append(Vector3(e[0] * s, e[1] * s, -f))
		return r
	var cols := PackedInt32Array([1, 1, 1, 1, 2, 3, 0, 4, 0, 5, 6, 7, 7, 7, 7, 8, 9, 10])
	var port_f := -0.002
	var fr := [full.call(f1, 0.965), full.call(f1 - 0.0009), full.call(port_f)]
	k.skin(fr, color, cols, PackedInt32Array([0, 1]))
	var bk := [full.call(port_back), full.call(f0 + 0.0009), full.call(f0, 0.965)]
	k.skin(bk, color, cols, PackedInt32Array([1, 0]))
	for e in [fr, bk]:
		k.cap(e[0], color, true)
		k.cap(e[2], color, false)
	# past the port the right wall is cut away down to the bolt's raceway
	var cut := func(f: float) -> PackedVector3Array:
		var pts := [[hw, -0.0065], [hw, -0.0024], [hw - 0.0006, -0.0018], [0.0104, -0.0018], [0.0093, -0.0045], [0.0052, -0.0090], [0.0, -0.0104], [-0.0073, -0.0073], [-0.0104, 0.0],
			[-0.0073, 0.0073], [0.0, 0.0104], [0.0044, 0.0096], [0.0052, top - 0.0006], [0.0046, top], [-0.0081, top], [-0.0087, top - 0.0006], [-0.0087, 0.0127], [-0.0106, 0.0127],
			[-hw * 0.84, 0.0106], [-hw * 0.955, 0.0077], [-hw, 0.0042], [-hw, -0.0065], [-hw * 0.7, -0.0135], [hw * 0.7, -0.0135]]
		var r := PackedVector3Array()
		for e in pts:
			r.append(Vector3(e[0], e[1], -f))
		return r
	k.skin([cut.call(port_f), cut.call(port_back)], color, PackedInt32Array([1, 0, 2, 3, 3, 3, 3, 3, 3, 3, 3, 4, 0, 5, 0, 6, 7, 8, 8, 8, 8, 9, 10, 11]))
	# the breech end of the barrel, seen through the port
	k.use(K.STEEL)
	k.lathe(Vector3.ZERO, FWD, [[-0.0026, 0.0062], [-0.0026, 0.0100], [0.0, 0.0102]], 20, BRIGHT.darkened(0.3))
	k.use(K.BORE)
	k.lathe(Vector3.ZERO, FWD, [[0.03, 0.0], [0.03, 0.0060], [-0.0025, 0.0062]], 14, DEEP)

## Bolt body, head with its lugs and extractor, turned-down handle, shroud.
static func _bolt(b: GunKit, r: float, f0: float, hf: float, tactical: bool, color: Color) -> void:
	b.use(K.STEEL)
	b.lathe(Vector3.ZERO, FWD, [[f0, r], [-0.0170, r, 0.0005], [-0.0170, r - 0.0014], [-0.0135, r - 0.0014], [-0.0135, r, 0.0005], [-0.0040, r, 0.0008], [-0.0040, 0.0066, 0.0003], [-0.0052, 0.0063], [-0.0052, 0.0]], 28, color)
	b.block(P(-0.024, 0.0030, r - 0.0006), Vector3(0.0032, 0.0052, 0.030), 0.0008, color.darkened(0.12))       # extractor
	b.use(K.SATIN)
	b.lathe(Vector3.ZERO, FWD, [[hf - 0.009, r], [hf - 0.009, r + 0.0016, 0.0005], [hf + 0.009, r + 0.0016, 0.0005], [hf + 0.009, r]], 24, BLUE)
	b.rod([P(hf, -0.0030, r - 0.002), P(hf - 0.0005, -0.0090, r + 0.0065), P(hf - 0.0025, -0.0185, r + 0.0205), P(hf - 0.0065, -0.0265, r + 0.0325), P(hf - 0.0090, -0.0300, r + 0.0385)],
		[0.0062, 0.0052, 0.0042, 0.0040, 0.0046], 12, BLUE)
	var kc := knob_at(hf)
	var kd := (kc - P(hf - 0.0065, -0.0265, r + 0.0325)).normalized()
	b.use(K.MATTE)
	if tactical:
		b.lathe(kc, kd, [[-0.0130, 0.0], [-0.0130, 0.0062, 0.0008], [-0.0060, 0.0078], [0.0160, 0.0096, 0.0024], [0.0200, 0.0060, 0.0014], [0.0200, 0.0]], 20, BLACK.lightened(0.02))
	else:
		b.lathe(kc, kd, [[-0.0125, 0.0], [-0.0125, 0.0050, 0.0006], [-0.0085, 0.0070], [-0.0035, 0.0094], [0.0015, 0.0098], [0.0060, 0.0084], [0.0094, 0.0054], [0.0108, 0.0]], 20, BLACK.lightened(0.02))
	b.lathe(Vector3.ZERO, FWD, [[f0 - 0.0325, 0.0], [f0 - 0.0325, 0.0070, 0.0022], [f0 - 0.0260, 0.0112, 0.0030], [f0 - 0.0110, 0.0128, 0.0010], [f0, 0.0130, 0.0008], [f0, r - 0.001]], 26, BLACK)
	b.use(K.MARK)
	b.pin(P(f0 - 0.0322, -0.0040), P(f0 - 0.0334, -0.0040), 0.0012, 8, Color(0.85, 0.10, 0.06), 0.0002)

## Centre of the bolt knob for a handle set in the bolt at `hf` (bolt closed).
static func knob_at(hf: float) -> Vector3:
	return P(hf - 0.012, -0.0335, 0.0535)

# ----------------------------------------------------------------- Finnskog
## Lever-action brush gun: side-ejecting receiver, a tube of cartridges under the barrel,
## straight-gripped walnut, a buckhorn rear sight and a brass bead.
static func _finnskog() -> Dictionary:
	var root := _root("Finnskog")
	var k := GunKit.new()
	var sy := 0.0225
	k.use(K.BLUED)
	k.lathe(Vector3.ZERO, FWD, [[0.045, 0.0], [0.045, 0.0126], [0.30, 0.0110], [0.556, 0.0096, 0.0014], [0.5575, 0.0076, 0.0005], [0.5565, 0.0062], [0.5565, 0.0058]], 24, BLUE)
	_bore(k, 0.5565, 0.0, 0.0, 0.0058)
	k.use(K.BLUED)
	var ty := -0.0218
	k.lathe(P(0.0, ty), FWD, [[0.050, 0.0086], [0.530, 0.0086, 0.0004], [0.530, 0.0092, 0.0004], [0.5385, 0.0092, 0.0012], [0.5385, 0.0]], 18, BLUE)
	k.use(K.SATIN)
	for f in [0.492]:                                   # the band that ties the tube to the barrel
		k.lathe(P(f, 0), FWD, [[-0.0055, 0.0100], [-0.0055, 0.0114, 0.0006], [0.0055, 0.0114, 0.0006], [0.0055, 0.0100]], 22, BLUE)
		k.lathe(P(f, ty), FWD, [[-0.0055, 0.0086], [-0.0055, 0.0101, 0.0006], [0.0055, 0.0101, 0.0006], [0.0055, 0.0086]], 18, BLUE)
		k.block(P(f, ty * 0.5), Vector3(0.0125, 0.012, 0.0108), 0.0008, BLUE)
	# receiver: flat sides under a rounded top, the port cut in the right side
	var hw := 0.0145
	var full := func(f: float, top: float, s := 1.0) -> PackedVector3Array:
		var r := PackedVector3Array()
		for e in [[hw, -0.0385], [hw, top - 0.0105], [hw * 0.94, top - 0.0060], [hw * 0.77, top - 0.0024], [hw * 0.52, top - 0.0004], [hw * 0.27, top],
				[-hw * 0.27, top], [-hw * 0.52, top - 0.0004], [-hw * 0.77, top - 0.0024], [-hw * 0.94, top - 0.0060], [-hw, top - 0.0105], [-hw, -0.0385], [-hw + 0.0012, -0.0397], [hw - 0.0012, -0.0397]]:
			r.append(Vector3(e[0] * s, (e[1] + 0.011) * s - 0.011, -f))
		return r
	var cols := PackedInt32Array([1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 0, 4, 0])
	var tp := 0.0165
	k.use(K.CASE)
	for part in [[[0.0525, tp, 0.955], [0.0515, tp, 1.0], [-0.0030, tp, 1.0]], [[-0.0560, tp, 1.0], [-0.0840, tp, 1.0], [-0.0960, 0.0135, 1.0], [-0.1090, 0.0075, 1.0], [-0.1180, 0.0045, 1.0], [-0.1188, 0.0045, 0.97]]]:
		var rings := []
		for e in part:
			rings.append(full.call(e[0], e[1], e[2]))
		var rows := PackedInt32Array()
		for i in rings.size() - 1:
			rows.append(0 if part[i][2] < 1.0 or part[i + 1][2] < 1.0 else 1)
		k.skin(rings, BLUE, cols, rows)
		k.cap(rings[0], BLUE, true)
		k.cap(rings[-1], BLUE, false)
	var cut := func(f: float) -> PackedVector3Array:
		var r := PackedVector3Array()
		for e in [[hw, -0.0385], [hw, -0.0004], [hw - 0.0007, 0.0004], [0.0092, 0.0004], [0.0078, -0.0052], [0.0, -0.0094], [-0.0078, -0.0052], [-0.0094, 0.0], [-0.0066, 0.0066], [0.0, 0.0094], [0.0060, 0.0088],
				[0.0090, tp - 0.0040], [0.0084, tp - 0.0030], [hw * 0.27, tp], [-hw * 0.27, tp], [-hw * 0.52, tp - 0.0004], [-hw * 0.77, tp - 0.0024], [-hw * 0.94, tp - 0.0060], [-hw, tp - 0.0105], [-hw, -0.0385], [-hw + 0.0012, -0.0397], [hw - 0.0012, -0.0397]]:
			r.append(Vector3(e[0], e[1], -f))
		return r
	k.skin([cut.call(-0.0030), cut.call(-0.0560)], BLUE, PackedInt32Array([1, 0, 2, 3, 3, 3, 3, 3, 3, 4, 4, 0, 5, 5, 5, 5, 5, 5, 6, 0, 7, 0]))
	k.use(K.CASE)
	# loading gate in its scooped opening, screws
	var gate := PackedVector2Array()
	var scoop := PackedVector2Array()
	for i in 20:
		var a := TAU * i / 20.0
		scoop.append(Vector2(-0.004 + cos(a) * 0.0255, -0.0215 + sin(a) * 0.0078))
		gate.append(Vector2(-0.0065 + cos(a) * 0.0215, -0.0215 + sin(a) * 0.0062))
	k.use(K.BORE)
	k.plate(scoop, 0.0004, 0.0002, DEEP.lightened(0.05), hw - 0.0001)
	k.use(K.STEEL)
	k.plate(gate, 0.0005, 0.0004, BRIGHT.darkened(0.25), hw)
	k.use(K.SATIN)
	for e in [[0.036, 0.004], [-0.070, 0.002], [-0.062, -0.028], [0.030, -0.030]]:
		for sx in [-1.0, 1.0]:
			k.pin(P(e[0], e[1], sx * (hw - 0.0005)), P(e[0], e[1], sx * (hw + 0.0005)), 0.0034, 14, BLUE, 0.0004)
			k.use(K.BORE)
			k.block(P(e[0], e[1], sx * (hw + 0.0004)), Vector3(0.0004, 0.0008, 0.0058), 0.0001, DEEP, Basis(Vector3.RIGHT, float(e[0]) * 40.0))
			k.use(K.SATIN)
	k.use(K.CASE)
	k.block(P(-0.1320, 0.0009), Vector3(0.0130, 0.0050, 0.040), 0.0016, BLUE, Basis(Vector3.RIGHT, 0.13))      # tang
	# trigger under the receiver
	k.use(K.STEEL)
	_trigger(k, -0.0905, -0.0400, BLUE.lightened(0.2))
	# butt stock and forend
	k.use(K.WALNUT)
	var wood := WALNUT.lerp(Color(0.40, 0.24, 0.16), 0.5)
	var t := [
		[-113, 3.5, -39.0, 14.2, 3.4, 3.0, -15.0, 0.0, 0.0],
		[-126, 1.5, -40.0, 15.2, 3.0, 2.6, -17.0, 0.0, 0.0],
		[-150, -2.0, -41.5, 16.2, 2.4, 2.3, -20.0, 0.0, 0.0],
		[-190, -8.5, -46.5, 16.8, 2.2, 2.2, -26.0, 0.0, 0.0],
		[-225, -14.0, -53.5, 17.2, 2.1, 2.1, -33.0, 0.0, 0.0],
		[-248, -14.5, -60.0, 17.6, 2.1, 2.1, -38.0, 0.10, 0.0],
		[-270, -14.8, -67.0, 18.0, 2.1, 2.1, -43.0, 0.18, 0.0],
		[-340, -20.5, -88.0, 19.0, 2.1, 2.1, -56.0, 0.24, 0.0],
		[-420, -29.0, -114.0, 19.8, 2.1, 2.1, -73.0, 0.24, 0.0],
		[-470, -35.0, -131.0, 20.2, 2.1, 2.1, -84.0, 0.20, 0.0],
	]
	_stock(k, t, 9.0, wood, [side([-140, -9, -178, -14, -216, -21, -222, -30, -212, -42, -176, -39, -141, -34])], 0.0, 30)
	_pad(k, t[-1], 14.0, Color(0.10, 0.10, 0.10))
	k.use(K.WALNUT)
	var fe := [
		[262, 1.5, -32.5, 16.0, 6.0, 2.3, -13.0, 0.0, 0.0],
		[200, 2.0, -34.0, 17.8, 6.0, 2.3, -14.0, 0.0, 0.0],
		[120, 2.0, -36.0, 18.4, 6.0, 2.4, -15.0, 0.0, 0.0],
		[53, 2.0, -38.0, 16.4, 6.0, 2.6, -16.0, 0.0, 0.0],
	]
	_stock(k, fe, 9.0, wood, [side([236, -8, 100, -8, 88, -17, 100, -28, 232, -25, 244, -16])], 0.0, 30)
	k.use(K.SATIN)
	var cap_ring := func(f: float, s: float) -> PackedVector3Array:
		var r := GunKit.stock_ring(f, 0.0019, -0.0330, 0.0165, 6.0, 2.3, -0.0130, 0.0, 0.0, 30)
		for i in r.size():
			r[i] = Vector3(r[i].x * s, (r[i].y + 0.0155) * s - 0.0155, r[i].z)
		return r
	var cr := [cap_ring.call(0.2770, 0.90), cap_ring.call(0.2750, 0.99), cap_ring.call(0.2590, 1.0), cap_ring.call(0.2585, 0.97)]
	k.skin(cr, BLUE, PackedInt32Array(), PackedInt32Array([0, 1, 0]))
	k.cap(cr[0], BLUE, true)
	k.cap(cr[3], BLUE, false)
	# sights: semi-buckhorn on its elevator, a hooded ramp with a brass bead
	k.use(K.SATIN)
	k.block(P(0.112, 0.0128), Vector3(0.0092, 0.0034, 0.052), 0.0010, BLUE)
	k.block(P(0.114, 0.0150), Vector3(0.0050, 0.0030, 0.030), 0.0006, BLUE, Basis(Vector3.RIGHT, 0.06))
	_sight_leaf(k, 0.1300, sy, [[-6.0, -8.6], [6.0, -8.6], [6.4, -1.2], [7.0, 2.6], [5.6, 5.2], [3.9, 3.6], [2.9, 1.0], [1.8, -1.0], [1.0, -1.9], [-1.0, -1.9], [-1.8, -1.0], [-2.9, 1.0], [-3.9, 3.6], [-5.6, 5.2], [-7.0, 2.6], [-6.4, -1.2]])
	k.plate(side([506, 9.4, 526, 14.4, 550, 14.6, 552, 13.6, 552, 8.8]), 0.0036, 0.0007, BLUE)
	k.block(P(0.5400, 0.0172), Vector3(0.0021, 0.0070, 0.0090), 0.0003, BLUE)
	k.use(K.MARK)
	k.pin(P(0.5342, sy), P(0.5450, sy), 0.0022, 14, Color(0.90, 0.72, 0.34), 0.0004)
	_stud(k, -0.405, -0.1085)
	_mesh(root, k, "body")

	# the bolt runs back over the tang and cocks the hammer
	var bolt := _node(root, "bolt")
	var b := GunKit.new()
	b.use(K.STEEL)
	b.lathe(Vector3.ZERO, FWD, [[-0.0870, 0.0], [-0.0870, 0.0082, 0.0008], [-0.0035, 0.0082, 0.0006], [-0.0035, 0.0]], 24, BRIGHT)
	b.block(P(-0.0300, 0.0030, 0.0078), Vector3(0.0024, 0.0040, 0.046), 0.0007, BRIGHT.darkened(0.2))
	_mesh(bolt, b)
	var hammer := _node(root, "hammer", P(-0.0990, -0.0040))
	var h := GunKit.new()
	h.use(K.CASE)
	h.plate(side([5, -4, 7, 10, 5.5, 17, 1, 22.5, -8, 26.5, -15, 27.0, -16, 24.5, -9, 21.5, -4.5, 16, -4, 8, -6, -4]), 0.0032, 0.0007, BLUE)
	h.use(K.SATIN)
	h.block(P(-0.0118, 0.0263), Vector3(0.0092, 0.0024, 0.0090), 0.0007, BLUE, Basis(Vector3.RIGHT, 0.12))
	_mesh(hammer, h)
	hammer.rotation.x = deg_to_rad(44.0)                # cocked; it falls when the trigger is pulled
	# the lever: hung ahead of the trigger, its loop under the grip
	var pivot := Vector2(0.0140, -0.0385)
	var lever := _node(root, "lever", P(pivot.x, pivot.y))
	var l := GunKit.new()
	l.xf = Transform3D(Basis.IDENTITY, -P(pivot.x, pivot.y))
	l.use(K.CASE)
	l.plate(side([22, -40.2, -60, -40.2, -66, -42, -60, -46.6, 12, -46.6, 20, -44.5]), 0.0062, 0.0010, BLUE)
	_guard(l, side([-56, -44.5, -63, -52, -72, -61.5, -88, -66.5, -103, -65, -112, -58, -117, -49.5, -121, -46.8]), 0.0098, 0.0040, BLUE)
	var loop := PackedVector2Array()
	var lp := side([-117, -48.5, -121, -59, -132, -69, -152, -75.5, -178, -78.5, -199, -77, -211, -70, -212, -60.5, -202, -53.5, -180, -49.5, -150, -47.0, -130, -46.4])
	for i in lp.size():
		var n := lp.size()
		for s in 3:
			loop.append(lp[i].cubic_interpolate(lp[(i + 1) % n], lp[(i - 1 + n) % n], lp[(i + 2) % n], s / 3.0))
	l.strip(loop, 0.0098, 0.0042, 0.0012, BLUE, 0.0, true)
	_mesh(lever, l)

	var c: Dictionary = WeaponDB.CALIBRES["4570"]
	_loose_round(root, "round", c)
	_node(root, "muzzle", P(0.5575, 0.0))
	_node(root, "eject", P(-0.030, 0.0060, 0.014))
	return {
		"root": root, "sight_y": sy, "eye_f": -0.310,
		"hip_pos": Vector3(0.112, -0.142, -0.46), "hip_rot": Vector3(0.5, 3.6, -1.5),
		"shade": [[P(0.05, 0.0), P(0.52, 0.0), 0.0095], [P(0.05, -0.0218), P(0.50, -0.0218), 0.0080], [P(-0.10, -0.010), P(0.24, -0.016), 0.0130]],
		"holds": {
			"grip": _hold("lever", 1, P(-0.1650, -0.0610, 0.0190) - P(pivot.x, pivot.y), Vector3(-0.30, 0.16, -0.94), Vector3(0.86, -0.34, -0.38)),
			"forend": _hold("", 1, P(0.182, -0.0530, -0.0290), Vector3(0.60, 0.28, -0.75), Vector3(0.20, -0.95, -0.21), true),
			"round": _hold("round", PINCH, Vector3(0.0, 0.0, 0.0120), Vector3(-0.70, -0.10, -0.70), Vector3(0.50, 0.66, -0.56), false, 0.4),
		},
	}

## A rear sight leaf standing across the barrel at `f`: outline [x, y] in millimetres
## about the sight line.
static func _sight_leaf(k: GunKit, f: float, sy: float, pts: Array, half_t := 0.0011) -> void:
	var o := PackedVector2Array()
	for e in pts:
		o.append(Vector2(e[0], e[1]) * 0.001 + Vector2(0, sy))
	k.xf = Transform3D(Basis(Vector3.UP, PI * 0.5), P(f, 0))
	k.plate(o, half_t, 0.0003, BLUE)
	k.xf = Transform3D.IDENTITY

## A cartridge for the hand to carry; hidden until it is needed.
static func _loose_round(parent: Node3D, node_name: String, c: Dictionary) -> Node3D:
	var n := _node(parent, node_name)
	var k := GunKit.new()
	cartridge(k, Vector3(0, 0, float(c["total"]) * 0.0005), c)
	_mesh(n, k)
	n.visible = false
	return n

# -------------------------------------------------------------------- Storm
## Gas-operated self-loader for driven hunts: black receiver, walnut, a small red dot.
static func _storm() -> Dictionary:
	var root := _root("Storm")
	var k := GunKit.new()
	var sy := 0.0405
	var hw := 0.0168
	k.use(K.BLUED)
	k.lathe(Vector3.ZERO, FWD, [[0.040, 0.0], [0.040, 0.0125], [0.16, 0.0112], [0.32, 0.0099], [0.5385, 0.0088, 0.0014], [0.5400, 0.0066, 0.0005], [0.5390, 0.0052], [0.5390, 0.0047]], 24, BLUE)
	_bore(k, 0.5390, 0.0, 0.0, 0.0047)
	# receiver: rounded top, a flat along each side, the port on the right
	var full := func(f: float, s := 1.0) -> PackedVector3Array:
		var r := PackedVector3Array()
		for e in [[hw - 0.0016, -0.0365], [hw - 0.0010, -0.0120], [hw, -0.0095], [hw, 0.0050], [hw * 0.95, 0.0092], [hw * 0.80, 0.0132], [hw * 0.55, 0.0160], [hw * 0.36, 0.0168],
				[-hw * 0.36, 0.0168], [-hw * 0.55, 0.0160], [-hw * 0.80, 0.0132], [-hw * 0.95, 0.0092], [-hw, 0.0050], [-hw, -0.0095], [-hw + 0.0010, -0.0120], [-hw + 0.0016, -0.0365], [-hw + 0.0034, -0.0385], [hw - 0.0034, -0.0385]]:
			r.append(Vector3(e[0] * s, (e[1] + 0.010) * s - 0.010, -f))
		return r
	var cols := PackedInt32Array([1, 0, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 4, 0, 5, 0, 6, 0])
	k.use(K.MATTE)
	var blk := BLACK
	var low := func(f: float, drop: float, s := 1.0) -> PackedVector3Array:     # the top sinking towards the wrist
		var r: PackedVector3Array = full.call(f, s)
		for i in r.size():
			if r[i].y > -0.008:
				r[i].y = lerpf(-0.008, r[i].y, 1.0 - drop)
		return r
	var fr := [full.call(0.0480, 0.96), full.call(0.0469), full.call(0.0020)]
	k.skin(fr, blk, cols, PackedInt32Array([0, 1]))
	var bk := [full.call(-0.0800), full.call(-0.1340), low.call(-0.1460, 0.10), low.call(-0.1580, 0.30), low.call(-0.1669, 0.46), low.call(-0.1680, 0.46, 0.96)]
	k.skin(bk, blk, cols, PackedInt32Array([1, 1, 1, 1, 0]))
	for e in [fr, bk]:
		k.cap(e[0], blk, true)
		k.cap(e[-1], blk, false)
	var cut := func(f: float) -> PackedVector3Array:
		var r := PackedVector3Array()
		for e in [[hw - 0.0016, -0.0365], [hw - 0.0010, -0.0120], [hw, -0.0095], [hw, -0.0036], [hw - 0.0007, -0.0028], [0.0112, -0.0028], [0.0082, -0.0078], [0.0, -0.0112], [-0.0080, -0.0080], [-0.0112, 0.0], [-0.0080, 0.0080], [0.0, 0.0112], [0.0078, 0.0098],
				[0.0104, 0.0136], [0.0098, 0.0148], [hw * 0.36, 0.0168], [-hw * 0.36, 0.0168], [-hw * 0.55, 0.0160], [-hw * 0.80, 0.0132], [-hw * 0.95, 0.0092], [-hw, 0.0050], [-hw, -0.0095], [-hw + 0.0010, -0.0120], [-hw + 0.0016, -0.0365], [-hw + 0.0034, -0.0385], [hw - 0.0034, -0.0385]]:
			r.append(Vector3(e[0], e[1], -f))
		return r
	k.skin([cut.call(0.0020), cut.call(-0.0800)], blk, PackedInt32Array([1, 0, 2, 0, 3, 4, 4, 4, 4, 4, 4, 4, 5, 0, 6, 6, 6, 6, 6, 6, 7, 0, 8, 0, 9, 0]))
	# bright line engraved flats either side, pins
	k.use(K.ENGRAVED)
	k.plate(side([-88, -30, -88, -14, -158, -14, -150, -22, -140, -30]), 0.0005, 0.0003, Color(0.46, 0.46, 0.45), hw - 0.0008)
	k.plate(side([40, -30, 40, -14, -158, -14, -150, -22, -140, -30]), 0.0005, 0.0003, Color(0.46, 0.46, 0.45), -hw + 0.0008)
	k.use(K.SATIN)
	for e in [[-0.098, -0.034], [-0.148, -0.034]]:
		k.pin(P(e[0], e[1], -hw - 0.0001), P(e[0], e[1], hw + 0.0001), 0.0021, 12, BLUE, 0.0003)
	# rail and red dot
	k.use(K.MATTE)
	k.block(P(-0.0400, 0.0178), Vector3(0.0156, 0.0040, 0.152), 0.0006, blk)
	for i in 15:
		k.block(P(0.0320 - i * 0.0100, 0.0212), Vector3(0.0210, 0.0040, 0.0052), 0.0008, blk)
	_red_dot(root, k, -0.0480, sy)
	# trigger group
	_guard(k, side([-84, -37.5, -92, -41, -99, -51, -110, -59, -128, -62, -147, -60.5, -159, -54, -166, -45, -172, -40.5]), 0.0135, 0.0032, blk)
	k.use(K.STEEL)
	_trigger(k, -0.1300, -0.0375, INOX.darkened(0.15))
	k.use(K.SATIN)
	k.pin(P(-0.1545, -0.0445, -0.0098), P(-0.1545, -0.0445, 0.0098), 0.0034, 14, BLUE, 0.0005)     # cross-bolt safety
	k.use(K.MARK)
	k.lathe(P(-0.1545, -0.0445, -0.0088), Vector3.LEFT, [[0.0, 0.0036], [0.0006, 0.0036]], 14, Color(0.80, 0.09, 0.06))
	# stock and forend
	k.use(K.WALNUT)
	var wood := WALNUT.lerp(Color(0.46, 0.29, 0.18), 0.5)
	var t := [
		[-166, 2.5, -38.5, 16.0, 3.4, 3.0, -12.0, 0.0, 0.0],
		[-174, -1.5, -46.0, 16.8, 2.8, 2.4, -19.0, 0.0, 0.0],
		[-188, -8.0, -71.0, 17.6, 2.3, 2.2, -34.0, 0.0, 0.0],
		[-201, -13.5, -88.0, 18.4, 2.1, 2.5, -46.0, 0.0, 0.0],
		[-215, -15.0, -93.5, 18.9, 2.1, 2.7, -51.0, 0.0, 0.0],
		[-229, -12.5, -91.0, 18.6, 2.1, 2.5, -49.0, 0.05, 0.0],
		[-244, -8.0, -79.0, 17.8, 2.1, 2.2, -43.0, 0.12, 0.8],
		[-262, -5.0, -72.5, 17.8, 2.1, 2.1, -39.0, 0.20, 2.4],
		[-300, -4.0, -79.0, 19.0, 2.1, 2.1, -44.0, 0.26, 4.2],
		[-360, -6.5, -95.0, 20.0, 2.1, 2.1, -54.0, 0.28, 4.0],
		[-430, -11.5, -115.0, 20.8, 2.1, 2.1, -68.0, 0.26, 1.6],
		[-474, -16.0, -128.0, 21.0, 2.1, 2.1, -77.0, 0.22, 0.0],
	]
	_stock(k, t, 8.0, wood, [side([-184, -18, -206, -26, -238, -28, -248, -40, -240, -60, -224, -82, -204, -80, -190, -58])], 0.0, 32)
	_pad(k, t[-1], 18.0, Color(0.10, 0.10, 0.10), Color(0.09, 0.09, 0.09))
	k.use(K.WALNUT)
	var fe := [
		[302, 1.0, -29.0, 16.8, 5.0, 2.2, -10.0, 0.0, 0.0],
		[270, 1.5, -32.0, 18.6, 6.0, 2.3, -11.0, 0.0, 0.0],
		[170, 2.0, -36.0, 20.4, 6.0, 2.5, -12.0, 0.0, 0.0],
		[90, 2.0, -39.0, 20.6, 6.0, 2.7, -13.0, 0.0, 0.0],
		[49, 2.0, -39.5, 18.6, 6.0, 2.9, -13.0, 0.0, 0.0],
	]
	_stock(k, fe, 9.0, wood, [side([262, -8, 104, -8, 90, -18, 104, -31, 256, -27, 272, -17])], 10.0, 32)
	_stud(k, 0.246, -0.0330)
	_stud(k, -0.412, -0.1090)
	# open sights as a reserve: a low ramp with a red bead
	k.use(K.SATIN)
	k.plate(side([486, 9.0, 502, 13.4, 524, 13.8, 526, 12.8, 526, 8.7]), 0.0034, 0.0007, BLUE)
	k.use(K.MARK)
	k.pin(P(0.504, 0.0148), P(0.523, 0.0148), 0.0014, 10, Color(0.85, 0.12, 0.05), 0.0002)
	_mesh(root, k, "body")

	# bolt carrier with its handle, seen in the port
	var bolt := _node(root, "bolt")
	var b := GunKit.new()
	b.use(K.STEEL)
	b.lathe(Vector3.ZERO, FWD, [[-0.0980, 0.0], [-0.0980, 0.0102, 0.0008], [-0.0020, 0.0102, 0.0010], [-0.0020, 0.0070, 0.0003], [-0.0032, 0.0066], [-0.0032, 0.0]], 26, INOX)
	b.block(P(-0.0460, 0.0040, 0.0094), Vector3(0.0030, 0.0072, 0.072), 0.0008, INOX.darkened(0.12))
	b.use(K.SATIN)
	b.rod([P(-0.0120, 0.0010, 0.0090), P(-0.0125, 0.0014, 0.0190), P(-0.0150, 0.0030, 0.0290), P(-0.0200, 0.0052, 0.0360)], [0.0052, 0.0044, 0.0046, 0.0050], 12, BLUE)
	b.lathe(P(-0.0200, 0.0052, 0.0360), Vector3(0.6, 0.18, 0.4), [[0.0, 0.0050], [0.0016, 0.0046], [0.0034, 0.0026], [0.0040, 0.0]], 12, BLUE)
	_mesh(bolt, b)

	var mag := _node(root, "mag", P(-0.0405, -0.0360))
	var mk := GunKit.new()
	mk.use(K.SATIN)
	mk.block(P(0, 0.002), Vector3(0.0246, 0.042, 0.0880), 0.0022, BLUE)
	mk.use(K.MATTE)
	mk.block(P(0, -0.0195), Vector3(0.0278, 0.0070, 0.0930), 0.0024, blk)
	mk.use(K.SATIN)
	for sx in [-1.0, 1.0]:
		mk.block(P(0.0, 0.0245, sx * 0.0100), Vector3(0.0030, 0.0060, 0.066), 0.0008, BLUE)
	cartridge(mk, P(-0.0420, 0.0240, 0.0014), WeaponDB.CALIBRES["93"])
	_mesh(mag, mk)

	_node(root, "muzzle", P(0.540, 0.0))
	_node(root, "eject", P(-0.040, 0.0060, 0.018))
	return {
		"root": root, "sight_y": sy, "eye_f": -0.300,
		"hip_pos": Vector3(0.118, -0.160, -0.47), "hip_rot": Vector3(0.5, 3.6, -1.5),
		"shade": [[P(-0.076, sy), P(-0.018, sy), 0.0155], [P(-0.150, 0.004), P(0.040, 0.004), 0.0140], [P(0.02, 0.0), P(0.50, 0.0), 0.0085], [P(-0.15, -0.024), P(0.27, -0.018), 0.0145]],
		"holds": {
			"grip": _hold("", 0, P(-0.197, -0.035, 0.0300), Vector3(-0.36, 0.20, -0.90), Vector3(0.90, 0.20, -0.32)),
			"forend": _hold("", 1, P(0.168, -0.0530, -0.0290), Vector3(0.60, 0.28, -0.75), Vector3(0.20, -0.95, -0.21), true),
			"knob": _hold("bolt", KNOB, P(-0.0190, 0.0050, 0.0350), Vector3(-0.38, 0.40, -0.83), Vector3(0.86, 0.32, -0.26)),
			"mag": _hold("mag", PALM, P(0.0, -0.023), Vector3(0.60, 0.30, -0.74), Vector3(0.18, -0.94, -0.28), true),
		},
	}

## A small tube red dot on a low mount. The dot is not in the tube at all: the glass
## (red_dot.gdshader) shows it at infinity, on the sight's own axis.
static func _red_dot(root: Node3D, k: GunKit, f: float, sy: float) -> void:
	var c := P(f, sy)
	var blk := BLACK
	k.use(K.MATTE)
	k.lathe(c, FWD, [[-0.030, 0.0140], [-0.0315, 0.0150], [-0.0315, 0.0172, 0.0008], [-0.022, 0.0172, 0.0006], [-0.020, 0.0160, 0.0006], [0.018, 0.0160, 0.0006], [0.021, 0.0174, 0.0006], [0.0330, 0.0174, 0.0008], [0.0330, 0.0150], [0.0315, 0.0140]], 34, blk)
	k.use(K.BORE)
	k.lathe(c, FWD, [[0.0315, 0.0140], [-0.030, 0.0140]], 30, Color(0.06, 0.06, 0.06))
	k.use(K.MATTE)
	k.block(P(f, sy - 0.0165), Vector3(0.0230, 0.0050, 0.0420), 0.0010, blk)
	k.block(P(f, sy - 0.0190, 0.0125), Vector3(0.0060, 0.0085, 0.0300), 0.0010, blk)
	k.pin(P(f, sy + 0.015), P(f, sy + 0.0225), 0.0072, 20, blk.lightened(0.02), 0.0010)
	k.pin(P(f, sy, 0.015), P(f, sy, 0.0190), 0.0105, 24, blk, 0.0006)
	k.use(K.KNURL)
	k.turns = 28
	k.lathe(P(f, sy, 0.019), Vector3.RIGHT, [[0.0, 0.0098], [0.0062, 0.0098]], 28, blk)
	k.turns = 1
	k.use(K.MATTE)
	k.lathe(P(f, sy, 0.019), Vector3.RIGHT, [[0.0062, 0.0098], [0.0072, 0.0098, 0.0008], [0.0072, 0.0]], 24, blk)
	var glass := MeshInstance3D.new()
	glass.name = "glass"
	var q := QuadMesh.new()
	q.size = Vector2(0.0284, 0.0284)
	glass.mesh = q
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/red_dot.gdshader")
	m.set_shader_parameter("view_fov", VIEW_FOV)
	glass.material_override = m
	glass.position = P(f + 0.024, sy)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glass.extra_cull_margin = 4.0
	root.add_child(glass)

# ------------------------------------------------------------- Tordenskjold
## Side-by-side double rifle for the .470: coin-finished engraved action, two triggers,
## express sights on a quarter rib, figured walnut.
static func _tordenskjold() -> Dictionary:
	var root := _root("Tordenskjold")
	var k := GunKit.new()
	var sy := 0.0285
	var coin := Color(0.70, 0.69, 0.66)
	# action: the standing breech with its two fences, running back into the stock
	var sect := func(f: float, top: float, bot: float, hw: float, s := 1.0) -> PackedVector3Array:
		var r := PackedVector3Array()
		var yc := lerpf(bot, top, 0.45)
		for e in [[1.0, 0.36], [1.0, 0.55], [0.97, 0.74], [0.86, 0.90], [0.66, 0.985], [0.36, 1.0], [0.0, 0.955], [-0.36, 1.0], [-0.66, 0.985], [-0.86, 0.90], [-0.97, 0.74], [-1.0, 0.55], [-1.0, 0.36], [-0.96, 0.16], [-0.80, 0.035], [-0.55, 0.0], [0.55, 0.0], [0.80, 0.035], [0.96, 0.16]]:
			r.append(Vector3(e[0] * hw * s, yc + (lerpf(bot, top, e[1]) - yc) * s, -f))
		return r
	k.use(K.ENGRAVED)
	var br := [sect.call(-0.0002, 0.0162, -0.0410, 0.0254, 0.97), sect.call(-0.0012, 0.0168, -0.0415, 0.0258), sect.call(-0.0130, 0.0184, -0.0418, 0.0262), sect.call(-0.0260, 0.0172, -0.0418, 0.0258), sect.call(-0.0420, 0.0136, -0.0416, 0.0244),
		sect.call(-0.0580, 0.0108, -0.0412, 0.0226), sect.call(-0.0740, 0.0084, -0.0406, 0.0206), sect.call(-0.0750, 0.0080, -0.0404, 0.0204, 0.97)]
	k.skin(br, coin, PackedInt32Array(), PackedInt32Array([0, 1, 1, 1, 1, 1, 0]))
	k.use(K.STEEL)
	k.cap(br[0], coin, true)
	k.use(K.BORE)
	k.cap(br[-1], DEEP, false)
	k.use(K.ENGRAVED)
	# the bar under the barrels, rounded at the knuckle
	var bar := []
	for e in [[0.0640, -0.0225, -0.0330, 0.0170], [0.0628, -0.0205, -0.0360, 0.0186], [0.0590, -0.0182, -0.0388, 0.0200], [0.0520, -0.0170, -0.0406, 0.0214], [0.0300, -0.0166, -0.0414, 0.0238], [-0.0020, -0.0166, -0.0416, 0.0256]]:
		bar.append(sect.call(e[0], e[1], e[2], e[3]))
	k.skin(bar, coin)
	k.cap(bar[0], coin, true)
	# breech face: the two bushed strikers
	for sx in [-1.0, 1.0]:
		k.use(K.STEEL)
		k.lathe(P(0.0, 0.0, sx * 0.0132), FWD, [[-0.001, 0.0062], [0.0002, 0.0062, 0.0002], [0.0002, 0.0013], [-0.002, 0.0011]], 18, BRIGHT)
	k.use(K.SATIN)
	k.block(P(-0.1000, -0.0005), Vector3(0.0130, 0.0050, 0.066), 0.0012, BLUE, Basis(Vector3.RIGHT, 0.21))       # top tang
	k.block(P(-0.1190, -0.0020), Vector3(0.0088, 0.0050, 0.0150), 0.0016, BLUE.lightened(0.05), Basis(Vector3.RIGHT, 0.23))       # safety
	k.use(K.BRASS)
	k.block(P(-0.1080, 0.0009), Vector3(0.0036, 0.0008, 0.0034), 0.0002, Color(0.95, 0.80, 0.42), Basis(Vector3.RIGHT, 0.21))
	# guard and the two triggers: the front one fires the right barrel
	k.use(K.BLUED)
	_guard(k, side([-66, -41.0, -72, -46, -78, -56, -90, -64.5, -110, -67.5, -131, -65.5, -146, -58.5, -154, -49, -160, -46.5, -172, -56]), 0.0125, 0.0028, BLUE)
	k.use(K.STEEL)
	_trigger(k, -0.0960, -0.0395, INOX, 0.0022)
	_trigger(k, -0.1210, -0.0395, INOX, -0.0022)
	# stock
	k.use(K.WALNUT)
	var wood := Color(0.43, 0.265, 0.165)
	var t := [
		[-70, 6.5, -40.0, 20.0, 3.4, 3.0, -10.0, 0.0, 0.0],
		[-92, 2.0, -41.0, 19.8, 3.0, 2.6, -13.0, 0.0, 0.0],
		[-118, -4.5, -41.5, 18.8, 2.6, 2.4, -18.0, 0.0, 0.0],
		[-142, -11.5, -44.5, 17.8, 2.3, 2.2, -24.0, 0.0, 0.0],
		[-158, -16.0, -54.0, 17.4, 2.2, 2.1, -30.0, 0.0, 0.0],
		[-174, -19.5, -73.0, 17.6, 2.1, 2.2, -41.0, 0.0, 0.0],
		[-188, -21.0, -87.0, 18.2, 2.1, 2.6, -49.0, 0.0, 0.0],
		[-202, -20.5, -90.5, 18.4, 2.1, 2.8, -51.0, 0.02, 0.0],
		[-216, -17.5, -86.0, 18.0, 2.1, 2.4, -49.0, 0.08, 0.4],
		[-232, -14.0, -75.5, 17.4, 2.1, 2.1, -44.0, 0.15, 1.6],
		[-252, -12.5, -71.5, 17.6, 2.1, 2.1, -42.0, 0.22, 3.4],
		[-300, -13.0, -81.5, 19.0, 2.1, 2.1, -49.0, 0.28, 5.0],
		[-360, -16.0, -98.0, 20.0, 2.1, 2.1, -60.0, 0.28, 4.4],
		[-430, -20.5, -119.0, 20.8, 2.1, 2.1, -74.0, 0.24, 1.6],
		[-468, -23.5, -131.0, 21.2, 2.1, 2.1, -82.0, 0.20, 0.0],
	]
	_stock(k, t, 7.0, wood, [side([-150, -22, -178, -29, -212, -29, -224, -40, -217, -58, -204, -78, -184, -76, -168, -56])], 0.0, 34)
	_pad(k, t[-1], 21.0, Color(0.36, 0.13, 0.09), Color(0.05, 0.05, 0.05))
	k.use(K.ENGRAVED)                                         # grip cap
	k.xf = Transform3D(Basis(Vector3.RIGHT, -0.10).scaled(Vector3(0.80, 1.0, 1.0)), P(-0.2000, -0.0820))
	k.lathe(Vector3.ZERO, Vector3.DOWN, [[0.0, 0.0178], [0.0088, 0.0170, 0.0010], [0.0102, 0.0110], [0.0106, 0.0]], 24, coin)
	k.xf = Transform3D.IDENTITY
	_stud(k, -0.405, -0.1115)
	_mesh(root, k, "body")

	# top lever: pushed aside with the thumb to open
	var tl := _node(root, "toplever", P(-0.0330, 0.0165))
	var lk := GunKit.new()
	lk.use(K.BLUED)
	lk.pin(Vector3(0, -0.004, 0), Vector3(0, 0.0036, 0), 0.0072, 18, BLUE, 0.0009)
	lk.block(Vector3(0, -0.0010, 0.0215), Vector3(0.0082, 0.0046, 0.0430), 0.0015, BLUE, Basis(Vector3.RIGHT, 0.185))
	lk.block(Vector3(0, -0.0052, 0.0465), Vector3(0.0126, 0.0066, 0.0160), 0.0024, BLUE, Basis(Vector3.RIGHT, 0.20))
	_mesh(tl, lk)

	# the barrels hinge down about the knuckle
	var hinge := P(0.0560, -0.0300)
	var barrels := _node(root, "barrels", hinge)
	var b := GunKit.new()
	b.xf = Transform3D(Basis.IDENTITY, -hinge)
	for sx in [-1.0, 1.0]:
		var a := P(0.0, 0.0, sx * 0.0132)
		var e := P(0.610, 0.0, sx * 0.0107)
		b.use(K.BLUED)
		b.lathe(a, e - a, [[0.0004, 0.0078], [0.0004, 0.0146, 0.0006], [0.060, 0.0146], [0.11, 0.0130], [0.20, 0.0117], [0.36, 0.0107], [0.6085, 0.0099, 0.0010], [0.6100, 0.0078, 0.0004], [0.6092, 0.0064], [0.6092, 0.0060]], 24, BLUE)
		b.use(K.BORE)
		b.lathe(a, e - a, [[0.6092, 0.0060], [0.56, 0.0060], [0.56, 0.0]], 12, DEEP)
		b.lathe(a, e - a, [[0.090, 0.0], [0.090, 0.0066], [0.0004, 0.0078]], 16, DEEP)
	b.use(K.BLUED)
	b.block(P(0.4450, 0.0060), Vector3(0.0068, 0.0042, 0.326), 0.0006, BLUE)                    # rib
	b.block(P(0.4300, -0.0085), Vector3(0.0070, 0.0040, 0.354), 0.0006, BLUE)
	b.plate(side([8, 6, 8, 17.0, 150, 19.6, 236, 18.6, 286, 11.5, 286, 6]), 0.0050, 0.0009, BLUE)     # quarter rib
	b.block(P(0.0300, -0.0215), Vector3(0.0120, 0.0190, 0.052), 0.0010, BLUE)                     # lump
	b.use(K.SATIN)
	b.block(P(0.1200, 0.0205), Vector3(0.0170, 0.0038, 0.0270), 0.0008, BLUE)
	for e in [[0.1240, 0.0, -0.0], [0.1130, -1.45, -0.003]]:                                       # one leaf up, one folded
		b.xf = Transform3D(Basis(Vector3.RIGHT, e[1]) * Basis(Vector3.UP, PI * 0.5), P(e[0], 0.0205 + (0.0 if e[1] == 0.0 else 0.0015)) - hinge)
		var o := PackedVector2Array()
		for q in [[-8.2, 0.0], [8.2, 0.0], [8.2, 8.8], [7.0, 10.0], [1.0, 7.6], [0.0, 6.9], [-1.0, 7.6], [-7.0, 10.0], [-8.2, 8.8]]:
			o.append(Vector2(q[0], q[1]) * 0.001)
		b.plate(o, 0.0008, 0.0002, BLUE)
	b.xf = Transform3D(Basis.IDENTITY, -hinge)
	b.use(K.BRASS)                                                                               # gold line under the V
	b.block(P(0.1230, 0.0238), Vector3(0.0010, 0.0050, 0.0010), 0.0002, Color(0.98, 0.82, 0.45))
	b.use(K.SATIN)
	b.plate(side([552, 7.5, 566, 13.0, 580, 19.6, 598, 20.0, 600, 19.0, 600, 7.5]), 0.0036, 0.0008, BLUE)
	b.block(P(0.5900, 0.0228), Vector3(0.0022, 0.0076, 0.0100), 0.0003, BLUE)
	b.use(K.MARK)
	b.pin(P(0.5845, sy), P(0.5952, sy), 0.0023, 14, Color(0.95, 0.92, 0.82), 0.0004)
	b.use(K.WALNUT)
	var fe := [
		[276, -3.0, -23.0, 14.5, 4.0, 2.2, -10.0, 0.0, 0.0],
		[240, -2.0, -27.0, 18.6, 5.0, 2.2, -10.0, 0.0, 0.0],
		[170, -1.0, -32.0, 21.6, 5.0, 2.3, -11.0, 0.0, 0.0],
		[100, -1.0, -36.0, 23.2, 5.0, 2.5, -12.0, 0.0, 0.0],
		[66, -1.5, -38.0, 22.6, 5.0, 2.7, -13.0, 0.0, 0.0],
	]
	_stock(b, fe, 9.0, wood, [side([232, -8, 118, -8, 100, -17, 116, -29, 226, -23, 240, -15])], 9.0, 32)
	b.use(K.ENGRAVED)
	var iron := []                                           # forend iron, let into the wood
	for e in [[82.0, 1.0], [81.5, 1.018], [66.5, 1.018], [65.8, 0.99]]:
		var q := _curve(fe, clampf(e[0], 66.0, 276.0))
		var r := GunKit.stock_ring(float(e[0]) * 0.001, q[1] * 0.001, q[2] * 0.001, q[3] * 0.001 * float(e[1]), q[4], q[5], q[6] * 0.001, 0.0, 0.0, 32)
		for i in r.size():
			r[i].y = (r[i].y + 0.016) * float(e[1]) - 0.016
		iron.append(r)
	b.skin(iron, coin, PackedInt32Array(), PackedInt32Array([0, 1, 0]))
	b.cap(iron[3], coin, false)
	_mesh(barrels, b)
	var c: Dictionary = WeaponDB.CALIBRES["470"]
	for e in [["case_r", 1.0], ["case_l", -1.0]]:
		var n := _node(barrels, e[0], P(0.0014, 0.0, float(e[1]) * 0.0132) - hinge)
		var ck := GunKit.new()
		cartridge(ck, Vector3.ZERO, c)
		_mesh(n, ck)
	# two rounds for the hand to bring
	var rnd := _node(root, "round")
	for e in [["round_r", 1.0], ["round_l", -1.0]]:
		var n := _node(rnd, e[0], Vector3(float(e[1]) * 0.0126, 0, 0))
		var rk := GunKit.new()
		cartridge(rk, Vector3.ZERO, c)
		_mesh(n, rk)
	rnd.visible = false

	_node(barrels, "muzzle_r", P(0.6110, 0.0, 0.0107) - hinge)
	_node(barrels, "muzzle", P(0.6110, 0.0, -0.0107) - hinge)
	_node(root, "eject", P(0.0, 0.012, 0.0))
	return {
		"root": root, "sight_y": sy, "eye_f": -0.300,
		"hip_pos": Vector3(0.116, -0.150, -0.455), "hip_rot": Vector3(0.5, 3.6, -1.5),
		"shade": [[P(0.02, 0.0, 0.0120), P(0.56, 0.0, 0.0108), 0.0100], [P(0.02, 0.0, -0.0120), P(0.56, 0.0, -0.0108), 0.0100], [P(-0.14, -0.018), P(0.24, -0.018), 0.0150]],
		"holds": {
			"grip": _hold("", 0, P(-0.176, -0.0370, 0.0295), Vector3(-0.36, 0.20, -0.90), Vector3(0.90, 0.20, -0.32)),
			"lever": _hold("", 0, P(-0.150, -0.0120, 0.0300), Vector3(-0.42, 0.34, -0.84), Vector3(0.88, 0.34, -0.30)),
			"forend": _hold("barrels", 1, P(0.168, -0.0480, -0.0290) - hinge, Vector3(0.60, 0.28, -0.75), Vector3(0.20, -0.95, -0.21), true),
			"round": _hold("round", PINCH, Vector3(0.0, 0.0, -0.0120), Vector3(-0.56, -0.34, -0.76), Vector3(0.46, 0.68, -0.58), false, 0.3),
		},
	}

# ----------------------------------------------------------------- Nordlys
## Long-range bolt gun: fluted stainless barrel with a brake, laminated stock with a
## raised cheekpiece, a 4-16x50 with target turrets, the bipod folded under the forend.
static func _nordlys() -> Dictionary:
	var root := _root("Nordlys")
	var k := GunKit.new()
	var sy := 0.0490
	k.use(K.STAINLESS)
	k.lathe(Vector3.ZERO, FWD, [[0.020, 0.0], [0.020, 0.0160, 0.0008], [0.070, 0.0160], [0.120, 0.0150]], 30, INOX)
	# flutes milled along the middle of the barrel
	var rings := []
	for e in [[0.120, 0.0150, 0.0], [0.146, 0.0147, 0.0], [0.156, 0.0146, 0.7], [0.170, 0.0145, 1.0], [0.560, 0.0126, 1.0], [0.574, 0.0125, 0.7], [0.584, 0.0125, 0.0], [0.640, 0.0123, 0.0]]:
		var ring := PackedVector3Array()
		for i in 48:
			var a := TAU * i / 48.0
			var c := maxf(cos(a * 6.0), 0.0)
			var r: float = float(e[1]) - 0.0021 * float(e[2]) * pow(c, 0.7)
			ring.append(Vector3(cos(a) * r, sin(a) * r, -float(e[0])))
		rings.append(ring)
	rings.reverse()
	k.skin(rings, INOX)
	k.lathe(Vector3.ZERO, FWD, [[0.6395, 0.0123], [0.6395, 0.0138, 0.0008], [0.7000, 0.0138, 0.0016], [0.7000, 0.0060, 0.0006], [0.6990, 0.0046]], 30, INOX.darkened(0.06))
	for i in 4:                                       # brake ports, right through from side to side
		k.use(K.BORE)
		k.block(P(0.6530 + i * 0.0115, 0.0010), Vector3(0.0278, 0.0125, 0.0056), 0.0010, DEEP)
	_bore(k, 0.6990, 0.0, 0.0, 0.0044)
	_action_body(k, 0.0305, -0.0930, -0.170, 0.0170, K.SATIN)
	# a rail the length of the action, bridging the port
	k.use(K.MATTE)
	k.block(P(-0.0690, 0.0168), Vector3(0.0156, 0.0044, 0.196), 0.0006, BLACK)
	for i in 19:
		k.block(P(0.0240 - i * 0.0102, 0.0204), Vector3(0.0210, 0.0040, 0.0054), 0.0008, BLACK)
	k.use(K.SATIN)
	k.block(P(-0.1800, -0.0062), Vector3(0.022, 0.010, 0.026), 0.0030, BLUE)
	k.use(K.MATTE)
	k.block(P(-0.1750, 0.0016, 0.0174), Vector3(0.0058, 0.0105, 0.0125), 0.0016, BLACK.lightened(0.03), Basis(Vector3.RIGHT, 0.35))
	# stock
	k.use(K.LAMINATE)
	var lam := Color(0.335, 0.345, 0.295)
	var t := [
		[318, -2.0, -32.0, 21.0, 8.0, 5.0, -14.0, 0.0, 0.0],
		[290, -2.0, -35.0, 25.0, 9.0, 5.0, -15.0, 0.0, 0.0],
		[200, -2.2, -38.0, 27.0, 9.0, 5.0, -16.0, 0.0, 0.0],
		[90, -3.0, -43.0, 27.5, 9.0, 4.4, -17.0, 0.0, 0.0],
		[20, -4.0, -48.5, 27.5, 8.0, 3.8, -18.0, 0.0, 0.0],
		[-100, -4.5, -48.5, 26.5, 7.0, 3.4, -18.0, 0.0, 0.0],
		[-130, -5.5, -45.0, 23.0, 5.0, 2.8, -18.0, 0.0, 0.0],
		[-158, -8.0, -43.5, 20.0, 3.6, 2.4, -20.0, 0.0, 0.0],
		[-174, -11.5, -49.0, 19.0, 2.8, 2.2, -25.0, 0.0, 0.0],
		[-186, -16.0, -74.0, 19.2, 2.3, 2.3, -40.0, 0.0, 0.0],
		[-197, -20.0, -101.0, 20.4, 2.2, 2.8, -58.0, 0.0, 0.0],
		[-211, -22.5, -111.0, 21.2, 2.2, 3.2, -66.0, 0.0, 0.0],
		[-226, -22.0, -109.0, 21.0, 2.2, 3.0, -65.0, 0.0, 0.0],
		[-240, -19.0, -92.0, 19.6, 2.2, 2.4, -56.0, 0.0, 0.0],
		[-256, -14.5, -75.0, 18.6, 2.3, 2.2, -46.0, 0.0, 0.0],
		[-280, -12.0, -71.0, 19.4, 2.6, 2.2, -43.0, 0.0, 0.0],
		[-350, -12.0, -88.0, 21.0, 2.6, 2.2, -51.0, 0.0, 0.0],
		[-430, -12.0, -112.0, 21.6, 2.5, 2.2, -62.0, 0.0, 0.0],
		[-476, -12.0, -127.0, 21.8, 2.4, 2.2, -70.0, 0.0, 0.0],
	]
	_stock(k, t, 7.0, lam, [side([-188, -30, -214, -36, -240, -40, -247, -54, -238, -80, -224, -100, -204, -98, -193, -72])], 8.0, 36)
	_pad(k, t[-1], 24.0, Color(0.09, 0.09, 0.09), Color(0.06, 0.06, 0.06))
	# cheekpiece on its two posts
	k.use(K.RUBBER)
	var ck := []
	for e in [[-0.262, 0.60], [-0.265, 0.86], [-0.272, 1.0], [-0.388, 1.0], [-0.395, 0.86], [-0.398, 0.60]]:
		var r := GunKit.stock_ring(e[0], 0.0125, -0.0165, 0.0225, 2.4, 6.0, -0.0080, 0.12, 0.0, 28)
		for i in r.size():
			r[i] = Vector3(r[i].x * float(e[1]), (r[i].y + 0.002) * float(e[1]) - 0.002, r[i].z)
		ck.append(r)
	k.skin(ck, Color(0.12, 0.12, 0.12))
	k.cap(ck[0], Color(0.12, 0.12, 0.12), true)
	k.cap(ck[-1], Color(0.12, 0.12, 0.12), false)
	k.use(K.SATIN)
	k.pin(P(-0.330, -0.0420, 0.0195), P(-0.330, -0.0420, 0.0290), 0.0090, 20, BLUE, 0.0012)
	# guard, trigger, studs
	k.use(K.SATIN)
	_guard(k, side([-104, -48.0, -112, -50, -118, -58, -128, -65, -146, -68, -164, -66.5, -175, -60, -181, -51.5, -186, -50]), 0.0130, 0.0030, BLUE)
	k.use(K.STEEL)
	_trigger(k, -0.1500, -0.0415, INOX)
	_stud(k, -0.420, -0.1090)
	# scope
	_scope(k, sy, {"rear": -236.0, "front": 124.0, "tube": 17.0, "eye": 22.6, "bell": 29.0, "bell_len": 92.0, "saddle": -58.0, "turret": 27.0, "turret_r": 15.0, "side": 19.0})
	for f in [0.004, -0.124]:
		_ring_mount(k, f, sy, 0.0171, 0.0222, 0.0200, BLACK, K.MATTE)
	# bipod, folded forward
	k.use(K.MATTE)
	k.block(P(0.262, -0.0440), Vector3(0.0340, 0.0130, 0.0360), 0.0024, BLACK)
	for sx in [-1.0, 1.0]:
		k.pin(P(0.268, -0.0500, sx * 0.0190), P(0.268, -0.0500, sx * 0.0290), 0.0095, 18, BLACK, 0.0014)
		k.lathe(P(0.272, -0.0510, sx * 0.0240), P(0.440, -0.0400, sx * 0.0262) - P(0.272, -0.0510, sx * 0.0240), [[0.0, 0.0], [0.0, 0.0062, 0.0008], [0.112, 0.0062, 0.0008], [0.112, 0.0048], [0.160, 0.0048, 0.0006]], 14, BLACK)
		k.use(K.RUBBER)
		k.lathe(P(0.272, -0.0510, sx * 0.0240), P(0.440, -0.0400, sx * 0.0262) - P(0.272, -0.0510, sx * 0.0240), [[0.158, 0.0050], [0.160, 0.0078, 0.0010], [0.178, 0.0086, 0.0024], [0.180, 0.0]], 14, Color(0.08, 0.08, 0.08))
		k.use(K.MATTE)
	_mesh(root, k, "body")

	var bolt := _node(root, "bolt")
	var b := GunKit.new()
	_bolt(b, 0.0098, -0.170, -0.1450, true, BRIGHT)
	_mesh(bolt, b)
	var mag := _node(root, "mag", P(-0.0480, -0.0350))
	var mk := GunKit.new()
	mk.use(K.SATIN)
	mk.block(P(0, 0.000), Vector3(0.0250, 0.052, 0.0920), 0.0022, BLUE)
	mk.use(K.MATTE)
	mk.block(P(0, -0.0265), Vector3(0.0284, 0.0075, 0.0970), 0.0026, BLACK)
	mk.use(K.SATIN)
	for sx in [-1.0, 1.0]:
		mk.block(P(0.0, 0.0268, sx * 0.0102), Vector3(0.0030, 0.0060, 0.068), 0.0008, BLUE)
	cartridge(mk, P(-0.0430, 0.0260, 0.0014), WeaponDB.CALIBRES["300"])
	_mesh(mag, mk)

	_node(root, "muzzle", P(0.7000, 0.0))
	_node(root, "eject", P(-0.0460, 0.0060, 0.017))
	return {
		"root": root, "sight_y": sy, "eye_f": -0.322,
		"hip_pos": Vector3(0.122, -0.172, -0.49), "hip_rot": Vector3(0.5, 3.6, -1.5),
		"shade": [[P(-0.22, sy), P(0.030, sy), 0.0165], [P(0.060, sy), P(0.115, sy), 0.0265], [P(0.02, 0.0), P(0.62, 0.0), 0.0120], [P(-0.15, -0.024), P(0.29, -0.020), 0.0180]],
		"holds": {
			"grip": _hold("", 0, P(-0.204, -0.0400, 0.0320), Vector3(-0.36, 0.16, -0.91), Vector3(0.90, 0.20, -0.32)),
			"forend": _hold("", 1, P(0.162, -0.0560, -0.0365), Vector3(0.60, 0.28, -0.75), Vector3(0.20, -0.95, -0.21), true),
			"knob": _hold("bolt", KNOB, knob_at(-0.1450) + Vector3(0.0040, -0.0030, 0.0), Vector3(-0.38, 0.42, -0.82), Vector3(0.86, 0.32, -0.26), false, 0.25),
			"mag": _hold("mag", PALM, P(0.0, -0.030), Vector3(0.60, 0.30, -0.74), Vector3(0.18, -0.94, -0.28), true),
		},
	}
