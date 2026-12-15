class_name World
extends Node3D
## Builds and owns the landscape: terrain chunks, distant mountains, lakes,
## sky, vegetation and structures.

signal progress(fraction: float, label: String)

const CHUNK_Q := 64          ## quads per chunk side at full resolution (128 m chunks: 4x fewer draws)
const CHUNKS := 8
const CHUNK_SIZE := 128.0

var data: TerrainData
var sky: SkySystem
var flora: Vegetation
var structures: Structures
var noise_tex: ImageTexture
var map_tex: ImageTexture
var depth_tex: ImageTexture
var terrain_mat: ShaderMaterial
var far_mat: ShaderMaterial
var water_mat: ShaderMaterial
var _chunks_hi: Array[MeshInstance3D] = []
var _chunks_lo: Array[MeshInstance3D] = []
var _t0 := 0

func _tick(f: float, label: String) -> void:
	progress.emit(f, label)
	await get_tree().process_frame

func build(seed_v := 1905) -> void:
	_t0 = Time.get_ticks_msec()
	G.world = self
	data = TerrainData.new(seed_v)
	G.terrain = data
	await _tick(0.02, "Raising the mountains")
	if not data.load_cache():
		data.alloc()
		var rows := 0
		while rows < TerrainData.N:
			data.generate_rows(rows, rows + 24)
			rows += 24
			await _tick(0.02 + 0.28 * rows / TerrainData.N, "Raising the mountains")
		data.save_cache()
	_log("heights")
	data.place_sites()
	var map_bytes := PackedByteArray()
	map_bytes.resize(TerrainData.N * TerrainData.N * 4)
	var depth_bytes := PackedByteArray()
	depth_bytes.resize(TerrainData.N * TerrainData.N)
	var r := 0
	while r < TerrainData.N:
		data.build_field_rows(r, r + 48, map_bytes, depth_bytes)
		r += 48
		await _tick(0.30 + 0.12 * r / TerrainData.N, "Growing the forest")
	var map_img := Image.create_from_data(TerrainData.N, TerrainData.N, false, Image.FORMAT_RGBA8, map_bytes)
	map_img.generate_mipmaps()
	map_tex = ImageTexture.create_from_image(map_img)
	depth_tex = ImageTexture.create_from_image(Image.create_from_data(TerrainData.N, TerrainData.N, false, Image.FORMAT_L8, depth_bytes))
	data.ready = true
	_log("fields")

	noise_tex = WorldUtil.noise_texture(512, seed_v, [0.012, 0.02, 0.016], false)
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = load("res://shaders/terrain.gdshader")
	terrain_mat.set_shader_parameter("map_tex", map_tex)
	terrain_mat.set_shader_parameter("noise_tex", noise_tex)
	terrain_mat.set_shader_parameter("detail_tex", WorldUtil.noise_texture(256, seed_v + 900, [0.055, 0.1, 0.075], false))
	terrain_mat.set_shader_parameter("use_map", true)
	far_mat = terrain_mat.duplicate()
	far_mat.shader = load("res://shaders/terrain_far.gdshader")
	far_mat.set_shader_parameter("use_map", false)
	await _tick(0.44, "Laying the ground")

	for cz in CHUNKS:
		for cx in CHUNKS:
			_add_chunk(cx, cz)
		await _tick(0.44 + 0.16 * (cz + 1) / CHUNKS, "Laying the ground")
	_build_far_ring()
	_build_water()
	_log("terrain meshes")

	sky = SkySystem.new()
	sky.name = "Sky"
	add_child(sky)
	G.sky = sky
	await _tick(0.62, "Planting spruce and birch")

	flora = Vegetation.new()
	flora.name = "Vegetation"
	add_child(flora)
	G.flora = flora
	await flora.build(self)
	_log("vegetation")

	structures = Structures.new()
	structures.name = "Structures"
	add_child(structures)
	structures.build(data)
	await _tick(0.97, "Brewing coffee")
	Settings.changed.connect(_apply_settings)
	_apply_settings()
	_log("world ready")

func _log(what: String) -> void:
	if G.test_mode != "":
		print("[world] %s @ %d ms" % [what, Time.get_ticks_msec() - _t0])

func _apply_settings() -> void:
	# +32 m compensates for half-chunk centre shift (128 m vs 64 m) so full-detail reach never shrinks.
	var lod := 262.0 + 60.0 * int(Settings.get_v("view_distance"))
	for m in _chunks_hi:
		m.visibility_range_end = lod
	for m in _chunks_lo:
		m.visibility_range_begin = lod
	if water_mat:
		var full := int(Settings.get_v("water_quality")) > 0
		water_mat.set_shader_parameter("ripple", 1.0 if full else 0.6)
		water_mat.set_shader_parameter("shore_trees", full)

# ----------------------------------------------------------------- terrain
func _add_chunk(cx: int, cz: int) -> void:
	var center := Vector3((cx + 0.5) * CHUNK_SIZE - TerrainData.HALF, 0.0, (cz + 0.5) * CHUNK_SIZE - TerrainData.HALF)
	for step in [1, 4]:
		var mi := MeshInstance3D.new()
		mi.mesh = _chunk_mesh(cx, cz, step)
		mi.material_override = terrain_mat
		mi.position = center
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(mi)
		if step == 1:
			_chunks_hi.append(mi)
		else:
			_chunks_lo.append(mi)

func _chunk_mesh(cx: int, cz: int, step: int) -> ArrayMesh:
	var q := CHUNK_Q / step
	var vn := q + 1
	var gx0 := cx * CHUNK_Q
	var gz0 := cz * CHUNK_Q
	var cell := TerrainData.CELL
	var half := CHUNK_Q * cell * 0.5
	var n := TerrainData.N
	var hts := data.heights
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	verts.resize(vn * vn)
	norms.resize(vn * vn)
	var span_2 := 2.0 * cell
	for j in vn:
		var gz := gz0 + j * step
		var row := gz * n + gx0
		var row_u := maxi(gz - 1, 0) * n + gx0
		var row_d := mini(gz + 1, n - 1) * n + gx0
		var lz := j * step * cell - half
		for i in vn:
			var gx := gx0 + i * step
			var idx := j * vn + i
			verts[idx] = Vector3(i * step * cell - half, hts[row + i * step], lz)
			var hl := hts[gz * n + maxi(gx - 1, 0)]
			var hr := hts[gz * n + mini(gx + 1, n - 1)]
			var hu := hts[row_u + i * step]
			var hd := hts[row_d + i * step]
			norms[idx] = Vector3(hl - hr, span_2, hu - hd).normalized()
	var indices := PackedInt32Array()
	indices.resize(q * q * 6)
	var k := 0
	for j in q:
		for i in q:
			var a := j * vn + i
			indices[k] = a
			indices[k + 1] = a + 1
			indices[k + 2] = a + vn + 1
			indices[k + 3] = a
			indices[k + 4] = a + vn + 1
			indices[k + 5] = a + vn
			k += 6
	# skirts hide the cracks between detail levels (deep ones seal the world edge)
	for side in 4:
		var deep := (side == 0 and cz == 0) or (side == 1 and cz == CHUNKS - 1) or (side == 2 and cx == 0) or (side == 3 and cx == CHUNKS - 1)
		var drop := 40.0 if deep else 1.2 + 1.6 * step
		var border := PackedInt32Array()
		for i in vn:
			match side:
				0: border.append(i)
				1: border.append(q * vn + i)
				2: border.append(i * vn)
				3: border.append(i * vn + q)
		var base := verts.size()
		for b in border:
			verts.append(verts[b] - Vector3(0, drop, 0))
			norms.append(norms[b])
		for i in q:
			var b0 := border[i]
			var b1 := border[i + 1]
			var l0 := base + i
			var l1 := base + i + 1
			indices.append_array(PackedInt32Array([b0, b1, l1, b0, l1, l0, b0, l1, b1, b0, l0, l1]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh

func _build_far_ring() -> void:
	# Non-uniform radially graded grid: ~16-20 m spacing near the valley & inner foothills,
	# smoothly stretching to ~39 m at +-2450 m for crisp, natural peak silhouettes without facets.
	# Split into 8 perimeter sectors under Node3D("FarMountains") so off-screen ranges frustum-cull.
	const INNER_STEPS := 24     # 24 * 20 m = 480 m
	const OUTER_STEPS := 76     # 512 m .. 2450 m
	const HALF_N := INNER_STEPS + 2 + OUTER_STEPS   # 102
	const VN := HALF_N * 2 + 1                      # 205
	const INNER_I0 := HALF_N - INNER_STEPS          # 78 (-480 m)
	const INNER_I1 := HALF_N + INNER_STEPS          # 126 (+480 m)
	var coords := PackedFloat32Array()
	coords.resize(VN)
	coords[HALF_N] = 0.0
	for k in range(1, INNER_STEPS + 1):
		var d := float(k) * 20.0
		coords[HALF_N + k] = d
		coords[HALF_N - k] = -d
	coords[HALF_N + INNER_STEPS + 1] = 496.0
	coords[HALF_N - INNER_STEPS - 1] = -496.0
	coords[HALF_N + INNER_STEPS + 2] = 512.0
	coords[HALF_N - INNER_STEPS - 2] = -512.0
	for k in range(1, OUTER_STEPS + 1):
		var t := float(k) / float(OUTER_STEPS)
		var d := 512.0 + 960.0 * t + 978.0 * t * t
		coords[HALF_N + INNER_STEPS + 2 + k] = d
		coords[HALF_N - INNER_STEPS - 2 - k] = -d

	var hs := PackedFloat32Array()
	hs.resize(VN * VN)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize(VN * VN)
	norms.resize(VN * VN)
	cols.resize(VN * VN)

	# Only evaluate heights outside the hidden inner valley (keep a 1-ring halo for exact normals)
	for j in VN:
		var z := coords[j]
		var z_in := j > INNER_I0 + 1 and j < INNER_I1 - 1
		var row := j * VN
		for i in VN:
			if z_in and i > INNER_I0 + 1 and i < INNER_I1 - 1:
				continue
			hs[row + i] = data.height_fn(coords[i], z)

	for j in VN:
		var z := coords[j]
		var z_in := j > INNER_I0 and j < INNER_I1
		var row := j * VN
		var ju := maxi(j - 1, 0)
		var jd := mini(j + 1, VN - 1)
		var dz := coords[jd] - coords[ju]
		for i in VN:
			if z_in and i > INNER_I0 and i < INNER_I1:
				continue
			var x := coords[i]
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, VN - 1)
			var dx := coords[ir] - coords[il]
			var h := hs[row + i]
			var nrm := Vector3((hs[row + il] - hs[row + ir]) / dx, 1.0, (hs[ju * VN + i] - hs[jd * VN + i]) / dz).normalized()
			var f := (1.0 - smoothstep(100.0, 175.0, h)) * (1.0 - smoothstep(0.22, 0.42, 1.0 - nrm.y))
			f *= smoothstep(0.3, 0.55, data.n_forest.get_noise_2d(x, z) * 0.5 + 0.62)
			var edge := maxf(absf(x), absf(z))
			var sink := 0.0
			if edge <= 480.0:
				sink = 6.0
			elif edge < 512.0:
				sink = 6.0 * (512.0 - edge) / 32.0
			verts[row + i] = Vector3(x, h - sink, z)
			norms[row + i] = nrm
			cols[row + i] = Color(0, 0, f, 0)

	var root := Node3D.new()
	root.name = "FarMountains"
	add_child(root)
	var bands := [[0, INNER_I0], [INNER_I0, INNER_I1], [INNER_I1, VN - 1]]
	for bz in 3:
		var j0: int = bands[bz][0]
		var j1: int = bands[bz][1]
		var gh := j1 - j0 + 1
		for bx in 3:
			if bx == 1 and bz == 1:
				continue   # hidden under the detailed valley terrain
			var i0: int = bands[bx][0]
			var i1: int = bands[bx][1]
			var gw := i1 - i0 + 1
			var sv := PackedVector3Array()
			var sn := PackedVector3Array()
			var sc := PackedColorArray()
			sv.resize(gw * gh)
			sn.resize(gw * gh)
			sc.resize(gw * gh)
			for lj in gh:
				var src_row := (j0 + lj) * VN + i0
				var dst_row := lj * gw
				for li in gw:
					sv[dst_row + li] = verts[src_row + li]
					sn[dst_row + li] = norms[src_row + li]
					sc[dst_row + li] = cols[src_row + li]
			var idx := PackedInt32Array()
			idx.resize((gw - 1) * (gh - 1) * 6)
			var k := 0
			for lj in gh - 1:
				var r0 := lj * gw
				for li in gw - 1:
					var a := r0 + li
					idx[k] = a
					idx[k + 1] = a + 1
					idx[k + 2] = a + gw + 1
					idx[k + 3] = a
					idx[k + 4] = a + gw + 1
					idx[k + 5] = a + gw
					k += 6
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = sv
			arr[Mesh.ARRAY_NORMAL] = sn
			arr[Mesh.ARRAY_COLOR] = sc
			arr[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = far_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			root.add_child(mi)

func _build_water() -> void:
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://shaders/water.gdshader")
	water_mat.set_shader_parameter("depth_tex", depth_tex)
	water_mat.set_shader_parameter("noise_tex", noise_tex)
	water_mat.set_shader_parameter("skyline_tex", _skyline_texture())
	water_mat.set_shader_parameter("map_tex", map_tex)
	var root := Node3D.new()
	root.name = "Water"
	add_child(root)
	# Build tightly fitted 16 m grid meshes per lake so lakes frustum-cull away from water
	# and vertices are dense enough (16 m vs 128 m) for accurate vertex-level cloud shadows.
	const WSTEP := 8        # 8 terrain cells = 16 m per water quad
	var n := TerrainData.N
	var gw := (n - 1) / WSTEP   # 64
	var cell_m := TerrainData.CELL * WSTEP
	var hts := data.heights
	var wet := PackedByteArray()
	wet.resize(gw * gw)
	for j in n:
		var row := j * n
		var cz := mini(j >> 3, gw - 1)
		var jb := (j & 7) == 0 and j < n - 1 and cz > 0
		for i in n:
			if hts[row + i] < 0.35:
				var cx := mini(i >> 3, gw - 1)
				wet[cz * gw + cx] = 1
				if (i & 7) == 0 and i < n - 1 and cx > 0:
					wet[cz * gw + cx - 1] = 1
				if jb:
					wet[(cz - 1) * gw + cx] = 1
	var lakes := data.lakes
	var ng := maxi(lakes.size(), 1)
	var groups: Array = []
	for _g in ng:
		groups.append(PackedInt32Array())
	for cz in gw:
		var wz := (cz + 0.5) * cell_m - TerrainData.HALF
		for cx in gw:
			if wet[cz * gw + cx] == 0:
				continue
			var wx := (cx + 0.5) * cell_m - TerrainData.HALF
			var best := 0
			if lakes.size() > 1:
				var best_d := INF
				for li in lakes.size():
					var L: Array = lakes[li]
					var dx: float = (wx - float(L[0])) / maxf(float(L[2]), 1.0)
					var dz: float = (wz - float(L[1])) / maxf(float(L[3]), 1.0)
					var d2 := dx * dx + dz * dz
					if d2 < best_d:
						best_d = d2
						best = li
			var grp: PackedInt32Array = groups[best]
			grp.append(cz * gw + cx)
			groups[best] = grp
	var vgrid := gw + 1
	for gi in ng:
		var cells: PackedInt32Array = groups[gi]
		if cells.is_empty():
			continue
		var vmap := PackedInt32Array()
		vmap.resize(vgrid * vgrid)
		vmap.fill(-1)
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var indices := PackedInt32Array()
		indices.resize(cells.size() * 6)
		var k := 0
		for cid in cells:
			var cx := cid % gw
			var cz := cid / gw
			var c_ids := [cz * vgrid + cx, cz * vgrid + cx + 1, (cz + 1) * vgrid + cx, (cz + 1) * vgrid + cx + 1]
			var vi := [0, 0, 0, 0]
			for ci in 4:
				var key: int = c_ids[ci]
				var idx := vmap[key]
				if idx < 0:
					idx = verts.size()
					vmap[key] = idx
					var vx := (key % vgrid) * cell_m - TerrainData.HALF
					var vz := (key / vgrid) * cell_m - TerrainData.HALF
					verts.append(Vector3(vx, 0.0, vz))
					norms.append(Vector3.UP)
				vi[ci] = idx
			indices[k] = vi[0]
			indices[k + 1] = vi[1]
			indices[k + 2] = vi[3]
			indices[k + 3] = vi[0]
			indices[k + 4] = vi[3]
			indices[k + 5] = vi[2]
			k += 6
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = norms
		arr[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = water_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		root.add_child(mi)

## How high the land stands above the horizon in every compass direction, seen
## from the big lake. The water shader mirrors the mountains from this instead
## of rendering the scene a second time.
func _skyline_texture() -> ImageTexture:
	var n := 256
	var bytes := PackedByteArray()
	bytes.resize(n)
	var c := Vector2(float(data.lakes[0][0]), float(data.lakes[0][1])) if not data.lakes.is_empty() else Vector2(40.0, 30.0)
	for i in n:
		var az := TAU * (float(i) + 0.5) / n - PI     # the shader looks this up with atan(x, z)
		var dirv := Vector2(sin(az), cos(az))
		var best := 0.0
		var d := 150.0
		while d < 2500.0:
			var h: float = data.height_fn(c.x + dirv.x * d, c.y + dirv.y * d)
			if h > 0.0:
				best = maxf(best, h / sqrt(d * d + h * h))
			d *= 1.07
		bytes[i] = int(clampf(best / 0.6, 0.0, 1.0) * 255.0)
	return ImageTexture.create_from_image(Image.create_from_data(n, 1, false, Image.FORMAT_L8, bytes))

## Top-down map of the walkable valley (+-450 m), north (-Z) up.
func make_map_image(size := 300) -> Image:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var n := TerrainData.N
	var hts := data.heights
	var frs := data.forest
	for y in size:
		var wz := ((float(y) + 0.5) / size - 0.5) * 900.0
		var gj := clampi(int((wz + TerrainData.HALF) / TerrainData.CELL), 1, n - 2)
		for x in size:
			var wx := ((float(x) + 0.5) / size - 0.5) * 900.0
			var gi := clampi(int((wx + TerrainData.HALF) / TerrainData.CELL), 1, n - 2)
			var k := gj * n + gi
			var h := hts[k]
			var col: Color
			if h < 0.0:
				col = Color(0.30, 0.47, 0.56).lerp(Color(0.17, 0.30, 0.42), clampf(-h / 5.0, 0.0, 1.0))
			else:
				var f := frs[k]
				var wet := 1.0 - smoothstep(0.9, 2.8, h)
				col = Color(0.62, 0.60, 0.36).lerp(Color(0.66, 0.52, 0.28), wet)
				col = col.lerp(Color(0.20, 0.34, 0.18), f * 0.9)
				col = col.lerp(Color(0.62, 0.60, 0.56), smoothstep(100.0, 170.0, h))
				var shade := clampf(1.0 + ((hts[k - 1] - hts[k + 1]) + (hts[k - n] - hts[k + n])) * 0.09, 0.62, 1.35)
				col = Color(col.r * shade, col.g * shade, col.b * shade)
				# contour lines every 10 m
				if absf(fposmod(h, 10.0) - 5.0) > 4.72:
					col = col.darkened(0.14)
			img.set_pixel(x, y, col)
	return img
