class_name TerrainData
extends RefCounted
## The shape of the land: an analytic height function sampled into a grid,
## plus the forest-density field and the sites of cabin and hunting towers.

const SIZE := 1024.0
const HALF := 512.0
const N := 513              ## grid samples per side
const CELL := 2.0           ## metres between samples
const PLAY_RADIUS := 425.0
const VERSION := 9
const HOME := 1905          ## Moose Country, the valley every hunter starts in

const NAME_A := ["Elg", "Bjørn", "Ulv", "Rev", "Gaupe", "Tiur", "Orre", "Ørne", "Gran", "Furu", "Bjørke", "Myr",
	"Stor", "Vesle", "Kvit", "Svart", "Raud", "Lang", "Djup", "Mose", "Kalv", "Hjort", "Ospe", "Kråke"]
const NAME_B := ["dalen", "lia", "skogen", "myra", "åsen", "heia", "vollen", "tjønna", "marka", "fjellet", "bekken", "haugen"]

var seed_v := 1905
var heights := PackedFloat32Array()
var forest := PackedFloat32Array()
var ready := false

## [cx, cz, rx, rz, depth]
var lakes := [
	[40.0, 30.0, 195.0, 122.0, 10.0],
	[-255.0, -175.0, 88.0, 70.0, 5.5],
	[240.0, -240.0, 70.0, 96.0, 5.0],
	[-200.0, 255.0, 66.0, 54.0, 4.0],
	[300.0, 190.0, 52.0, 46.0, 3.0],
]

var cabin_pos := Vector3.ZERO
var cabin_yaw := 0.0
var spawn_pos := Vector3.ZERO
var spawn_yaw := 0.0
var menu_cam_pos := Vector3.ZERO
var tower_sites: Array = []      ## [Vector3 pos, float yaw]
var exclusions: Array = []       ## Vector3(x, z, radius): no trees here
var clear_zones: Array = []      ## Vector3(x, z, radius): nothing at all is scattered here (yards)

var n_base := FastNoiseLite.new()
var n_detail := FastNoiseLite.new()
var n_ridge := FastNoiseLite.new()
var n_warp := FastNoiseLite.new()
var n_mtn := FastNoiseLite.new()
var n_mtn_warp := FastNoiseLite.new()
var n_mtn_macro := FastNoiseLite.new()
var n_mtn_spur := FastNoiseLite.new()
var n_forest := FastNoiseLite.new()
var n_species := FastNoiseLite.new()
var n_patch := FastNoiseLite.new()

func _init(p_seed := HOME) -> void:
	seed_v = p_seed
	_noise(n_base, 0, 0.0026, 4)
	_noise(n_detail, 1, 0.021, 3)
	_noise(n_ridge, 2, 0.0046, 2)
	_noise(n_warp, 3, 0.008, 2)
	_noise(n_mtn, 4, 0.00095, 3)
	n_mtn.fractal_gain = 0.48
	_noise(n_mtn_warp, 8, 0.00052, 2)
	_noise(n_mtn_macro, 9, 0.00058, 3)
	n_mtn_macro.fractal_gain = 0.45
	_noise(n_mtn_spur, 10, 0.0021, 3)
	n_mtn_spur.fractal_gain = 0.48
	_noise(n_forest, 5, 0.0068, 3)
	_noise(n_species, 6, 0.0042, 2)
	_noise(n_patch, 7, 0.03, 2)
	if seed_v != HOME:
		_make_lakes()

## What the hunters call the valley grown from `seed`.
static func valley_name(seed: int) -> String:
	if seed == HOME:
		return "Moose Country"
	var h := absi(seed * 2654435761) % 1000003
	return NAME_A[h % NAME_A.size()] + NAME_B[(h / NAME_A.size()) % NAME_B.size()]

## Lakes for a valley of its own (Moose Country keeps its hand-placed ones): a big lake
## in the lowest hollow near the middle, where the cabin stands, and three or four
## smaller ones round it, each in a hollow of its own and well apart.
func _make_lakes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v * 977 + 13
	lakes = []
	var made := []
	# the big lake
	var best := []
	var best_s := INF
	for i in 70:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 90.0
		var c := Vector2(cos(a), sin(a)) * r
		var rx := rng.randf_range(150.0, 200.0)
		var rz := rng.randf_range(100.0, 130.0)
		if rng.randf() < 0.5:
			var t := rx
			rx = rz
			rz = t
		var s := _lowness(c, rx, rz) + r * 0.03
		if s < best_s:
			best_s = s
			best = [c.x, c.y, rx, rz, rng.randf_range(8.0, 11.0)]
	made.append(best)
	# the small ones
	var count := rng.randi_range(3, 4)
	var spread := 1.25
	var guard := 0
	while made.size() < count + 1 and guard < 6:
		guard += 1
		var pick := []
		var pick_s := INF
		for i in 220:
			var a := rng.randf() * TAU
			var r := rng.randf_range(165.0, 300.0)
			var c := Vector2(cos(a), sin(a)) * r
			var rx := rng.randf_range(48.0, 95.0)
			var rz := rng.randf_range(44.0, 90.0)
			if r + maxf(rx, rz) > 345.0:
				continue
			var ok := true
			for L in made:
				if c.distance_to(Vector2(L[0], L[1])) < (maxf(rx, rz) + maxf(L[2], L[3])) * spread:
					ok = false
					break
			if not ok:
				continue
			var s := _lowness(c, rx, rz)
			if s < pick_s:
				pick_s = s
				pick = [c.x, c.y, rx, rz, rng.randf_range(3.0, 6.0)]
		if pick.is_empty():
			spread = maxf(spread - 0.15, 1.0)     # crowded: let them sit a little closer
			continue
		made.append(pick)
		guard = 0
	lakes = made

## How high the land stands over an ellipse (the lower, the better a lake sits there).
func _lowness(c: Vector2, rx: float, rz: float) -> float:
	var sum := height_fn(c.x, c.y)
	for k in 8:
		var a := TAU * k / 8.0
		sum += height_fn(c.x + cos(a) * rx * 0.75, c.y + sin(a) * rz * 0.75)
	return sum / 9.0

func _noise(nz: FastNoiseLite, salt: int, freq: float, octaves: int) -> void:
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.seed = seed_v * 31 + salt * 7919
	nz.frequency = freq
	nz.fractal_type = FastNoiseLite.FRACTAL_FBM
	nz.fractal_octaves = octaves
	nz.fractal_gain = 0.5
	nz.fractal_lacunarity = 2.0

# ------------------------------------------------------------ height field
func height_fn(x: float, z: float) -> float:
	var wx := x + n_warp.get_noise_2d(x, z) * 34.0
	var wz := z + n_warp.get_noise_2d(x + 517.0, z - 291.0) * 34.0
	var b := n_base.get_noise_2d(wx, wz)
	var h := 13.0 + b * 30.0
	var rd := 1.0 - absf(n_ridge.get_noise_2d(wx, wz))
	h += rd * rd * rd * 15.0 * smoothstep(-0.15, 0.45, b)
	h += n_detail.get_noise_2d(x, z) * 1.5
	# keep stray dips from flooding into random ponds: soften anything below 1.5 m
	if h < 1.6:
		h = 1.6 - 0.95 * (1.0 - exp(-(1.6 - h) / 3.5))
	# lakes: carve a basin with a flat boggy margin
	for L in lakes:
		var dx: float = (wx - L[0]) / L[2]
		var dz: float = (wz - L[1]) / L[3]
		var d := sqrt(dx * dx + dz * dz)
		if d < 1.7:
			var k := 1.0 - smoothstep(0.62, 1.7, d)
			var floor_h: float = -L[4] * (1.0 - smoothstep(0.0, 0.95, d)) + 1.1 * smoothstep(0.85, 1.5, d)
			h = lerpf(h, floor_h, k)
	# mountains ring the valley: broad glaciated Nordic massifs, sweeping U-shaped
	# passes and asymmetric alpine ridges rising in layered depth past the valley rim
	var r := sqrt(x * x + z * z)
	if r > 360.0:
		h += smoothstep(360.0, 470.0, r) * 9.0
		if r > 400.0:
			h += _mountain_height(x, z, r)
	return h

## Smooth hyperbolic ridge (0..1) without C0 knife-edge cusps or pinched needles.
static func _smooth_ridge(v: float, k: float) -> float:
	var sk := sqrt(k)
	return clampf(1.0 - (sqrt(v * v + k) - sk) / (0.84 - sk), 0.0, 1.0)

## Layered Nordic mountain massifs outside the playable valley rim (r > 400 m).
func _mountain_height(x: float, z: float, r: float) -> float:
	# Macro domain warp bends mountain chains and glacial troughs organically
	var wmx := x + n_mtn_warp.get_noise_2d(x, z) * 235.0
	var wmz := z + n_mtn_warp.get_noise_2d(x + 1370.0, z - 890.0) * 235.0

	# Large-scale massif envelope and sweeping radial glacial passes (3-5 broad saddles)
	var macro := n_mtn_macro.get_noise_2d(wmx, wmz)
	var massif := smoothstep(-0.55, 0.55, macro)
	var dir_scale := 850.0 / r
	var pass_n := n_mtn_macro.get_noise_2d(wmx * dir_scale + 3100.0, wmz * dir_scale - 2400.0)
	var pass_f := lerpf(0.22, 1.0, smoothstep(-0.48, 0.26, pass_n))

	# Broad glacial body + crisper asymmetric primary ridge spine (smooth apex, no C0 needles)
	var m1 := n_mtn.get_noise_2d(wmx, wmz)
	var dome := smoothstep(-0.65, 0.68, m1)
	var ridge1 := _smooth_ridge(m1 + 0.12, 0.034)
	var body := dome * 0.36 + ridge1 * 0.64

	# Rotated, elevation-sheared secondary spurs & cirque walls (stoss-and-lee asymmetry)
	var shear := ridge1 * 130.0
	var sx := (0.8 * wmx - 0.6 * wmz) + shear * 0.85
	var sz := (0.6 * wmx + 0.8 * wmz) - shear * 0.55
	var ridge2 := _smooth_ridge(n_mtn_spur.get_noise_2d(sx, sz), 0.026)
	var crag := _smooth_ridge(n_ridge.get_noise_2d(sx * 0.72, sz * 0.72), 0.055)

	# Three radial depth layers: craggy foothills -> commanding massifs -> distant alpine range
	var near_m := smoothstep(400.0, 1020.0, r)
	var main_m := smoothstep(560.0, 1500.0, r)
	var far_m := smoothstep(1180.0, 2120.0, r)

	var massif_env := lerpf(0.28, 1.0, massif)
	var pass_env := lerpf(pass_f, 1.0, far_m * 0.66)
	var amp := massif_env * pass_env

	# Foothills get structured bedrock spurs so inner slopes read as glaciated ridges, not smooth pillows
	var mh := near_m * (28.0 + (74.0 * body + 46.0 * ridge2 * (0.35 + 0.65 * body)) * lerpf(0.45, 1.0, pass_f))
	mh += main_m * (34.0 + 320.0 * amp * (body * 0.68 + body * body * 0.32))
	# Multifractal weighting: sweeping U-shaped valleys below, rocky buttresses & sub-peaks aloft
	mh += main_m * amp * (0.22 + 0.78 * body) * ridge2 * 132.0
	# Upper-flank glacial cirque carving & rocky ribs (negative in troughs, bold on ribs)
	mh += main_m * smoothstep(0.18, 0.82, body * amp) * (crag * 52.0 - 10.0)
	# Distant peaks rise behind passes for multi-layered aerial perspective
	mh += far_m * massif_env * (58.0 + 165.0 * (body * 0.62 + ridge2 * 0.38))
	if mh > 520.0:
		mh = 520.0 + (mh - 520.0) * 0.45
	return mh

func alloc() -> void:
	heights.resize(N * N)
	forest.resize(N * N)

func generate_rows(z0: int, z1: int) -> void:
	for j in range(z0, mini(z1, N)):
		var z := -HALF + j * CELL
		var row := j * N
		for i in N:
			heights[row + i] = height_fn(-HALF + i * CELL, z)

func height(x: float, z: float) -> float:
	var fx := (x + HALF) / CELL
	var fz := (z + HALF) / CELL
	if fx < 0.0 or fz < 0.0 or fx >= N - 1.0 or fz >= N - 1.0:
		return height_fn(x, z)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * N + ix
	var h00 := heights[i]
	var h11 := heights[i + N + 1]
	if tx > tz:
		var h10 := heights[i + 1]
		return h00 + (h10 - h00) * tx + (h11 - h10) * tz
	var h01 := heights[i + N]
	return h00 + (h11 - h01) * tx + (h01 - h00) * tz

func grid_h(ix: int, iz: int) -> float:
	return heights[clampi(iz, 0, N - 1) * N + clampi(ix, 0, N - 1)]

func grid_normal(ix: int, iz: int) -> Vector3:
	return Vector3(grid_h(ix - 1, iz) - grid_h(ix + 1, iz), 2.0 * CELL, grid_h(ix, iz - 1) - grid_h(ix, iz + 1)).normalized()

func normal(x: float, z: float) -> Vector3:
	var e := 1.0
	return Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized()

func slope(x: float, z: float) -> float:
	return 1.0 - normal(x, z).y

func inside(x: float, z: float) -> bool:
	return absf(x) < HALF - 2.0 and absf(z) < HALF - 2.0

func water_depth(x: float, z: float) -> float:
	return maxf(0.0, -height(x, z))

# ----------------------------------------------------------------- forest
func _forest_fn(x: float, z: float, h: float, sl: float) -> float:
	if h < 0.7:
		return 0.0
	var f := n_forest.get_noise_2d(x, z) * 0.5 + 0.5
	f = smoothstep(0.34, 0.6, f)
	f *= 0.1 + 0.9 * smoothstep(1.3, 4.5, h)
	f *= 1.0 - smoothstep(0.26, 0.48, sl)
	f *= 1.0 - smoothstep(105.0, 170.0, h)
	for e in exclusions:
		var dx: float = x - e.x
		var dz: float = z - e.y
		var d2 := dx * dx + dz * dz
		if d2 < e.z * e.z * 2.3:
			f *= smoothstep(e.z * 0.85, e.z * 1.5, sqrt(d2))
	return f

## Fills the forest grid and the baked shader maps (normal xz, forest) for rows z0..z1.
func build_field_rows(z0: int, z1: int, map_bytes: PackedByteArray, depth_bytes: PackedByteArray) -> void:
	var inv := 1.0 / (2.0 * CELL)
	for j in range(z0, mini(z1, N)):
		var z := -HALF + j * CELL
		var row := j * N
		var up := maxi(j - 1, 0) * N
		var dn := mini(j + 1, N - 1) * N
		for i in N:
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, N - 1)
			var nrm := Vector3((heights[row + il] - heights[row + ir]) * inv, 1.0, (heights[up + i] - heights[dn + i]) * inv).normalized()
			var h := heights[row + i]
			var f := _forest_fn(-HALF + i * CELL, z, h, 1.0 - nrm.y)
			forest[row + i] = f
			var k := (row + i) * 4
			map_bytes[k] = int(clampf(nrm.x * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			map_bytes[k + 1] = int(clampf(nrm.z * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			map_bytes[k + 2] = int(f * 255.0)
			map_bytes[k + 3] = 255
			depth_bytes[row + i] = int(clampf(-h / 8.0, 0.0, 1.0) * 255.0)

## Forest density 0..1 (0 = open ground, 1 = dense spruce).
func forest_at(x: float, z: float) -> float:
	var fx := clampf((x + HALF) / CELL, 0.0, N - 1.001)
	var fz := clampf((z + HALF) / CELL, 0.0, N - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * N + ix
	return lerpf(lerpf(forest[i], forest[i + 1], tx), lerpf(forest[i + N], forest[i + N + 1], tx), tz)

## 0 = spruce country, 1 = birch/pine mix; used to pick tree species.
func species_at(x: float, z: float) -> float:
	return n_species.get_noise_2d(x, z) * 0.5 + 0.5

func patch_at(x: float, z: float) -> float:
	return n_patch.get_noise_2d(x, z) * 0.5 + 0.5

## Approximate ground colour (matches the terrain shader's palette closely
## enough for dust puffs, grass tint and the map).
func ground_color(x: float, z: float) -> Color:
	var h := height(x, z)
	var f := forest_at(x, z)
	var sl := slope(x, z)
	var p := patch_at(x, z)
	var col := Color(0.30, 0.31, 0.12).lerp(Color(0.44, 0.37, 0.17), p)
	col = col.lerp(Color(0.13, 0.17, 0.07).lerp(Color(0.19, 0.14, 0.08), p), f)
	var wet := 1.0 - smoothstep(0.9, 2.6, h)
	col = col.lerp(Color(0.42, 0.33, 0.13).lerp(Color(0.16, 0.12, 0.07), p * p), wet * (1.0 - f))
	col = col.lerp(Color(0.40, 0.33, 0.20), smoothstep(110.0, 170.0, h))
	col = col.lerp(Color(0.40, 0.40, 0.38), smoothstep(0.26, 0.42, sl))
	col = col.lerp(Color(0.40, 0.36, 0.28), 1.0 - smoothstep(0.05, 0.7, h))
	col = col.lerp(Color(0.9, 0.92, 0.95), smoothstep(250.0, 300.0, h))
	return col

# ------------------------------------------------------------------ sites
func place_sites() -> void:
	exclusions.clear()
	clear_zones.clear()
	tower_sites.clear()
	# cabin on the south-west shore of the big lake, facing the water
	var L: Array = lakes[0]
	var c := Vector2(L[0], L[1])
	var site := _walk_to_shore(c, deg_to_rad(205.0), 1.5, 9.0)
	cabin_yaw = atan2(c.x - site.x, c.y - site.y)   # local +Z faces the lake
	_flatten(site, 8.5, 19.0)
	cabin_pos = Vector3(site.x, height(site.x, site.y), site.y)
	exclusions.append(Vector3(site.x, site.y, 17.0))
	clear_zones.append(Vector3(site.x, site.y, 10.5))
	var fwd := Vector2(sin(cabin_yaw), cos(cabin_yaw))
	var right := Vector2(fwd.y, -fwd.x)
	var sp := site + fwd * 8.5 + right * 2.5
	spawn_pos = Vector3(sp.x, height(sp.x, sp.y), sp.y)
	spawn_yaw = cabin_yaw
	exclusions.append(Vector3(sp.x, sp.y, 8.0))
	clear_zones.append(Vector3(sp.x, sp.y, 4.5))
	# keep the pier approach and shoreline entrance clear of trees and boulders
	var pier_p := site + fwd * 6.0 + right * 5.0
	for i in 80:
		if height(pier_p.x, pier_p.y) < 0.35:
			break
		pier_p += fwd
	var pier_shore := pier_p - fwd * 2.0
	exclusions.append(Vector3(pier_shore.x, pier_shore.y, 9.0))
	clear_zones.append(Vector3(pier_shore.x, pier_shore.y, 4.5))
	# the menu camera stands on the slope in front of the cabin, the morning sun behind it
	var mc := site + fwd * 13.0 + right * 10.0
	menu_cam_pos = Vector3(mc.x, maxf(height(mc.x, mc.y), 0.6), mc.y)
	exclusions.append(Vector3(mc.x, mc.y, 10.0))
	clear_zones.append(Vector3(mc.x, mc.y, 4.0))
	# hunting towers overlooking the smaller lakes' bogs
	var specs := [[1, 35.0], [2, 150.0], [3, -40.0], [0, 20.0]]
	if seed_v != HOME:
		specs = []
		for li in range(1, mini(lakes.size(), 4)):
			var lk: Array = lakes[li]
			specs.append([li, rad_to_deg(atan2(-lk[0], -lk[1])) + 25.0 * (1.0 if li % 2 == 0 else -1.0)])
		specs.append([0, 20.0])
	var taken: Array = [site]
	for spec in specs:
		var Lk: Array = lakes[spec[0]]
		var lc := Vector2(Lk[0], Lk[1])
		var t := _walk_to_shore(lc, deg_to_rad(spec[1]), 3.0, 26.0)
		if seed_v != HOME:
			# turn round the lake until the tower stands well clear of the cabin and the others
			var best_t := t
			var best_ok := _site_clear(t, taken)
			var best_sep := -1.0
			if not best_ok:
				for k in [1, -1, 2, -2, 3, -3, 4, -4]:
					var cand := _walk_to_shore(lc, deg_to_rad(spec[1] + k * 40.0), 3.0, 26.0)
					if _site_clear(cand, taken):
						best_t = cand
						best_ok = true
						break
					if cand.length() <= 400.0 and height(cand.x, cand.y) >= 0.5:
						var sep := INF
						for o in taken:
							sep = minf(sep, cand.distance_to(o))
						if sep > best_sep:
							best_sep = sep
							best_t = cand
			t = best_t
			if not best_ok and (t.length() > 400.0 or height(t.x, t.y) < 0.5):
				continue
		taken.append(t)
		var pos := Vector3(t.x, height(t.x, t.y), t.y)
		tower_sites.append([pos, atan2(lc.x - t.x, lc.y - t.y)])
		exclusions.append(Vector3(t.x, t.y, 13.0))
		clear_zones.append(Vector3(t.x, t.y, 3.2))

func _site_clear(t: Vector2, taken: Array) -> bool:
	if t.length() > 400.0 or height(t.x, t.y) < 0.5:
		return false
	for o in taken:
		if t.distance_to(o) < 100.0:
			return false
	return true

func in_clear_zone(x: float, z: float) -> bool:
	for e in clear_zones:
		var dx: float = x - e.x
		var dz: float = z - e.y
		if dx * dx + dz * dz < e.z * e.z:
			return true
	return false

func in_exclusion(x: float, z: float) -> bool:
	for e in exclusions:
		var dx: float = x - e.x
		var dz: float = z - e.y
		if dx * dx + dz * dz < e.z * e.z:
			return true
	return false

## Level the grid around `c` to its centre height (inner radius flat, blended out to `outer`).
func _flatten(c: Vector2, inner: float, outer: float) -> void:
	var target := maxf(height(c.x, c.y), 1.3)
	var i0 := int((c.x - outer + HALF) / CELL)
	var i1 := int((c.x + outer + HALF) / CELL) + 1
	var j0 := int((c.y - outer + HALF) / CELL)
	var j1 := int((c.y + outer + HALF) / CELL) + 1
	for j in range(maxi(j0, 0), mini(j1, N)):
		for i in range(maxi(i0, 0), mini(i1, N)):
			var d := Vector2(-HALF + i * CELL, -HALF + j * CELL).distance_to(c)
			var k := smoothstep(inner, outer, d)
			heights[j * N + i] = lerpf(target, heights[j * N + i], k)

func _walk_to_shore(center: Vector2, angle: float, min_h: float, extra: float) -> Vector2:
	var dir := Vector2(sin(angle), cos(angle))
	var d := 10.0
	while d < 400.0:
		var p := center + dir * d
		if height(p.x, p.y) > min_h and height(p.x + dir.x * 6.0, p.y + dir.y * 6.0) > min_h:
			# then continue to the flattest spot within the next stretch
			var best := p + dir * extra
			var best_s := 99.0
			for k in 8:
				var q := p + dir * (extra * 0.5 + k * 3.0)
				var s := slope(q.x, q.y)
				if s < best_s and height(q.x, q.y) > min_h:
					best_s = s
					best = q
			return best
		d += 2.0
	return center + dir * 120.0

# --------------------------------------------------------------- raycast
## Segment vs terrain. Returns the hit point, or null.
func ray(from: Vector3, to: Vector3):
	var d := to - from
	var length := d.length()
	if length < 0.001:
		return null
	var steps := maxi(1, int(ceil(length / 1.6)))
	var prev := from
	for i in range(1, steps + 1):
		var p := from + d * (float(i) / steps)
		if p.y < height(p.x, p.z):
			var a := prev
			var b := p
			for k in 7:
				var m := (a + b) * 0.5
				if m.y < height(m.x, m.z):
					b = m
				else:
					a = m
			return (a + b) * 0.5
		prev = p
	return null

## True if nothing but air lies between the two points (terrain only).
func line_clear(from: Vector3, to: Vector3) -> bool:
	var d := to - from
	var steps := maxi(2, int(d.length() / 6.0))
	for i in range(1, steps):
		var p := from + d * (float(i) / steps)
		if p.y < height(p.x, p.z):
			return false
	return true

# ----------------------------------------------------------------- cache
func _cache_path() -> String:
	return "user://world_%d_v%d.bin" % [seed_v, VERSION]

func load_cache() -> bool:
	if G.args.has("nocache") or not FileAccess.file_exists(_cache_path()):
		return false
	var f := FileAccess.open(_cache_path(), FileAccess.READ)
	if f == null or f.get_length() != N * N * 4:
		return false
	heights = f.get_buffer(N * N * 4).to_float32_array()
	forest.resize(N * N)
	return heights.size() == N * N

func save_cache() -> void:
	if G.no_save and seed_v != HOME:
		return            # (test runs leave no valleys behind in the player's data)
	var f := FileAccess.open(_cache_path(), FileAccess.WRITE)
	if f:
		f.store_buffer(heights.to_byte_array())
