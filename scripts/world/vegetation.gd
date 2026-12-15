class_name Vegetation
extends Node3D
## Scatters trees, rocks and undergrowth as MultiMeshes on a chunk grid with
## two detail levels, streams ground cover around the camera, and answers
## "what solid thing is near here?" for collision and bullets.

const CHUNK := 64.0
const GRID := 16
const SPACING := 4.0
const OBST_CELL := 8.0
const COVER_CELL := 20.0
## The trees built from a solid part and foliage cards, each pictured for the distance.
const BIG := ["spruce", "spruce_b", "spruce_c", "pine", "birch"]

## name -> [lod0 mesh, lod1 mesh or null, far range scale, trunk radius, height]
var kinds := {}
var mat: ShaderMaterial
var grass_mat: ShaderMaterial
var card_mat: ShaderMaterial   ## boughs, needle clusters and leaf sprays (second surface of the big trees)
var _shadow_mat: ShaderMaterial
var _shadow_card_mat: ShaderMaterial
var _impostor_mat: ShaderMaterial
var _impostor_meshes: Array = []   ## [conical spruces card, broad-crowned pine/birch card]
var _impostor_info := {}           ## kind -> [group_idx, tile_u, float(kind_idx), y0, height]

var cover_meshes := {}
var obstacles := {}            ## Vector2i -> PackedFloat32Array [x, z, radius, top_y, kind] * n
var tree_count := 0
var _near: Array = []          ## [MultiMeshInstance3D]
var _far: Array = []
var _shadow: Array = []        ## distant stand-ins that cast big trees' shadows past near_sh_dist
var _shadow_near: Array = []   ## lean real-foliage shadow casters within near_sh_dist
var _shadow_meshes := {}
var _shadow_near_meshes := {}
var _single: Array = []        ## [mmi, range scale]
var _cover := {}               ## Vector2i -> Array[MultiMeshInstance3D]
var _cover_timer := 0.0
var _cover_queue: Array = []
var _cover_radius := -1.0
var _cover_density := -1.0
var focus := Vector3.ZERO      ## camera position driving ground-cover streaming
var data: TerrainData
var _world: World
## Crown radius (m, at scale 1) of the kinds that shade the ground and drop litter, and
## whether that litter is leaves (birch) or needles.
const CROWN := {"spruce": [2.0, false], "spruce_b": [1.5, false], "spruce_c": [1.8, false],
	"pine": [2.4, false], "birch": [1.9, true], "sapling": [0.7, false]}
var _litter := PackedFloat32Array()  ## TerrainData grid x 3: under a crown, leaves, needles
## Birch crowns for the falling leaves: Vector2i(32 m cell) -> [x, crown centre y, z, radius] * n
var birch_crowns := {}

func build(world: World) -> void:
	data = world.data
	_world = world
	_litter.resize(TerrainData.N * TerrainData.N * 3)
	_litter.fill(0.0)
	mat = ShaderMaterial.new()
	mat.shader = load("res://shaders/foliage.gdshader")
	mat.set_shader_parameter("noise_tex", world.noise_tex)
	grass_mat = ShaderMaterial.new()
	grass_mat.shader = load("res://shaders/grass.gdshader")
	grass_mat.set_shader_parameter("gust_tex", world.noise_tex)
	card_mat = ShaderMaterial.new()
	card_mat.shader = load("res://shaders/foliage_card.gdshader")
	card_mat.set_shader_parameter("card_tex", FloraTextures.atlas())
	_shadow_mat = ShaderMaterial.new()
	_shadow_mat.shader = load("res://shaders/shadow_tree.gdshader")
	_shadow_card_mat = ShaderMaterial.new()
	_shadow_card_mat.shader = load("res://shaders/shadow_card.gdshader")
	_shadow_card_mat.set_shader_parameter("card_tex", FloraTextures.atlas())
	kinds = {
		"spruce": [FloraMeshes.spruce(0, 11, 0), FloraMeshes.spruce(1, 11, 0), 1.0, 0.25, 12.0],
		"spruce_b": [FloraMeshes.spruce(0, 17, 1), FloraMeshes.spruce(1, 17, 1), 1.0, 0.25, 12.0],
		"spruce_c": [FloraMeshes.spruce(0, 23, 2), FloraMeshes.spruce(1, 23, 2), 1.0, 0.25, 13.0],
		"pine": [FloraMeshes.pine(0), FloraMeshes.pine(1), 1.0, 0.27, 12.5],
		"birch": [FloraMeshes.birch(0), FloraMeshes.birch(1), 1.0, 0.17, 9.0],
		"snag": [FloraMeshes.snag(0), FloraMeshes.snag(1), 0.7, 0.24, 7.0],
		"sapling": [FloraMeshes.sapling(), null, 0.34, 0.0, 0.0],
		"bush": [FloraMeshes.juniper(), null, 0.3, 0.0, 0.0],
		"bush_b": [FloraMeshes.dwarf_birch(), null, 0.3, 0.0, 0.0],
		"rock": [FloraMeshes.rock(71, 2), FloraMeshes.rock(71, 1), 0.6, 0.95, 0.9],
		"log": [FloraMeshes.log_mesh(), null, 0.28, 0.0, 0.0],
	}
	# the big trees carry their own materials: solid wood first, then the foliage cards
	if G.args.has("plainnear"):      # dev: the old all-solid models up close, for timing comparisons
		for sk in ["spruce", "spruce_b", "spruce_c"]:
			kinds[sk][0] = FloraMeshes._plain_spruce(0)
		kinds["pine"][0] = FloraMeshes._plain_pine(0)
		kinds["birch"][0] = FloraMeshes._plain_birch(0)
	# boulders: their own surface shader; a smooth model up close, a coarser one further out
	var rock_mat := ShaderMaterial.new()
	rock_mat.shader = load("res://shaders/rock.gdshader")
	rock_mat.set_shader_parameter("noise_tex", WorldUtil.noise_texture(256, 4713, [0.045, 0.09, 0.07]))
	for m: ArrayMesh in [kinds["rock"][0], kinds["rock"][1]]:
		m.surface_set_material(0, rock_mat)
	var birch_mat: ShaderMaterial = mat.duplicate()
	birch_mat.set_shader_parameter("birch_bark", 1.0)
	var spruce_mat: ShaderMaterial = mat.duplicate()
	spruce_mat.set_shader_parameter("bark_kind", 2.0)
	var pine_mat: ShaderMaterial = mat.duplicate()
	pine_mat.set_shader_parameter("bark_kind", 3.0)
	var wood_mats := {"birch": birch_mat, "pine": pine_mat, "spruce": spruce_mat, "spruce_b": spruce_mat, "spruce_c": spruce_mat}
	# the young spruces are built the same way, without a far model of their own
	var young: ArrayMesh = kinds["sapling"][0]
	young.surface_set_material(0, mat)
	young.surface_set_material(1, card_mat)
	# so are the bushes: juniper and dwarf birch, twigs and leaf cards
	for bk in ["bush", "bush_b"]:
		var bm: ArrayMesh = kinds[bk][0]
		bm.surface_set_material(0, mat)
		bm.surface_set_material(1, card_mat)
	for kind in BIG:
		var near: ArrayMesh = kinds[kind][0]
		near.surface_set_material(0, wood_mats.get(kind, mat))
		if near.get_surface_count() > 1:
			near.surface_set_material(1, card_mat)
		# distant shadows use the plain solid stand-in; close shadows use a lean shadow-only
		# copy of the real tree mesh (dappled boughs/leaves, zero fog/cloud/bark work).
		_shadow_meshes[kind] = kinds[kind][1]
		_shadow_near_meshes[kind] = _make_shadow_near_mesh(near)
	for sk in ["sapling", "bush", "bush_b", "log"]:
		_shadow_near_meshes[sk] = _make_shadow_near_mesh(kinds[sk][0])
	# distant trees: one card each, showing a picture of the full model
	var big: Array = BIG
	var near_meshes := {}
	for kind in big:
		near_meshes[kind] = kinds[kind][0]
	var pics: Dictionary = {} if G.args.has("noimpostors") else await Impostors.bake(self, big, near_meshes, FloraTextures.atlas())
	_impostor_meshes.clear()
	_impostor_info.clear()
	if not pics.is_empty():
		var atlas_tex: Texture2D = pics["texture"]
		var all_cuts := PackedFloat32Array()
		all_cuts.resize(60)
		all_cuts.fill(0.5)
		for ki in big.size():
			var kind: String = big[ki]
			var cuts: PackedFloat32Array = pics["kinds"][kind]["cuts"]
			for l in mini(cuts.size(), 12):
				all_cuts[ki * 12 + l] = cuts[l]
		_impostor_mat = ShaderMaterial.new()
		_impostor_mat.shader = load("res://shaders/impostor.gdshader")
		_impostor_mat.set_shader_parameter("atlas", atlas_tex)
		_impostor_mat.set_shader_parameter("atlas_size", Vector2(atlas_tex.get_width(), atlas_tex.get_height()))
		_impostor_mat.set_shader_parameter("tile_w", pics["tile_w"])
		_impostor_mat.set_shader_parameter("lod_cut", all_cuts)
		# Batch distant impostors into two silhouette classes per chunk (spruces vs pine+birch)
		# while keeping tight outlines and exact per-species mip cut-offs via INSTANCE_CUSTOM.
		var groups := [["spruce", "spruce_b", "spruce_c"], ["pine", "birch"]]
		for gi in groups.size():
			var merged := PackedFloat32Array()
			for kind in groups[gi]:
				var ol: PackedFloat32Array = pics["kinds"][kind]["outline"]
				if merged.is_empty():
					merged = ol.duplicate()
				else:
					for r in mini(merged.size(), ol.size()):
						merged[r] = maxf(merged[r], ol[r])
			var card := Impostors.card_mesh(0.0, 1.0, merged)
			card.surface_set_material(0, _impostor_mat)
			_impostor_meshes.append(card)
			for kind in groups[gi]:
				var ki := big.find(kind)
				var info: Dictionary = pics["kinds"][kind]
				_impostor_info[kind] = [gi, float(info["tile_u"]), float(ki), float(info["y0"]), float(info["height"])]
				kinds[kind][1] = card
	elif G.test_mode != "":
		print("[flora] no pictures of distant trees: using the plain models")
	cover_meshes = {
		"grass": FloraMeshes.grass_tuft(),
		"fern": FloraMeshes.fern(),
		"shrub": FloraMeshes.shrub(),
		"reed": FloraMeshes.reed(),
	}
	var super_single := {}   # Vector2i(cx>>1, cz>>1) -> { kind -> Array[[Transform3D, Color]] }
	for cz in GRID:
		for cx in GRID:
			_build_chunk(cx, cz, super_single)
		world.progress.emit(0.62 + 0.33 * (cz + 1) / GRID, "Planting spruce and birch")
		await get_tree().process_frame
	for skey in super_single:
		var scenter := Vector3((skey.x + 0.5) * CHUNK * 2.0 - TerrainData.HALF, 0.0, (skey.y + 0.5) * CHUNK * 2.0 - TerrainData.HALF)
		var skinds: Dictionary = super_single[skey]
		for kind in skinds:
			_spawn_multimesh(kind, skinds[kind], scenter, true, true, CHUNK * 2.0)
	_bake_litter()
	Settings.changed.connect(_apply_settings)
	_apply_settings()
	if G.test_mode != "":
		print("[flora] trees=%d near_mmi=%d far_mmi=%d single=%d" % [tree_count, _near.size(), _far.size(), _single.size()])

func _apply_settings() -> void:
	var lod := Settings.tree_lod_distance()
	var view := Settings.view_range()
	for m in _near:
		m.visibility_range_end = lod
		m.visibility_range_end_margin = 6.0
	for m in _far:
		m.visibility_range_begin = lod
		m.visibility_range_begin_margin = 6.0
		m.visibility_range_end = maxf(view * float(m.get_meta("range", 1.0)), lod + 20.0)
	for e in _single:
		# +32 m compensates for 128 m super-chunk centre offset so visibility never shrinks.
		e[0].visibility_range_end = maxf(view * e[1], 70.0) + 32.0
	var sh: int = clampi(int(Settings.get_v("shadows")), 0, 3)
	if _world and _world.terrain_mat:
		# beyond the sun's shadow map the ground stands in for the trees' shadows itself
		_world.terrain_mat.set_shader_parameter("shadow_reach", [1.0, 55.0, 95.0, 160.0][sh])
	var shadows: bool = sh > 0 and not G.args.has("noshadowtrees")
	# Real dappled foliage shadows on matching 64 m chunks within near_sh_dist (margin = 0
	# guarantees an exact gap-free handoff to solid stand-ins beyond near_sh_dist).
	var real_near: bool = shadows and sh >= 2
	var near_sh_dist := minf(22.0 if sh == 2 else 30.0, lod)
	var on := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var off := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh_end: float = [0.0, 55.0, 95.0, 160.0][sh] + 55.0
	for m in _far:
		m.cast_shadow = on if (shadows and sh >= 2 and not m.has_meta("stand_in")) else off
	for m in _near:
		m.cast_shadow = on if (shadows and not m.has_meta("stand_in")) else off
	for e in _single:
		(e[0] as MultiMeshInstance3D).cast_shadow = off
	for m in _shadow_near:
		m.visible = real_near
		m.visibility_range_end = (near_sh_dist + 4.0) if m.has_meta("single_shadow") else near_sh_dist
		m.visibility_range_end_margin = 0.0
	for m in _shadow:
		m.visible = shadows
		m.visibility_range_begin = near_sh_dist if real_near else 0.0
		m.visibility_range_begin_margin = 0.0
		m.visibility_range_end = sh_end
	var changed := not is_equal_approx(_cover_radius, Settings.grass_radius()) or not is_equal_approx(_cover_density, Settings.grass_density())
	_cover_radius = Settings.grass_radius()
	_cover_density = Settings.grass_density()
	grass_mat.set_shader_parameter("fade_start", _cover_radius * 0.62)
	grass_mat.set_shader_parameter("fade_end", _cover_radius * 0.98)
	if changed:
		for key in _cover.keys():
			_free_cover(key)

# ------------------------------------------------------------------ trees
func _build_chunk(cx: int, cz: int, super_single: Dictionary = {}) -> void:
	var x0 := cx * CHUNK - TerrainData.HALF
	var z0 := cz * CHUNK - TerrainData.HALF
	var center := Vector3(x0 + CHUNK * 0.5, 0.0, z0 + CHUNK * 0.5)
	var skey := Vector2i(cx >> 1, cz >> 1)
	var scenter := Vector3((skey.x + 0.5) * CHUNK * 2.0 - TerrainData.HALF, 0.0, (skey.y + 0.5) * CHUNK * 2.0 - TerrainData.HALF)
	var lists := {}
	var per := int(CHUNK / SPACING)
	for j in per:
		for i in per:
			var gx := cx * per + i
			var gz := cz * per + j
			var x := x0 + (i + G.hash2(gx, gz, 1)) * SPACING
			var z := z0 + (j + G.hash2(gx, gz, 2)) * SPACING
			if x * x + z * z > 505.0 * 505.0 or absf(x) > 508.0 or absf(z) > 508.0:
				continue
			var h := data.height(x, z)
			if h < 0.45 or data.in_clear_zone(x, z):
				continue
			var f := data.forest_at(x, z)
			var roll := G.hash2(gx, gz, 3)
			var r2 := G.hash2(gx, gz, 4)
			var r3 := G.hash2(gx, gz, 5)
			var kind := ""
			var scale := 1.0
			var excluded := data.in_exclusion(x, z)
			if roll < f * 0.78:
				var sp := data.species_at(x, z)
				var p_birch := 0.10 + 0.45 * (1.0 - smoothstep(1.5, 7.0, h)) + 0.30 * (1.0 - smoothstep(0.25, 0.7, f)) + 0.25 * smoothstep(0.55, 0.8, sp)
				var p_pine := 0.08 + 0.55 * smoothstep(22.0, 60.0, h) + 0.35 * smoothstep(0.5, 0.2, sp)
				if r2 < 0.025:
					kind = "snag"
				elif r2 < 0.025 + p_birch * 0.5:
					kind = "birch"
				elif r2 < 0.025 + p_birch * 0.5 + p_pine * 0.5:
					kind = "pine"
				else:
					# spruces in the light keep their boughs to the ground, the forest's edge
					# included; deep in dense forest most have lost the lower ones; narrow comb
					# spruces stand among them all
					kind = "spruce"
					var fr := G.hash2(gx, gz, 13)
					var deep := minf(minf(data.forest_at(x + 9.0, z), data.forest_at(x - 9.0, z)), minf(data.forest_at(x, z + 9.0), data.forest_at(x, z - 9.0)))
					if f > 0.55 and deep > 0.5 and fr < 0.65:
						kind = "spruce_c"
					elif fr < (0.55 if f > 0.3 else 0.25):
						kind = "spruce_b"
				scale = 0.72 + r3 * 0.62
				if h > 85.0:
					scale *= lerpf(1.0, 0.5, smoothstep(85.0, 150.0, h))
			elif not excluded and roll < f * 0.78 + 0.05 * f + 0.012:
				kind = "sapling"
				scale = 0.7 + r3 * 1.3
			elif roll < f * 0.83 + 0.012 + 0.03:
				if h > 1.2 and data.slope(x, z) < 0.35:
					# juniper in the woods and on dry ground, dwarf birch out in the open and on wet ground
					var juniper := G.hash2(gx, gz, 12) < lerpf(0.2, 0.75, f) - (0.25 if h < 2.5 else 0.0)
					kind = ("bush" if juniper else "bush_b") if r2 < 0.6 else ("log" if f > 0.3 else ("bush" if juniper else "bush_b"))
					scale = 0.7 + r3 * 0.8
			elif not excluded and roll > 0.985 - 0.02 * smoothstep(0.15, 0.4, data.slope(x, z)):
				kind = "rock"
				scale = 0.45 + r3 * r3 * 1.9
			elif not excluded and roll > 0.972 and h > 1.0 and h < 3.2 and f < 0.2:
				kind = "pine"          # stunted bog pines
				scale = 0.3 + r3 * 0.28
			elif not excluded and roll > 0.962 and f < 0.25 and h > 2.5 and h < 100.0 and data.slope(x, z) < 0.3:
				kind = "birch" if r2 < 0.55 else "pine"   # lone trees in the open
				scale = 0.75 + r3 * 0.5
			if kind == "":
				continue
			var yaw := G.hash2(gx, gz, 6) * TAU
			var tilt := Vector3((G.hash2(gx, gz, 7) - 0.5) * 0.09, yaw, (G.hash2(gx, gz, 8) - 0.5) * 0.09)
			var sy := scale * (0.9 + G.hash2(gx, gz, 9) * 0.25)
			var basis := Basis.from_euler(tilt).scaled(Vector3(scale, sy, scale))
			var obs_r := scale
			var obs_sy := sy
			var sink := 0.05
			if kind == "rock":
				tilt = Vector3((G.hash2(gx, gz, 7) - 0.5) * 0.5, yaw, (G.hash2(gx, gz, 8) - 0.5) * 0.3)
				obs_sy = scale * (0.7 + r2 * 0.5)
				var sz := scale * (0.8 + r3 * 0.4)
				basis = Basis.from_euler(tilt).scaled(Vector3(scale, obs_sy, sz))
				obs_r = (scale + sz) * 0.5
				sink = (0.28 + data.slope(x, z) * 0.55) * scale
			elif kind == "log":
				# lie along the terrain slope instead of sticking into mid-air on hillsides
				var gn := data.normal(x, z)
				var lf := Vector3(sin(yaw), 0.0, cos(yaw))
				lf = (lf - gn * lf.dot(gn)).normalized()
				var lx := gn.cross(lf).normalized()
				basis = Basis(lx, gn, lf).scaled(Vector3(scale, sy, scale))
				sink = 0.12 * scale
			var info: Array = kinds[kind]
			var single_kind: bool = info[1] == null
			var t := Transform3D(basis, Vector3(x, h - sink, z) - (scenter if single_kind else center))
			var b := 0.84 + G.hash2(gx, gz, 10) * 0.30
			var tint := Color(b, b * (0.95 + G.hash2(gx, gz, 11) * 0.1), b * 0.96)
			if kind == "birch":
				var w := G.hash2(gx, gz, 12)
				tint = Color(b, b * lerpf(0.86, 1.06, w), b * lerpf(0.8, 1.0, w))
			if single_kind:
				if not super_single.has(skey):
					super_single[skey] = {}
				var skinds: Dictionary = super_single[skey]
				if not skinds.has(kind):
					skinds[kind] = []
				skinds[kind].append([t, tint])
			else:
				if not lists.has(kind):
					lists[kind] = []
				lists[kind].append([t, tint])
			if CROWN.has(kind):
				_splat_litter(x, z, CROWN[kind][0] * scale, CROWN[kind][1])
			if kind == "birch":
				var cell := Vector2i(floori(x / 32.0), floori(z / 32.0))
				if not birch_crowns.has(cell):
					birch_crowns[cell] = PackedFloat32Array()
				var arr: PackedFloat32Array = birch_crowns[cell]
				arr.append_array(PackedFloat32Array([x, h + 6.0 * sy, z, 1.7 * scale]))
				birch_crowns[cell] = arr
			if info[3] > 0.0:
				_add_obstacle(x, z, info[3] * obs_r, h + info[4] * obs_sy - sink, 1.0 if kind == "rock" else 0.0)
				if kind != "rock":
					tree_count += 1
	var far_groups: Array = [[], []]
	var spruce_sh: Array = []   # [transform, xz_scale] merging spruce + spruce_b shadows
	for kind in lists:
		var items: Array = lists[kind]
		var batched_far: bool = _impostor_info.has(kind)
		var merged_sh: bool = kind == "spruce" or kind == "spruce_b"
		_spawn_multimesh(kind, items, center, not batched_far, not merged_sh)
		if batched_far:
			var g_info: Array = _impostor_info[kind]
			far_groups[int(g_info[0])].append([items, g_info])
		if merged_sh:
			var xz_s := 0.8 if kind == "spruce_b" else 1.0
			spruce_sh.append([items, xz_s])
	for gi in far_groups.size():
		if not far_groups[gi].is_empty():
			_spawn_far_impostors(gi, far_groups[gi], center)
	if not spruce_sh.is_empty():
		_spawn_shadow_batch(_shadow_meshes["spruce"], spruce_sh, center)

## Birch crowns within `radius` of `p`: [x, y, z, crown radius] * n.
func birches_near(p: Vector3, radius: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var c0 := Vector2i(floori((p.x - radius) / 32.0), floori((p.z - radius) / 32.0))
	var c1 := Vector2i(floori((p.x + radius) / 32.0), floori((p.z + radius) / 32.0))
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var arr: PackedFloat32Array = birch_crowns.get(Vector2i(cx, cz), PackedFloat32Array())
			for i in range(0, arr.size(), 4):
				var dx := arr[i] - p.x
				var dz := arr[i + 2] - p.z
				if dx * dx + dz * dz < radius * radius:
					out.append_array(arr.slice(i, i + 4))
	return out

## Mark the ground under a tree's crown (radius `r`) and the litter it drops round it,
## on the terrain map's grid: soft discs, merged as "either" so overlapping crowns saturate.
func _splat_litter(x: float, z: float, r: float, leaves: bool) -> void:
	var n := TerrainData.N
	var cell := TerrainData.CELL
	var cx := (x + TerrainData.HALF) / cell
	var cz := (z + TerrainData.HALF) / cell
	var rl := r * (1.6 if leaves else 1.15)          # leaves blow further than needles fall
	var rp := rl / cell
	for j in range(maxi(int(cz - rp), 0), mini(int(cz + rp) + 2, n)):
		for i in range(maxi(int(cx - rp), 0), mini(int(cx + rp) + 2, n)):
			var dx := (i - cx) * cell
			var dz := (j - cz) * cell
			var d := sqrt(dx * dx + dz * dz)
			if d >= rl:
				continue
			var o := (j * n + i) * 3
			var kl := 1.0 - d / rl
			kl = kl * kl * (3.0 - 2.0 * kl)
			var kc := clampf(1.0 - d / r, 0.0, 1.0)
			kc = kc * kc * (3.0 - 2.0 * kc)
			_litter[o] = 1.0 - (1.0 - _litter[o]) * (1.0 - kc * 0.85)
			var ch := o + (1 if leaves else 2)
			_litter[ch] = 1.0 - (1.0 - _litter[ch]) * (1.0 - kl * 0.8)

## Hand the ground its map of crowns and litter (see terrain.gdshaderinc).
func _bake_litter() -> void:
	var n := TerrainData.N
	var bytes := PackedByteArray()
	bytes.resize(n * n * 4)
	for k in n * n:
		bytes[k * 4] = int(_litter[k * 3] * 255.0)
		bytes[k * 4 + 1] = int(_litter[k * 3 + 1] * 255.0)
		bytes[k * 4 + 2] = int(_litter[k * 3 + 2] * 255.0)
		bytes[k * 4 + 3] = 255
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, bytes)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_world.terrain_mat.set_shader_parameter("litter_tex", tex)
	if _world.water_mat:
		_world.water_mat.set_shader_parameter("litter_tex", tex)      # the lakes mirror the shores' trees
	_litter = PackedFloat32Array()

func _spawn_multimesh(kind: String, items: Array, center: Vector3, spawn_far := true, spawn_shadow := true, span := CHUNK) -> void:
	var info: Array = kinds[kind]
	var count := items.size()
	var buf := PackedFloat32Array()
	buf.resize(count * 16)
	var y_min := INF
	var y_max := -INF
	for i in count:
		var t: Transform3D = items[i][0]
		var col: Color = items[i][1]
		var o := i * 16
		buf[o] = t.basis.x.x
		buf[o + 1] = t.basis.y.x
		buf[o + 2] = t.basis.z.x
		buf[o + 3] = t.origin.x
		buf[o + 4] = t.basis.x.y
		buf[o + 5] = t.basis.y.y
		buf[o + 6] = t.basis.z.y
		buf[o + 7] = t.origin.y
		buf[o + 8] = t.basis.x.z
		buf[o + 9] = t.basis.y.z
		buf[o + 10] = t.basis.z.z
		buf[o + 11] = t.origin.z
		buf[o + 12] = col.r
		buf[o + 13] = col.g
		buf[o + 14] = col.b
		buf[o + 15] = 1.0
		y_min = minf(y_min, t.origin.y)
		y_max = maxf(y_max, t.origin.y)
	var aabb := AABB(Vector3(-span * 0.5 - 4.0, y_min - 2.0, -span * 0.5 - 4.0), Vector3(span + 8.0, y_max - y_min + 22.0, span + 8.0))
	for lod in 2:
		if lod == 1 and not spawn_far:
			continue
		var mesh: Mesh = info[lod]
		if mesh == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = count
		mm.buffer = buf
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		if mesh.surface_get_material(0) == null:
			mmi.material_override = mat
		mmi.position = center
		mmi.custom_aabb = aabb
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(mmi)
		if _shadow_meshes.has(kind):
			mmi.set_meta("stand_in", true)
		if info[1] == null:
			_single.append([mmi, info[2]])
			if kind in ["bush", "bush_b", "log", "sapling"]:
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif lod == 0:
			_near.append(mmi)
		else:
			_far.append(mmi)
			if kind == "rock":
				mmi.set_meta("range", info[2])     # boulders fade out sooner than trees
	if spawn_shadow and _shadow_meshes.has(kind):
		_spawn_shadow_batch(_shadow_meshes[kind], [[items, 1.0]], center)
	if _shadow_near_meshes.has(kind):
		_spawn_shadow_near(kind, items, center, span)

func _make_shadow_near_mesh(src: ArrayMesh) -> ArrayMesh:
	var dup: ArrayMesh = src.duplicate()
	if dup.get_surface_count() > 0:
		dup.surface_set_material(0, _shadow_mat)
	if dup.get_surface_count() > 1:
		dup.surface_set_material(1, _shadow_card_mat)
	return dup

func _spawn_shadow_near(kind: String, items: Array, center: Vector3, span: float) -> void:
	# BIG trees stay on the exact 64 m chunk grid to match `_shadow` AABBs (zero gap/overlap
	# at the handoff distance). `_single` (128 m super-chunks, no stand-in) splits into 32 m
	# sub-chunks so undergrowth shadows cull tightly around the camera.
	var is_single := span > CHUNK * 1.5
	var sub_n := 4 if is_single else 1
	var sub_span := span / float(sub_n)
	var half := span * 0.5
	var buckets := {}
	for item in items:
		var t: Transform3D = item[0]
		var bx := clampi(int((t.origin.x + half) / sub_span), 0, sub_n - 1) if is_single else 0
		var bz := clampi(int((t.origin.z + half) / sub_span), 0, sub_n - 1) if is_single else 0
		var bkey := bz * sub_n + bx
		if not buckets.has(bkey):
			buckets[bkey] = []
		buckets[bkey].append(t)
	var mesh: ArrayMesh = _shadow_near_meshes[kind]
	var pad := 3.0 if is_single else 4.0
	for bkey in buckets:
		var list: Array = buckets[bkey]
		var bx: int = bkey % sub_n
		var bz: int = bkey / sub_n
		var offset := Vector3(-half + (bx + 0.5) * sub_span, 0.0, -half + (bz + 0.5) * sub_span) if is_single else Vector3.ZERO
		var total := list.size()
		var buf := PackedFloat32Array()
		buf.resize(total * 12)
		var y_min := INF
		var y_max := -INF
		for i in total:
			var t: Transform3D = list[i]
			var o := i * 12
			var ox := t.origin.x - offset.x
			var oy := t.origin.y
			var oz := t.origin.z - offset.z
			buf[o] = t.basis.x.x
			buf[o + 1] = t.basis.y.x
			buf[o + 2] = t.basis.z.x
			buf[o + 3] = ox
			buf[o + 4] = t.basis.x.y
			buf[o + 5] = t.basis.y.y
			buf[o + 6] = t.basis.z.y
			buf[o + 7] = oy
			buf[o + 8] = t.basis.x.z
			buf[o + 9] = t.basis.y.z
			buf[o + 10] = t.basis.z.z
			buf[o + 11] = oz
			y_min = minf(y_min, oy)
			y_max = maxf(y_max, oy)
		var smm := MultiMesh.new()
		smm.transform_format = MultiMesh.TRANSFORM_3D
		smm.mesh = mesh
		smm.instance_count = total
		smm.buffer = buf
		var caster := MultiMeshInstance3D.new()
		caster.multimesh = smm
		caster.position = center + offset
		caster.custom_aabb = AABB(Vector3(-sub_span * 0.5 - pad, y_min - 2.0, -sub_span * 0.5 - pad), Vector3(sub_span + pad * 2.0, y_max - y_min + 22.0, sub_span + pad * 2.0))
		caster.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		if is_single:
			caster.set_meta("single_shadow", true)
		add_child(caster)
		_shadow_near.append(caster)

func _spawn_far_impostors(group_idx: int, batches: Array, center: Vector3) -> void:
	var total := 0
	for b in batches:
		total += (b[0] as Array).size()
	var buf := PackedFloat32Array()
	buf.resize(total * 20)
	var y_min := INF
	var y_max := -INF
	var idx := 0
	for b in batches:
		var items: Array = b[0]
		var g_info: Array = b[1]
		var tu: float = g_info[1]
		var ki: float = g_info[2]
		var y0: float = g_info[3]
		var h_sp: float = g_info[4]
		for item in items:
			var t: Transform3D = item[0]
			var col: Color = item[1]
			var o := idx * 20
			buf[o] = t.basis.x.x
			buf[o + 1] = t.basis.y.x
			buf[o + 2] = t.basis.z.x
			buf[o + 3] = t.origin.x
			buf[o + 4] = t.basis.x.y
			buf[o + 5] = t.basis.y.y
			buf[o + 6] = t.basis.z.y
			buf[o + 7] = t.origin.y
			buf[o + 8] = t.basis.x.z
			buf[o + 9] = t.basis.y.z
			buf[o + 10] = t.basis.z.z
			buf[o + 11] = t.origin.z
			buf[o + 12] = col.r
			buf[o + 13] = col.g
			buf[o + 14] = col.b
			buf[o + 15] = 1.0
			buf[o + 16] = tu
			buf[o + 17] = ki
			buf[o + 18] = y0
			buf[o + 19] = h_sp
			y_min = minf(y_min, t.origin.y)
			y_max = maxf(y_max, t.origin.y)
			idx += 1
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _impostor_meshes[group_idx]
	mm.instance_count = total
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = center
	mmi.custom_aabb = AABB(Vector3(-CHUNK * 0.5 - 4.0, y_min - 2.0, -CHUNK * 0.5 - 4.0), Vector3(CHUNK + 8.0, y_max - y_min + 22.0, CHUNK + 8.0))
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.set_meta("stand_in", true)
	add_child(mmi)
	_far.append(mmi)

func _spawn_shadow_batch(mesh: Mesh, batches: Array, center: Vector3) -> void:
	var total := 0
	for b in batches:
		total += (b[0] as Array).size()
	var buf := PackedFloat32Array()
	buf.resize(total * 12)
	var y_min := INF
	var y_max := -INF
	var idx := 0
	for b in batches:
		var items: Array = b[0]
		var xz_s: float = b[1]
		for item in items:
			var t: Transform3D = item[0]
			var o := idx * 12
			buf[o] = t.basis.x.x * xz_s
			buf[o + 1] = t.basis.y.x
			buf[o + 2] = t.basis.z.x * xz_s
			buf[o + 3] = t.origin.x
			buf[o + 4] = t.basis.x.y * xz_s
			buf[o + 5] = t.basis.y.y
			buf[o + 6] = t.basis.z.y * xz_s
			buf[o + 7] = t.origin.y
			buf[o + 8] = t.basis.x.z * xz_s
			buf[o + 9] = t.basis.y.z
			buf[o + 10] = t.basis.z.z * xz_s
			buf[o + 11] = t.origin.z
			y_min = minf(y_min, t.origin.y)
			y_max = maxf(y_max, t.origin.y)
			idx += 1
	var smm := MultiMesh.new()
	smm.transform_format = MultiMesh.TRANSFORM_3D
	smm.mesh = mesh
	smm.instance_count = total
	smm.buffer = buf
	var caster := MultiMeshInstance3D.new()
	caster.multimesh = smm
	caster.material_override = _shadow_mat
	caster.position = center
	caster.custom_aabb = AABB(Vector3(-CHUNK * 0.5 - 4.0, y_min - 2.0, -CHUNK * 0.5 - 4.0), Vector3(CHUNK + 8.0, y_max - y_min + 22.0, CHUNK + 8.0))
	caster.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	add_child(caster)
	_shadow.append(caster)

# -------------------------------------------------------------- obstacles
func _add_obstacle(x: float, z: float, radius: float, top_y: float, kind: float) -> void:
	var key := Vector2i(floori(x / OBST_CELL), floori(z / OBST_CELL))
	if not obstacles.has(key):
		obstacles[key] = PackedFloat32Array()
	var arr: PackedFloat32Array = obstacles[key]
	arr.append_array(PackedFloat32Array([x, z, radius, top_y, kind]))
	obstacles[key] = arr

## Pushes a circle (pos.xz, radius) out of trunks and boulders; returns the corrected position.
func push_out(pos: Vector3, radius: float) -> Vector3:
	var kx := floori(pos.x / OBST_CELL)
	var kz := floori(pos.z / OBST_CELL)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(kx + dx, kz + dz)
			if not obstacles.has(key):
				continue
			var arr: PackedFloat32Array = obstacles[key]
			for i in range(0, arr.size(), 5):
				if pos.y > arr[i + 3]:
					continue
				var ox := pos.x - arr[i]
				var oz := pos.z - arr[i + 1]
				var rr := arr[i + 2] + radius
				var d2 := ox * ox + oz * oz
				if d2 < rr * rr and d2 > 0.00001:
					var d := sqrt(d2)
					pos.x = arr[i] + ox / d * rr
					pos.z = arr[i + 1] + oz / d * rr
	return pos

## Sum of repulsion from nearby obstacles (for animal steering).
func avoid_vector(pos: Vector3, reach: float) -> Vector2:
	var out := Vector2.ZERO
	var kx := floori(pos.x / OBST_CELL)
	var kz := floori(pos.z / OBST_CELL)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(kx + dx, kz + dz)
			if not obstacles.has(key):
				continue
			var arr: PackedFloat32Array = obstacles[key]
			for i in range(0, arr.size(), 5):
				var ox := pos.x - arr[i]
				var oz := pos.z - arr[i + 1]
				var rr := arr[i + 2] + reach
				var d2 := ox * ox + oz * oz
				if d2 < rr * rr and d2 > 0.0001:
					var d := sqrt(d2)
					out += Vector2(ox, oz) / d * (1.0 - d / rr)
	return out

## Test one obstacle grid cell against segment [from, from + d], updating state = [best_t, best_dict].
func _ray_cell(key: Vector2i, from: Vector3, d: Vector3, a: float, state: Array) -> void:
	if not obstacles.has(key):
		return
	var arr: PackedFloat32Array = obstacles[key]
	var best_t: float = state[0]
	for i in range(0, arr.size(), 5):
		var ox := arr[i]
		var oz := arr[i + 1]
		var r := arr[i + 2]
		var top_y := arr[i + 3]
		var fx := from.x - ox
		var fz := from.z - oz
		var t0 := 0.0
		var t1 := 1.0
		if a < 1e-9:
			if fx * fx + fz * fz > r * r:
				continue
		else:
			var b := 2.0 * (fx * d.x + fz * d.z)
			var c := fx * fx + fz * fz - r * r
			var disc := b * b - 4.0 * a * c
			if disc < 0.0:
				continue
			var s := sqrt(disc)
			var t_in := (-b - s) / (2.0 * a)
			var t_out := (-b + s) / (2.0 * a)
			if t_out < 0.0 or t_in > 1.0:
				continue
			t0 = maxf(t_in, 0.0)
			t1 = minf(t_out, 1.0)
		if t0 >= best_t:
			continue
		var y0 := from.y + d.y * t0
		var kind := "rock" if arr[i + 4] > 0.5 else "wood"
		if y0 <= top_y:
			best_t = t0
			var p := from + d * t0
			var nrm := Vector3(p.x - ox, 0.0, p.z - oz)
			nrm = nrm.normalized() if nrm.length_squared() > 1e-8 else Vector3.UP
			state[0] = best_t
			state[1] = {"pos": p, "normal": nrm, "kind": kind}
		elif d.y < -1e-6:
			var t_cap := (top_y - from.y) / d.y
			if t_cap >= t0 and t_cap <= t1 and t_cap < best_t:
				best_t = t_cap
				state[0] = best_t
				state[1] = {"pos": from + d * t_cap, "normal": Vector3.UP, "kind": kind}

## Segment vs trunks/boulders. Returns {pos, normal, kind} for the first hit, or {}.
func ray(from: Vector3, to: Vector3) -> Dictionary:
	const PAD := 3.2   # exceeds maximum boulder radius (~2.5 m)
	var d := to - from
	var a := d.x * d.x + d.z * d.z
	var state := [2.0, {}]
	if a < 1e-9:
		var kx0 := floori((from.x - PAD) / OBST_CELL)
		var kx1 := floori((from.x + PAD) / OBST_CELL)
		var kz0 := floori((from.z - PAD) / OBST_CELL)
		var kz1 := floori((from.z + PAD) / OBST_CELL)
		for kz in range(kz0, kz1 + 1):
			for kx in range(kx0, kx1 + 1):
				_ray_cell(Vector2i(kx, kz), from, d, a, state)
		return state[1]
	if absf(d.x) >= absf(d.z):
		var sx := 1 if d.x >= 0.0 else -1
		var kx0 := floori((from.x - sx * PAD) / OBST_CELL)
		var kx1 := floori((to.x + sx * PAD) / OBST_CELL)
		var kx := kx0
		while true:
			var x_lo := kx * OBST_CELL - PAD
			var x_hi := (kx + 1) * OBST_CELL + PAD
			var t_lo := ((x_lo if sx > 0 else x_hi) - from.x) / d.x
			var t_hi := ((x_hi if sx > 0 else x_lo) - from.x) / d.x
			t_lo = maxf(t_lo, 0.0)
			t_hi = minf(t_hi, 1.0)
			if t_lo >= float(state[0]):
				break
			if t_lo <= t_hi:
				var za := from.z + d.z * t_lo
				var zb := from.z + d.z * t_hi
				var kz0 := floori((minf(za, zb) - PAD) / OBST_CELL)
				var kz1 := floori((maxf(za, zb) + PAD) / OBST_CELL)
				for kz in range(kz0, kz1 + 1):
					_ray_cell(Vector2i(kx, kz), from, d, a, state)
			if kx == kx1:
				break
			kx += sx
	else:
		var sz := 1 if d.z >= 0.0 else -1
		var kz0 := floori((from.z - sz * PAD) / OBST_CELL)
		var kz1 := floori((to.z + sz * PAD) / OBST_CELL)
		var kz := kz0
		while true:
			var z_lo := kz * OBST_CELL - PAD
			var z_hi := (kz + 1) * OBST_CELL + PAD
			var t_lo := ((z_lo if sz > 0 else z_hi) - from.z) / d.z
			var t_hi := ((z_hi if sz > 0 else z_lo) - from.z) / d.z
			t_lo = maxf(t_lo, 0.0)
			t_hi = minf(t_hi, 1.0)
			if t_lo >= float(state[0]):
				break
			if t_lo <= t_hi:
				var xa := from.x + d.x * t_lo
				var xb := from.x + d.x * t_hi
				var kx0 := floori((minf(xa, xb) - PAD) / OBST_CELL)
				var kx1 := floori((maxf(xa, xb) + PAD) / OBST_CELL)
				for kx in range(kx0, kx1 + 1):
					_ray_cell(Vector2i(kx, kz), from, d, a, state)
			if kz == kz1:
				break
			kz += sz
	return state[1]

# ----------------------------------------------------------- ground cover
func _process(dt: float) -> void:
	if data == null or not data.ready:
		return
	_cover_timer -= dt
	if _cover_timer <= 0.0:
		_cover_timer = 0.2
		_update_cover_set()
	if not _cover_queue.is_empty():
		var key: Vector2i = _cover_queue.pop_front()
		if not _cover.has(key):
			_build_cover(key)

func _update_cover_set() -> void:
	var r := _cover_radius
	var pc := Vector2(focus.x, focus.z)
	for key in _cover.keys():
		var c := (Vector2(key) + Vector2(0.5, 0.5)) * COVER_CELL
		if r <= 0.0 or c.distance_to(pc) > r + COVER_CELL * 1.6:
			_free_cover(key)
	if r <= 0.0:
		_cover_queue.clear()
		return
	var kx := floori(focus.x / COVER_CELL)
	var kz := floori(focus.z / COVER_CELL)
	var span := int(ceil(r / COVER_CELL)) + 1
	var want: Array = []
	for dz in range(-span, span + 1):
		for dx in range(-span, span + 1):
			var key := Vector2i(kx + dx, kz + dz)
			if _cover.has(key):
				continue
			var c := (Vector2(key) + Vector2(0.5, 0.5)) * COVER_CELL
			var d := c.distance_to(pc)
			if d < r + COVER_CELL * 0.75:
				want.append([d, key])
	want.sort_custom(func(a, b): return a[0] < b[0])
	_cover_queue.clear()
	for w in want:
		_cover_queue.append(w[1])

## Drop the ground cover around `pos` so it grows again (e.g. round a new building).
func clear_cover_near(pos: Vector3, radius: float) -> void:
	for key in _cover.keys():
		var c := (Vector2(key) + Vector2(0.5, 0.5)) * COVER_CELL
		if c.distance_to(Vector2(pos.x, pos.z)) < radius + COVER_CELL:
			_free_cover(key)

func _free_cover(key: Vector2i) -> void:
	for n in _cover[key]:
		n.queue_free()
	_cover.erase(key)

func _build_cover(key: Vector2i) -> void:
	var x0 := key.x * COVER_CELL
	var z0 := key.y * COVER_CELL
	var center := Vector3(x0 + COVER_CELL * 0.5, 0.0, z0 + COVER_CELL * 0.5)
	var step := 0.8
	var per := int(COVER_CELL / step)
	var cap := per * per * 16
	# Keep each PackedFloat32Array in its own local variable during population (refcount == 1)
	# so writes happen in-place with zero copy-on-write reallocations.
	var b0 := PackedFloat32Array()
	var b1 := PackedFloat32Array()
	var b2 := PackedFloat32Array()
	var b3 := PackedFloat32Array()
	b0.resize(cap)
	b1.resize(cap)
	b2.resize(cap)
	b3.resize(cap)
	var n0 := 0
	var n1 := 0
	var n2 := 0
	var n3 := 0
	var y_min := INF
	var y_max := -INF
	var st: Structures = G.world.structures if G.world else null
	var inv_dens := 1.0 / maxf(_cover_density, 0.01)
	for j in per:
		for i in per:
			var gx := key.x * per + i
			var gz := key.y * per + j
			var x := x0 + (i + G.hash2(gx, gz, 21)) * step
			var z := z0 + (j + G.hash2(gx, gz, 22)) * step
			if absf(x) > 505.0 or absf(z) > 505.0:
				continue
			if st and st.covers(x, z):
				continue
			var h := data.height(x, z)
			if h < -0.45:
				continue
			var roll := G.hash2(gx, gz, 23)
			if roll > _cover_density:
				continue
			roll *= inv_dens
			var f := data.forest_at(x, z)
			var ki := -1
			var s := 0.8 + G.hash2(gx, gz, 24) * 0.7
			var col := Color.WHITE
			if h < 0.3:
				if roll < 0.5:
					ki = 3
					col = Color(0.42, 0.44, 0.17).lerp(Color(0.58, 0.47, 0.2), G.hash2(gx, gz, 25))
			else:
				var sl := data.slope(x, z)
				if sl > 0.3:
					continue
				var patch := data.patch_at(x, z)
				var wet := 1.0 - smoothstep(0.9, 2.6, h)
				var p_grass := lerpf(0.72, 0.16, f) + wet * 0.2
				var p_fern := 0.07 * smoothstep(0.3, 0.7, f)
				var p_shrub := 0.06 + 0.2 * f + 0.2 * smoothstep(0.6, 0.8, patch) * (1.0 - wet)
				if roll < p_grass:
					ki = 0
					var g := data.ground_color(x, z)
					var gv := 0.85 + G.hash2(gx, gz, 25) * 0.35
					col = Color((g.r * 1.5 + 0.05) * gv, (g.g * 1.5 + 0.05) * gv, (g.b * 1.3 + 0.02) * gv)
					s *= 1.0 + wet * 0.6
				elif roll < p_grass + p_fern:
					ki = 1
					col = Color(0.36, 0.27, 0.09).lerp(Color(0.17, 0.25, 0.07), G.hash2(gx, gz, 25))
					s *= 0.9
				elif roll < p_grass + p_fern + p_shrub:
					ki = 2
					col = Color(0.40, 0.09, 0.07).lerp(Color(0.15, 0.24, 0.07), G.hash2(gx, gz, 25))
					if patch > 0.7:
						col = col.lerp(Color(0.30, 0.13, 0.22), 0.5)
					s *= 0.95
			if ki < 0:
				continue
			var yaw := G.hash2(gx, gz, 26) * TAU
			var cs := cos(yaw) * s
			var sn := sin(yaw) * s
			var sy := s * (0.85 + G.hash2(gx, gz, 27) * 0.4)
			var lx := x - center.x
			var lz := z - center.z
			var o: int
			match ki:
				0:
					o = n0 * 16
					n0 += 1
					b0[o] = cs; b0[o + 1] = 0.0; b0[o + 2] = sn; b0[o + 3] = lx
					b0[o + 4] = 0.0; b0[o + 5] = sy; b0[o + 6] = 0.0; b0[o + 7] = h
					b0[o + 8] = -sn; b0[o + 9] = 0.0; b0[o + 10] = cs; b0[o + 11] = lz
					b0[o + 12] = col.r; b0[o + 13] = col.g; b0[o + 14] = col.b; b0[o + 15] = 1.0
				1:
					o = n1 * 16
					n1 += 1
					b1[o] = cs; b1[o + 1] = 0.0; b1[o + 2] = sn; b1[o + 3] = lx
					b1[o + 4] = 0.0; b1[o + 5] = sy; b1[o + 6] = 0.0; b1[o + 7] = h
					b1[o + 8] = -sn; b1[o + 9] = 0.0; b1[o + 10] = cs; b1[o + 11] = lz
					b1[o + 12] = col.r; b1[o + 13] = col.g; b1[o + 14] = col.b; b1[o + 15] = 1.0
				2:
					o = n2 * 16
					n2 += 1
					b2[o] = cs; b2[o + 1] = 0.0; b2[o + 2] = sn; b2[o + 3] = lx
					b2[o + 4] = 0.0; b2[o + 5] = sy; b2[o + 6] = 0.0; b2[o + 7] = h
					b2[o + 8] = -sn; b2[o + 9] = 0.0; b2[o + 10] = cs; b2[o + 11] = lz
					b2[o + 12] = col.r; b2[o + 13] = col.g; b2[o + 14] = col.b; b2[o + 15] = 1.0
				3:
					o = n3 * 16
					n3 += 1
					b3[o] = cs; b3[o + 1] = 0.0; b3[o + 2] = sn; b3[o + 3] = lx
					b3[o + 4] = 0.0; b3[o + 5] = sy; b3[o + 6] = 0.0; b3[o + 7] = h
					b3[o + 8] = -sn; b3[o + 9] = 0.0; b3[o + 10] = cs; b3[o + 11] = lz
					b3[o + 12] = col.r; b3[o + 13] = col.g; b3[o + 14] = col.b; b3[o + 15] = 1.0
			y_min = minf(y_min, h)
			y_max = maxf(y_max, h)
	var nodes: Array = []
	var cover_aabb := AABB(Vector3(-COVER_CELL * 0.5 - 1.0, y_min - 1.0, -COVER_CELL * 0.5 - 1.0), Vector3(COVER_CELL + 2.0, y_max - y_min + 4.0, COVER_CELL + 2.0))
	var spec := [["grass", b0, n0], ["fern", b1, n1], ["shrub", b2, n2], ["reed", b3, n3]]
	for entry in spec:
		var cnt: int = entry[2]
		if cnt == 0:
			continue
		var buf: PackedFloat32Array = entry[1]
		buf.resize(cnt * 16)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = cover_meshes[entry[0]]
		mm.instance_count = cnt
		mm.buffer = buf
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = grass_mat
		mmi.position = center
		mmi.custom_aabb = cover_aabb
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(mmi)
		nodes.append(mmi)
	_cover[key] = nodes
