class_name GunKit
extends MeshKit
## MeshKit for machined and carved things: turned profiles, bent bars and blocks with a
## real bevel on every edge (it is the bevels that catch the light), and lofted stocks.
## Besides its colour every vertex carries, for weapon.gdshader:
##   COLOR.a  what the surface is (WeaponModels.K)
##   UV2.x    1 on an edge, where the finish wears off; 0 on the flats
##   UV2.y    metres inside (+) or outside (-) the nearest panel of checkering
## Side views are given as (f, y): f metres forward (-Z) and y metres up.

var kind := 0
var edge := 0.0
var panel := -1.0
var turns := 1.0                       ## lathe: how often UV.x runs round (the count of a knurl)

func vert(p: Vector3, normal: Vector3, color: Color, tex := Vector2.ZERO) -> int:
	uv2.append(Vector2(edge, panel))
	return super(p, normal, Color(color.r, color.g, color.b, (kind + 0.5) / 32.0), tex)

func use(p_kind: int) -> GunKit:
	kind = p_kind
	return self

# ----------------------------------------------------------------- turned
## Turn a profile about the axis through `at` along `dir`. Points are [t, r] or
## [t, r, bevel], from the back to the front of the outside (a bore runs back again).
## Shallow corners come out smooth, sharp ones crisp, those with a bevel rounded.
func lathe(at: Vector3, dir: Vector3, profile: Array, sides: int, color: Color) -> void:
	var pts: Array[Vector2] = []
	var bev: Array[float] = []         # width of the bevel from point i to i + 1 (0: none)
	for i in profile.size():
		var e: Array = profile[i]
		var p := Vector2(e[0], e[1])
		var b: float = e[2] if e.size() > 2 else 0.0
		if b > 0.0 and i > 0 and i < profile.size() - 1:
			var q0 := Vector2(profile[i - 1][0], profile[i - 1][1])
			var q1 := Vector2(profile[i + 1][0], profile[i + 1][1])
			pts.append(p + (q0 - p).limit_length(minf(b, p.distance_to(q0) * 0.45)))
			bev.append(b)
			pts.append(p + (q1 - p).limit_length(minf(b, p.distance_to(q1) * 0.45)))
			bev.append(0.0)
		else:
			pts.append(p)
			bev.append(0.0)
	var nrm: Array[Vector2] = []
	for i in pts.size() - 1:
		var d := pts[i + 1] - pts[i]
		nrm.append(Vector2(-d.y, d.x).normalized())
	var f := _perp_frame(dir)
	var keep := edge
	for i in pts.size() - 1:
		if pts[i].distance_squared_to(pts[i + 1]) < 1e-14:
			continue
		var n0 := nrm[i]
		var n1 := nrm[i]
		if bev[i] > 0.0:
			n0 = nrm[i - 1]
			n1 = nrm[i + 1]
		else:
			if i > 0 and bev[i - 1] == 0.0 and nrm[i].dot(nrm[i - 1]) > 0.8:
				n0 = (nrm[i] + nrm[i - 1]).normalized()
			if i < nrm.size() - 1 and bev[i + 1] == 0.0 and nrm[i].dot(nrm[i + 1]) > 0.8:
				n1 = (nrm[i] + nrm[i + 1]).normalized()
		edge = clampf(0.0013 / bev[i], 0.0, 1.0) if bev[i] > 0.0 else keep      # (broad curves do not wear)
		var base := v.size()
		for s in sides + 1:
			var u := float(s) / sides
			var a := TAU * u
			var radial: Vector3 = f[0] * cos(a) + f[1] * sin(a)
			vert(at + f[2] * pts[i].x + radial * pts[i].y, radial * n0.y + f[2] * n0.x, color, Vector2(u * turns, pts[i].x))
			vert(at + f[2] * pts[i + 1].x + radial * pts[i + 1].y, radial * n1.y + f[2] * n1.x, color, Vector2(u * turns, pts[i + 1].x))
		for s in sides:
			var k := base + s * 2
			if pts[i].y > 1e-6:
				tri(k, k + 2, k + 3)
			if pts[i + 1].y > 1e-6:
				tri(k, k + 3, k + 1)
	edge = keep

## A plain pin or screw head: a turned cylinder from `a` to `b` with bevelled ends.
func pin(a: Vector3, b: Vector3, r: float, sides: int, color: Color, bevel := 0.0006) -> void:
	var l := a.distance_to(b)
	lathe(a, b - a, [[0.0, 0.0], [0.0, r, bevel], [l, r, bevel], [l, 0.0]], sides, color)

# ----------------------------------------------------------------- blocks
## A box with bevelled edges and corners.
func block(center: Vector3, size: Vector3, bevel: float, color: Color, basis := Basis.IDENTITY) -> void:
	var h := size * 0.5
	var b := minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.9)
	var keep := edge
	# [corner][face axis] -> position; the same points serve faces, edges and corners
	var at := func(s: Vector3, axis: int) -> Vector3:
		var p := Vector3(s.x * (h.x - (0.0 if axis == 0 else b)), s.y * (h.y - (0.0 if axis == 1 else b)), s.z * (h.z - (0.0 if axis == 2 else b)))
		return center + basis * p
	var dirs := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	for axis in 3:
		var u := (axis + 1) % 3
		var w := (axis + 2) % 3
		for sg in [-1.0, 1.0]:
			var nn: Vector3 = basis * (dirs[axis] * sg)
			var q := []
			for c in [[-1.0, -1.0], [1.0, -1.0], [1.0, 1.0], [-1.0, 1.0]]:
				var s := Vector3.ZERO
				s[axis] = sg
				s[u] = c[0]
				s[w] = c[1]
				q.append(vert(at.call(s, axis), nn, color))
			if sg > 0.0:
				quad(q[0], q[1], q[2], q[3])
			else:
				quad(q[0], q[3], q[2], q[1])
	edge = 1.0
	for axis in 3:                     # the four edges running along each axis
		var u := (axis + 1) % 3
		var w := (axis + 2) % 3
		for su in [-1.0, 1.0]:
			for sw in [-1.0, 1.0]:
				var q := []
				for e in [[-1.0, u], [1.0, u], [1.0, w], [-1.0, w]]:
					var s := Vector3.ZERO
					s[axis] = e[0]
					s[u] = su
					s[w] = sw
					q.append(vert(at.call(s, e[1]), basis * (dirs[e[1]] * (su if e[1] == u else sw)), color))
				if su * sw < 0.0:
					quad(q[0], q[1], q[2], q[3])
				else:
					quad(q[0], q[3], q[2], q[1])
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var s := Vector3(sx, sy, sz)
				var a := vert(at.call(s, 0), basis * Vector3(sx, 0, 0), color)
				var c := vert(at.call(s, 1), basis * Vector3(0, sy, 0), color)
				var d := vert(at.call(s, 2), basis * Vector3(0, 0, sz), color)
				if sx * sy * sz > 0.0:
					tri(a, c, d)
				else:
					tri(a, d, c)
	edge = keep

# ------------------------------------------------------------------ skins
## Skin a stack of rings (equal point counts, wound as for `loft`) with control over what
## is smooth. `cols[i]` belongs to the strip between points i and i + 1, `rows[r]` to the
## band between rings r and r + 1: neighbours with the same number share their normals,
## different numbers meet in a crisp edge, and 0 is a bevel - it takes the normals of what
## it joins, and wears. Empty: smooth all over.
func skin(rings: Array, color: Color, cols := PackedInt32Array(), rows := PackedInt32Array(), closed := true) -> void:
	var m: int = rings[0].size()
	var nc := m if closed else m - 1
	var nr := rings.size() - 1
	if cols.is_empty():
		cols.resize(nc)
		cols.fill(1)
	if rows.is_empty():
		rows.resize(nr)
		rows.fill(1)
	var fn := PackedVector3Array()      # normal x area of every face
	fn.resize(nr * nc)
	for r in nr:
		var ra: PackedVector3Array = rings[r]
		var rb: PackedVector3Array = rings[r + 1]
		for i in nc:
			var j := (i + 1) % m
			fn[r * nc + i] = (rb[j] - ra[i]).cross(rb[i] - ra[j])
	var seen := {}
	var keep := edge
	for r in nr:
		for i in nc:
			var bevel := cols[i] == 0 or rows[r] == 0
			var q := PackedInt32Array([0, 0, 0, 0])
			for c in 4:                # (r, i), (r, i + 1), (r + 1, i + 1), (r + 1, i)
				var dr := 1 if c >= 2 else 0
				var di := 1 if c == 1 or c == 2 else 0
				var cg := cols[i]
				if cg == 0:
					cg = cols[(i + (1 if di == 1 else -1) + nc) % nc]
				var rg := rows[r]
				if rg == 0:
					rg = rows[clampi(r + (1 if dr == 1 else -1), 0, nr - 1)]
				var vr := r + dr
				var vi := (i + di) % m
				var key := ((((vr * 1024 + vi) * 64 + cg) * 64 + rg) << 1) + (1 if bevel else 0)
				if not seen.has(key):
					var nn := Vector3.ZERO
					for ar in [vr - 1, vr]:
						if ar < 0 or ar >= nr or rows[ar] != rg:
							continue
						for ac in [vi - 1, vi]:
							var cc: int = (ac + nc) % nc if closed else ac
							if cc < 0 or cc >= nc or cols[cc] != cg:
								continue
							nn += fn[ar * nc + cc]
					if nn.length_squared() < 1e-18:
						nn = fn[r * nc + i]
					edge = 1.0 if bevel else keep
					seen[key] = vert(rings[vr][vi], nn.normalized(), color, Vector2(float(vi) / m, float(vr) / nr))
				q[c] = seen[key]
			quad(q[0], q[1], q[2], q[3])
	edge = keep

## Close a ring with a flat face. `back`: the ring is the first of a stack.
func cap(ring: PackedVector3Array, color: Color, back: bool) -> void:
	_loft_cap(ring, color, back, [])

## A flat bar bent along `path`, a side view (f, y): `w` wide (across the gun) and `t`
## thick; either may be an array, one value per point.
func strip(path: PackedVector2Array, w, t, bevel: float, color: Color, x := 0.0, closed := false) -> void:
	var rings := []
	var n := path.size()
	for i in n:
		var a := path[(i - 1 + n) % n] if closed or i > 0 else path[i]
		var b := path[(i + 1) % n] if closed or i < n - 1 else path[i]
		var tan2 := (b - a).normalized()
		var nx := Vector3(0, -tan2.x, -tan2.y)          # the in-plane normal (ty, -tf) as (y, -z)
		var hw: float = (w[i] if typeof(w) == TYPE_ARRAY else w) * 0.5
		var ht: float = (t[i] if typeof(t) == TYPE_ARRAY else t) * 0.5
		var bb := minf(bevel, minf(hw, ht) * 0.8)
		var c := Vector3(x, path[i].y, -path[i].x)
		rings.append(PackedVector3Array([
			c + Vector3(hw, 0, 0) - nx * (ht - bb), c + Vector3(hw, 0, 0) + nx * (ht - bb),
			c + Vector3(hw - bb, 0, 0) + nx * ht, c - Vector3(hw - bb, 0, 0) + nx * ht,
			c - Vector3(hw, 0, 0) + nx * (ht - bb), c - Vector3(hw, 0, 0) - nx * (ht - bb),
			c - Vector3(hw - bb, 0, 0) - nx * ht, c + Vector3(hw - bb, 0, 0) - nx * ht,
		]))
	if closed:
		rings.append(rings[0])
	skin(rings, color, PackedInt32Array([1, 0, 2, 0, 3, 0, 4, 0]))
	if not closed:
		cap(rings[0], color, true)
		cap(rings[-1], color, false)

## A round bar through `path` with a radius for every point.
func rod(path: Array, radii: Array, sides: int, color: Color) -> void:
	var rings := []
	var u := Vector3.ZERO
	for i in path.size():
		var a: Vector3 = path[maxi(i - 1, 0)]
		var b: Vector3 = path[mini(i + 1, path.size() - 1)]
		var d := (b - a).normalized()
		if i == 0:
			u = _perp_frame(d)[0]
		u = (u - d * u.dot(d)).normalized()
		var w := d.cross(u)
		var ring := PackedVector3Array()
		for s in sides:
			var an := TAU * s / sides
			ring.append((path[i] as Vector3) + (u * cos(an) + w * sin(an)) * float(radii[i]))
		rings.append(ring)
	skin(rings, color)
	cap(rings[0], color, true)
	cap(rings[-1], color, false)

## A plate cut to `outline`, a side view (f, y), `hw` to either side of `x`, bevelled.
func plate(outline: PackedVector2Array, hw: float, bevel: float, color: Color, x := 0.0) -> void:
	var o := outline
	if Geometry2D.is_polygon_clockwise(o):
		o = o.duplicate()
		o.reverse()
	var n := o.size()
	var inner := PackedVector2Array()
	var smooth: Array[bool] = []
	for i in n:
		var d0 := (o[i] - o[(i - 1 + n) % n]).normalized()
		var d1 := (o[(i + 1) % n] - o[i]).normalized()
		var nin := (Vector2(-d0.y, d0.x) + Vector2(-d1.y, d1.x)).normalized()       # towards the inside
		inner.append(o[i] + nin * (bevel / maxf(nin.dot(Vector2(-d0.y, d0.x)), 0.4)))
		smooth.append(d0.dot(d1) > 0.8)
	var p := func(q: Vector2, px: float) -> Vector3: return Vector3(x + px, q.y, -q.x)
	var keep := edge
	var out := func(i: int, seg: int) -> Vector3:     # normal at corner i for the side `seg`
		var ds := (o[(seg + 1) % n] - o[seg]).normalized()
		var nn := Vector2(ds.y, -ds.x)
		if smooth[i]:
			var other := (seg - 1 + n) % n if seg == i else (seg + 1) % n
			var od := (o[(other + 1) % n] - o[other]).normalized()
			nn = (nn + Vector2(od.y, -od.x)).normalized()
		return Vector3(0, nn.y, -nn.x)
	for i in n:
		var j := (i + 1) % n
		var na: Vector3 = out.call(i, i)
		var nb: Vector3 = out.call(j, i)
		var e := hw - bevel
		var a := vert(p.call(o[i], -e), na, color)
		var b := vert(p.call(o[i], e), na, color)
		var c := vert(p.call(o[j], e), nb, color)
		var d := vert(p.call(o[j], -e), nb, color)
		quad(a, d, c, b)
		edge = 1.0
		for sd in [1.0, -1.0]:
			var q0 := vert(p.call(o[i], e * sd), na, color)
			var q1 := vert(p.call(o[j], e * sd), nb, color)
			var q2 := vert(p.call(inner[j], hw * sd), Vector3(sd, 0, 0), color)
			var q3 := vert(p.call(inner[i], hw * sd), Vector3(sd, 0, 0), color)
			if sd > 0.0:
				quad(q0, q1, q2, q3)
			else:
				quad(q0, q3, q2, q1)
		edge = keep
	var tris := Geometry2D.triangulate_polygon(inner)
	for sd in [1.0, -1.0]:
		var base := v.size()
		for q in inner:
			vert(p.call(q, hw * sd), Vector3(sd, 0, 0), color)
		for t in range(0, tris.size(), 3):
			var ccw := (inner[tris[t + 1]] - inner[tris[t]]).cross(inner[tris[t + 2]] - inner[tris[t]]) > 0.0
			if ccw == (sd > 0.0):
				tri(base + tris[t], base + tris[t + 1], base + tris[t + 2])
			else:
				tri(base + tris[t], base + tris[t + 2], base + tris[t + 1])

# ----------------------------------------------------------------- stocks
## One cross-section of a stock at `f`: widest (half-width `hw`) at height `ym`, from
## `yb` up to `yt`. The exponents shape it above and below: 2 is an ellipse, more is
## squarer. `egg` narrows it towards the top, `cheek` swells the left side.
static func stock_ring(f: float, yt: float, yb: float, hw: float, nt := 2.0, nb := 2.0, ym := NAN, egg := 0.0, cheek := 0.0, m := 32) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(m)
	var yc := lerpf(yb, yt, 0.5) if is_nan(ym) else ym
	for i in m:
		var a := TAU * i / m
		var c := cos(a)
		var s := sin(a)
		var e := nt if s >= 0.0 else nb
		var x := hw * signf(c) * pow(absf(c), 2.0 / e)
		var up := signf(s) * pow(absf(s), 2.0 / e)
		var y := yc + ((yt - yc) if s >= 0.0 else (yc - yb)) * up
		x *= 1.0 - egg * maxf(up, 0.0)
		if cheek > 0.0 and x < 0.0:
			x -= cheek * smoothstep(-0.35, 0.25, up) * smoothstep(1.0, 0.72, up) * absf(c)
		out[i] = Vector3(x, y, -f)
	return out

## Give the vertices from `v_start` on their distance to the edge of the nearest checkering
## panel. `panels`: outlines in side view (f, y), the same on both sides of the gun.
func checker(v_start: int, panels: Array, min_x := 0.006) -> void:
	for i in range(v_start, v.size()):
		var q := Vector2(-v[i].z, v[i].y)
		var best := -0.05
		for pl in panels:
			var poly: PackedVector2Array = pl
			var d := INF
			for k in poly.size():
				d = minf(d, q.distance_to(Geometry2D.get_closest_point_to_segment(q, poly[k], poly[(k + 1) % poly.size()])))
			best = maxf(best, d if Geometry2D.is_point_in_polygon(q, poly) else -d)
		if absf(v[i].x) < min_x:
			best = minf(best, absf(v[i].x) - min_x)
		uv2[i] = Vector2(uv2[i].x, best)
