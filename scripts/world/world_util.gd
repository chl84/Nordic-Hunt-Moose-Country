class_name WorldUtil
extends RefCounted
## Shared procedural texture helpers.

static var _cache := {}

static func clear_cache() -> void:
	_cache.clear()

## Seamless RGB noise texture: three independent fBm channels.
static func noise_texture(size: int, seed_v: int, freqs: Array = [0.012, 0.02, 0.016], cache := true) -> ImageTexture:
	var key := "%d_%d_%s" % [size, seed_v, str(freqs)]
	if cache and _cache.has(key):
		return _cache[key]
	var chans: Array[PackedByteArray] = []
	for k in 3:
		var nz := FastNoiseLite.new()
		nz.seed = seed_v + k * 101
		nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		nz.frequency = freqs[k]
		nz.fractal_type = FastNoiseLite.FRACTAL_FBM
		nz.fractal_octaves = 4
		var img := nz.get_seamless_image(size, size, false, false, 0.25, true)
		img.convert(Image.FORMAT_L8)
		chans.append(img.get_data())
	var out := PackedByteArray()
	out.resize(size * size * 4)
	var c0 := chans[0]
	var c1 := chans[1]
	var c2 := chans[2]
	for i in size * size:
		var o := i * 4
		out[o] = c0[i]
		out[o + 1] = c1[i]
		out[o + 2] = c2[i]
		out[o + 3] = 255
	var rgba := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, out)
	rgba.generate_mipmaps()
	var tex := ImageTexture.create_from_image(rgba)
	if cache:
		_cache[key] = tex
	return tex

## Soft round blob (white centre -> transparent edge) for particles and flashes.
static func blob_texture(size := 64, power := 2.0) -> ImageTexture:
	var key := "blob_%d_%f" % [size, power]
	if _cache.has(key):
		return _cache[key]
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	for y in size:
		for x in size:
			var d := (Vector2(x + 0.5, y + 0.5) - c).length() / (size * 0.5)
			var a := pow(clampf(1.0 - d, 0.0, 1.0), power)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex

## The flash at a rifle's muzzle: a ragged puff of burning gas with a few short tongues.
static func muzzle_flash_texture(size := 128, seed_v := 1) -> ImageTexture:
	var key := "muzzle_%d_%d" % [size, seed_v]
	if _cache.has(key):
		return _cache[key]
	var nz := FastNoiseLite.new()
	nz.seed = seed_v
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.frequency = 1.0
	nz.fractal_octaves = 3
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p := (Vector2(x + 0.5, y + 0.5) / size - Vector2(0.5, 0.5)) * 2.0
			var d := p.length()
			var a := p.angle()
			# how far it reaches each way: noise round the circle, sharpened into tongues
			var reach := 0.34 + 0.50 * pow(clampf(nz.get_noise_2d(cos(a) * 1.5 + 7.0, sin(a) * 1.5) * 0.9 + 0.5, 0.0, 1.0), 2.2)
			var body := nz.get_noise_2d(p.x * 3.4 + 31.0, p.y * 3.4) * 0.35
			var k := clampf(1.0 - d / (reach * (1.0 + body)), 0.0, 1.0)
			var core := clampf(1.0 - d / 0.22, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.62 + 0.38 * core, 0.26 + 0.74 * core, pow(k, 1.7)))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex
