class_name WeaponRig
extends Node3D
## The hunter's rifle in the hands: aiming, firing, recoil, and the working of each action
## as it is done on the real thing. A round has to be chambered before it can be fired; the
## empty case stays in the gun until the action is worked; a rifle run dry needs the bolt or
## the lever once more after loading. Lives under the player's camera.

signal weapon_changed(id: String)

const V0 := Vector3.ZERO
enum R { EMPTY, LIVE, FIRED }            ## what a chamber holds

## Elbows, as seen from the eye: [hip, aiming]
const ELBOW_R := [Vector3(0.33, -0.46, 0.02), Vector3(0.30, -0.33, 0.12)]
const ELBOW_L := [Vector3(-0.24, -0.50, -0.06), Vector3(-0.10, -0.42, -0.16)]
## Out of sight below: where cartridges and magazines come from
const POCKET_R := Vector3(0.24, -0.40, -0.10)

var player: Player
var id := ""
var stats := {}
var model := {}
var root: Node3D
var parts := {}
var rest := {}
var mags := {}              ## weapon id -> rounds in the magazine
var chambers := {}          ## weapon id -> [R, ...] (two for a double, the right barrel first)
var state := "idle"         ## idle | fired | cycle | reload | load | lower | raise
var ads := 0.0
var zoom_index := 0
var zero_angle := 0.0
var holdovers: Array = []   ## [[distance, angle_rad], ...] below the crosshair
var scope_shift := Vector2.ZERO   ## read by the scope overlay while cycling/recoiling
var scope_roll := 0.0
var flash_amount := 0.0
var enabled := true
var lowered_by_player := false

var _anim := {}
var _anim_t := 0.0          ## seconds into it
var _anim_ev := 0
var _pending_id := ""
var _lower := 0.0
var _sprint_k := 0.0
var _kick_pos := V0
var _kick_pos_v := V0
var _kick_rot := V0
var _kick_rot_v := V0
var _lag := Vector2.ZERO
var _lag_v := Vector2.ZERO
var _bob := 0.0
var _hand_r: HandModel
var _hand_l: HandModel
var _finger := 0.0          ## 0 trigger finger along the stock, 1 on the trigger
var _squeeze := 0.0
var _cocked := true         ## the lever gun's hammer
var _open := false          ## the self-loader's bolt, held back on an empty magazine
var _flash: MeshInstance3D
var _flash_light: OmniLight3D
var _flash_t := 0.0
var _fire_cool := 0.0
var _fired_t := 0.0
var _idle_t := 0.0
var _queued_reload := false
var _canopy := 0.0
var _canopy_t := 0.0
var _models := {}           ## id -> built model (kept, so switching never hitches)

func setup(p_player: Player) -> void:
	player = p_player
	_flash = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.26, 0.26)
	_flash.mesh = qm
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.albedo_texture = WorldUtil.muzzle_flash_texture(96, 3)
	fm.albedo_color = Color(1.0, 0.85, 0.6, 1.0)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.billboard_keep_scale = true
	fm.use_fov_override = true
	fm.fov_override = WeaponModels.VIEW_FOV
	fm.no_depth_test = true
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flash.material_override = fm
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash.visible = false
	add_child(_flash)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.72, 0.4)
	_flash_light.omni_range = 11.0
	_flash_light.light_energy = 0.0
	_flash_light.shadow_enabled = false
	add_child(_flash_light)
	_hand_r = HandModel.new()
	_hand_l = HandModel.new(true)
	add_child(_hand_r)
	add_child(_hand_l)

# ---------------------------------------------------------------- the rounds
## Rounds ready to be fired, in the magazine and the chamber together.
func rounds() -> int:
	var n: int = mags.get(id, 0)
	for r in chambers.get(id, []):
		if r == R.LIVE:
			n += 1
	return n

## Rounds the rifle holds, one in the chamber included.
func mag_size() -> int:
	return int(stats.get("mag", 0))

func chamber() -> Array:
	return chambers.get(id, [])

func in_magazine() -> int:
	return int(mags.get(id, 0))

## Load a rifle with `n` rounds, the first ones chambered (-1: full).
func fill(wid: String, n := -1) -> void:
	var w: Dictionary = WeaponDB.get_weapon(wid)
	var left: int = int(w["mag"]) if n < 0 else n
	var ch := []
	for i in (2 if w["type"] == "double" else 1):
		ch.append(R.LIVE if left > 0 else R.EMPTY)
		left = maxi(left - 1, 0)
	chambers[wid] = ch
	mags[wid] = left
	if wid == id:
		_open = w["type"] == "semi" and ch[0] == R.EMPTY
		_cocked = true
		_show_cases()

func is_scope() -> bool:
	return stats.get("sight", "") == "scope"

func scoped() -> bool:
	return is_scope() and ads > 0.93

func zoom() -> float:
	var zs: Array = stats.get("zooms", [1.0])
	return float(zs[clampi(zoom_index, 0, zs.size() - 1)])

func busy() -> bool:
	return state != "idle"

# ------------------------------------------------------------------ equip
func equip(new_id: String, instant := false) -> bool:
	if new_id == id and root != null:
		return true
	if instant or root == null:
		_swap(new_id)
		_lower = 1.0
		_sprint_k = 0.0
		state = "raise"
		return true
	elif state == "idle" or state == "load":
		_pending_id = new_id
		_queued_reload = false
		_stop_anim()
		state = "lower"
		return true
	return false

## Build (once) the models of these rifles so the first switch is instant.
func preload_models(ids: Array) -> void:
	for wid in ids:
		_model_for(wid)

func _model_for(wid: String) -> Dictionary:
	if not _models.has(wid):
		var m: Dictionary = WeaponModels.build(wid)
		var r: Node3D = m["root"]
		r.visible = false
		add_child(r)
		_models[wid] = m
	return _models[wid]

func _swap(new_id: String) -> void:
	if root:
		root.visible = false
		for part_name in parts:
			(parts[part_name] as Node3D).transform = rest[part_name]
		if parts.has("round"):
			parts["round"].visible = false
	id = new_id
	stats = WeaponDB.get_weapon(id)
	model = _model_for(id)
	root = model["root"]
	parts = model["parts"]
	rest = model["rest"]
	if not chambers.has(id):
		fill(id)
	_open = stats["type"] == "semi" and chamber()[0] == R.EMPTY
	_cocked = chamber()[0] != R.FIRED
	_show_cases()
	zoom_index = 0
	zero_angle = Ballistics.zero_angle(stats["velocity"], stats["drag"], stats["zero"])
	holdovers.clear()
	var zero: float = stats["zero"]
	for d in [100.0, 200.0, 300.0, 400.0, 500.0]:
		if d > zero + 1.0:
			var drop := Ballistics.drop_at(stats["velocity"], stats["drag"], zero_angle, d)
			holdovers.append([d, atan2(-drop, d)])
	_queued_reload = false
	_fire_cool = 0.0
	_sprint_k = 0.0
	weapon_changed.emit(id)

## The heads of the cartridges in the open breech of the double.
func _show_cases() -> void:
	if stats.get("type", "") != "double" or not parts.has("case_r"):
		return
	parts["case_r"].visible = chamber()[0] != R.EMPTY
	parts["case_l"].visible = chamber()[1] != R.EMPTY

# -------------------------------------------------------------- animation
## An action is a set of timelines in seconds: for each part [t, offset, degrees], for the
## hands [t, hold, pose] (they travel from one hold to the next), and "events" [t, what].
func _play(anim: Dictionary) -> void:
	_anim = anim
	_anim_t = 0.0
	_anim_ev = 0

func _stop_anim() -> void:
	_anim = {}
	if parts.has("round"):
		parts["round"].visible = false

static func _sample(keys: Array, t: float) -> Array:
	if t <= keys[0][0]:
		return [keys[0][1], keys[0][2]]
	for i in keys.size() - 1:
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if t <= b[0]:
			var k := smoothstep(0.0, 1.0, (t - a[0]) / maxf(b[0] - a[0], 0.0001))
			return [(a[1] as Vector3).lerp(b[1], k), (a[2] as Vector3).lerp(b[2], k)]
	return [keys[-1][1], keys[-1][2]]

## Every time in `anim` stretched by `k`, and moved on by `by` seconds.
static func _retime(anim: Dictionary, k: float, by := 0.0) -> Dictionary:
	var out := {}
	for key in anim:
		if key == "len":
			out[key] = float(anim[key]) * k + by
			continue
		var rows := []
		for row in anim[key]:
			var r: Array = (row as Array).duplicate()
			r[0] = float(r[0]) * k + by
			rows.append(r)
		out[key] = rows
	return out

## `b` played after `a`.
static func _then(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := a.duplicate(true)
	var late := _retime(b, 1.0, a["len"])
	for key in late:
		if key == "len":
			out[key] = late[key]
		elif out.has(key):
			(out[key] as Array).append_array(late[key])
		else:
			out[key] = late[key]
	return out

## Working the action once: the case comes out, the next round goes in.
func _anim_cycle() -> Dictionary:
	match stats["type"]:
		"bolt":
			var back: float = float(stats["travel"])
			var up := Vector3(0, 0, 68)
			var open := Vector3(0, 0, back)
			return _retime({
				"len": 1.0,
				"bolt": [[0.13, V0, V0], [0.26, V0, up], [0.28, V0, up], [0.44, open, up], [0.52, open, up], [0.70, V0, up], [0.84, V0, V0]],
				"rig": [[0.0, V0, V0], [0.16, Vector3(-0.026, 0.040, -0.045), Vector3(-3.0, 3.0, 8)], [0.44, Vector3(-0.032, 0.036, -0.025), Vector3(-0.5, 4.5, 13)],
						[0.72, Vector3(-0.028, 0.038, -0.047), Vector3(-3.0, 3.5, 9)], [1.0, V0, V0]],
				"hand_r": [[0.0, "grip", "grip"], [0.12, "knob", "knob"], [0.85, "knob", "knob"], [1.0, "grip", "grip"]],
				"events": [[0.14, "s:bolt_up"], [0.28, "s:bolt_back"], [0.40, "eject"], [0.53, "s:bolt_fwd"], [0.66, "feed"], [0.73, "s:bolt_down"]],
			}, float(stats["cycle"]))
		"lever":
			var down := Vector3(58, 0, 0)
			var open := Vector3(0, 0, float(stats["travel"]))
			var fell := V0 if _cocked else Vector3(-44, 0, 0)
			return _retime({
				"len": 1.0,
				"lever": [[0.06, V0, V0], [0.40, V0, down], [0.50, V0, down], [0.90, V0, V0]],
				"bolt": [[0.10, V0, V0], [0.40, open, V0], [0.50, open, V0], [0.84, V0, V0]],
				"hammer": [[0.10, V0, fell], [0.30, V0, Vector3(8, 0, 0)], [0.70, V0, Vector3(8, 0, 0)], [0.80, V0, V0]],
				"rig": [[0.0, V0, V0], [0.36, Vector3(-0.012, 0.030, -0.018), Vector3(8, 4, -13)], [0.52, Vector3(-0.012, 0.030, -0.014), Vector3(7, 4, -13)], [0.86, Vector3(-0.004, 0.006, 0.004), Vector3(-1.0, 1, -3)], [1.0, V0, V0]],
				"hand_r": [[0.0, "grip", "loop"], [1.0, "grip", "loop"]],
				"events": [[0.09, "s:lever_open"], [0.34, "eject"], [0.38, "cocked"], [0.54, "s:lever_close"], [0.76, "feed"]],
			}, float(stats["cycle"]))
		"semi":
			var open := Vector3(0, 0, float(stats["travel"]))
			var last := in_magazine() == 0
			var a := {"len": 0.12, "bolt": [[0.0, V0, V0], [0.035, open, V0], [0.05, open, V0], [0.11, V0, V0]], "events": [[0.03, "eject"], [0.08, "feed"]]}
			if last:                                 # nothing left to feed: the bolt stays back
				a["bolt"] = [[0.0, V0, V0], [0.035, open, V0], [0.12, open, V0]]
				a["events"] = [[0.03, "eject"], [0.04, "hold open"]]
			return a
	return {"len": 0.05}

## A new magazine: the left hand takes the old one down to the pocket and brings a full one.
func _anim_magazine() -> Dictionary:
	var out := Vector3(-0.10, -0.30, 0.22)
	return {
		"len": 2.30,
		"rig": [[0.0, V0, V0], [0.34, Vector3(-0.030, 0.088, -0.050), Vector3(15, 16, -30)], [0.62, Vector3(-0.030, 0.080, -0.050), Vector3(13, 17, -33)],
				[1.46, Vector3(-0.030, 0.086, -0.050), Vector3(14, 16, -31)], [1.58, Vector3(-0.030, 0.100, -0.050), Vector3(16, 15, -30)], [1.80, Vector3(-0.030, 0.086, -0.050), Vector3(13, 14, -26)], [2.30, V0, V0]],
		"mag": [[0.42, V0, V0], [0.58, Vector3(0, -0.070, 0.006), Vector3(5, 0, 0)], [0.86, out, Vector3(30, 20, 30)], [1.12, out, Vector3(30, 20, 30)],
				[1.42, Vector3(0.0, -0.075, 0.010), Vector3(7, 0, 0)], [1.56, Vector3(0, -0.004, 0), V0], [1.62, V0, V0]],
		"hand_l": [[0.0, "forend", "forend"], [0.34, "mag", "mag"], [1.66, "mag", "mag"], [2.05, "forend", "forend"]],
		"events": [[0.06, "s:rustle_1"], [0.40, "s:mag_out"], [0.90, "s:rustle_2"], [1.54, "s:mag_in"], [1.60, "magazine"]],
	}

func _anim_reload() -> Dictionary:
	var k: float = float(stats["reload"])
	match stats["type"]:
		"double":
			return _retime(_anim_break_open(), k / 2.8)
		"semi":
			var a := _retime(_anim_magazine(), k / 2.3)
			if chamber()[0] == R.LIVE:
				return a
			# held open: a pull on the handle lets the bolt run home
			var open := Vector3(0, 0, float(stats["travel"]))
			var further := open + Vector3(0, 0, 0.004)
			return _then(_cut_short(a, 1.86 * k / 2.3), {
				"len": 0.62,
				"bolt": [[0.0, open, V0], [0.22, open, V0], [0.28, further, V0], [0.33, V0, V0]],
				"rig": [[0.0, Vector3(-0.038, 0.012, 0.028), Vector3(12, 9, 15)], [0.28, Vector3(-0.030, 0.006, 0.034), Vector3(11, 8, 14)], [0.33, Vector3(-0.030, 0.004, 0.022), Vector3(9, 8, 13)], [0.62, V0, V0]],
				"hand_r": [[0.0, "grip", "grip"], [0.20, "knob", "knob"], [0.30, "knob", "knob"], [0.52, "grip", "grip"]],
				"events": [[0.30, "s:bolt_fwd"], [0.33, "s:bolt_down"], [0.33, "feed"]],
			})
	var b := _retime(_anim_magazine(), k / 2.3)
	if chamber()[0] == R.LIVE:
		return b
	return _then(_cut_short(b, 1.90 * k / 2.3), _anim_cycle())

## An animation ended early, everything brought back to rest from there on.
static func _cut_short(a: Dictionary, at: float) -> Dictionary:
	var out := a.duplicate(true)
	out["len"] = at
	for key in ["rig"]:
		var s := _sample(a[key], at)
		var rows := (a[key] as Array).filter(func(r): return float(r[0]) < at)
		rows.append([at, s[0], s[1]])
		out[key] = rows
	return out

## The double: top lever across, barrels down, the fired cases thrown out, new rounds
## dropped in, and closed again.
func _anim_break_open() -> Dictionary:
	var tilt := Vector3(-31, 0, 0)
	var aside := Vector3(0, 27, 0)
	var axis := Vector3(0, sin(deg_to_rad(31)), cos(deg_to_rad(31)))      # out along the open chambers
	var mouth := Vector3(0, 0.0245, -0.0235)
	return {
		"len": 2.80,
		"rig": [[0.0, V0, V0], [0.30, Vector3(-0.024, 0.012, 0.010), Vector3(5, 7, 6)], [0.62, Vector3(-0.040, 0.026, 0.000), Vector3(12, 10, 10)],
				[2.05, Vector3(-0.040, 0.028, 0.000), Vector3(11, 10, 10)], [2.36, Vector3(-0.020, 0.012, 0.010), Vector3(2, 5, 4)], [2.80, V0, V0]],
		"toplever": [[0.14, V0, V0], [0.26, V0, aside], [2.30, V0, aside], [2.36, V0, V0]],
		"barrels": [[0.26, V0, V0], [0.52, V0, tilt], [2.08, V0, tilt], [2.33, V0, V0]],
		"round": [[0.90, Vector3(0.16, -0.20, 0.30), Vector3(-10, 20, 0)], [1.38, mouth + axis * 0.125, tilt], [1.50, mouth + axis * 0.110, tilt], [1.74, mouth + axis * 0.004, tilt], [1.80, mouth, tilt]],
		"hand_r": [[0.0, "grip", "grip"], [0.13, "lever", "thumb"], [0.34, "lever", "thumb"], [0.86, "round", "pinch"], [1.72, "round", "pinch"], [1.82, "round", "push"], [2.25, "grip", "grip"]],
		"events": [[0.20, "s:break_open"], [0.50, "throw out"], [0.80, "s:rustle_1"], [0.90, "show"], [1.66, "s:shell_insert"], [1.76, "s:shell_insert"], [1.80, "fill"], [2.31, "s:break_close"]],
	}

## One cartridge thumbed through the loading gate of the lever gun.
func _anim_insert() -> Dictionary:
	var gate := Vector3(0.0215, -0.0195, 0.0560)
	return {
		"len": 1.0,
		"round": [[0.0, Vector3(0.13, -0.17, 0.20), Vector3(12, 24, 0)], [0.42, gate + Vector3(0.006, -0.004, 0.018), Vector3(4, 14, 0)], [0.54, gate, Vector3(2, 11, 0)],
				[0.80, gate + Vector3(-0.0105, 0.0, -0.066), Vector3(0, 5, 0)]],
		"hand_r": [[0.0, "pocket", "pinch"], [0.12, "round", "pinch"], [0.54, "round", "pinch"], [0.66, "round", "push"], [0.82, "round", "push"], [1.0, "pocket", "pinch"]],
		"events": [[0.02, "show"], [0.58, "s:shell_insert"], [0.80, "one more"], [0.82, "hide"]],
	}

func _event(ev: String) -> void:
	if ev.begins_with("s:"):
		Sfx.play(ev.substr(2), -7.0, randf_range(0.96, 1.05))
		return
	var ch := chamber()
	match ev:
		"eject":
			if ch[0] == R.FIRED:
				_eject(0)
				ch[0] = R.EMPTY
		"throw out":
			for i in 2:
				if ch[i] == R.FIRED:
					_eject(i)
					ch[i] = R.EMPTY
			_show_cases()
		"feed":
			if ch[0] != R.LIVE and in_magazine() > 0:
				mags[id] = in_magazine() - 1
				ch[0] = R.LIVE
			_open = false
		"hold open":
			_open = true
		"cocked":
			_cocked = true
		"magazine":
			mags[id] = mag_size() - 1
		"one more":
			mags[id] = mini(in_magazine() + 1, mag_size() - 1)
		"fill":
			chambers[id] = [R.LIVE, R.LIVE]
			_show_cases()
			parts["round"].visible = false
		"show":
			parts["round"].visible = true
			if parts.has("round_r"):
				parts["round_r"].visible = ch[0] == R.EMPTY
				parts["round_l"].visible = ch[1] == R.EMPTY
		"hide":
			parts["round"].visible = false

func _eject(barrel: int) -> void:
	if G.fx == null or not parts.has("eject"):
		return
	var cam := player.cam.global_transform
	var pos: Vector3 = _in_view(parts["eject"].global_position) if not scoped() else cam.origin + cam.basis * Vector3(0.12, -0.08, -0.35)
	var vel := cam.basis.x * randf_range(1.8, 2.6) + cam.basis.y * randf_range(1.2, 2.0) + cam.basis.z * randf_range(0.3, 0.9)
	match stats["type"]:
		"double":                      # ejectors: back over the shoulder
			pos += cam.basis.x * (0.013 if barrel == 0 else -0.013)
			vel = cam.basis.z * randf_range(1.5, 2.1) + cam.basis.y * randf_range(1.6, 2.2) + cam.basis.x * (0.5 if barrel == 0 else 0.15) * randf_range(0.7, 1.2)
		"semi":
			vel = cam.basis.x * randf_range(3.2, 4.4) + cam.basis.y * randf_range(1.0, 1.9) - cam.basis.z * randf_range(0.2, 1.0)
	G.fx.eject_casing(pos, vel + player.vel, stats["cal"], cam.basis)

# ------------------------------------------------------------------ firing
func _try_fire() -> void:
	if _fire_cool > 0.0 or _lower > 0.25 or _sprint_k > 0.45 or player.binoc_k > 0.2:
		return
	if state == "load":                  # enough: close up with what is in the tube
		if rounds() > 0:
			_end_loading()
		return
	if state != "idle":
		return
	var ch := chamber()
	var barrel := ch.find(R.LIVE)
	if barrel < 0:
		Sfx.play("dry_fire", -4.0)
		_cocked = _cocked and stats["type"] != "lever"
		_fire_cool = 0.3
		_queued_reload = true
		return
	ch[barrel] = R.FIRED
	_cocked = false
	var cam := player.cam.global_transform
	var spread := lerpf(1.9 + player.speed_ratio() * 2.2, 0.0, smoothstep(0.5, 1.0, ads))
	var dir := -cam.basis.z
	dir = dir.rotated(cam.basis.x, zero_angle + deg_to_rad(randf_range(-spread, spread)))
	dir = dir.rotated(cam.basis.y, deg_to_rad(randf_range(-spread, spread)))
	G.ballistics.fire(cam.origin, dir.normalized(), stats, id)
	var rec: float = stats["recoil"]
	var side := 0.0 if stats["type"] != "double" else (0.16 if barrel == 0 else -0.16)      # each barrel pushes its own way
	player.add_recoil(rec * randf_range(0.9, 1.15), rec * (randf_range(-0.2, 0.2) - side))
	_kick_pos_v += Vector3(randf_range(-0.12, 0.12) - side, randf_range(0.10, 0.30), 1.8 + rec * 0.40)
	_kick_rot_v += Vector3(rec * 34.0, (randf_range(-0.8, 0.8) - side * 6.0) * rec * 6.0, randf_range(-1, 1) * rec * 10.0)
	Sfx.play(stats["sound"], -1.5, randf_range(0.97, 1.03))
	_flash_t = 0.045
	flash_amount = 1.0
	if G.fx:
		G.fx.muzzle_smoke(muzzle_position(), -cam.basis.z, player.vel)
	if G.herd:
		G.herd.gunshot(cam.origin)
	if G.main and G.main.has_method("on_shot"):
		G.main.on_shot()
	_squeeze = 1.0
	_fired_t = 0.0
	match stats["type"]:
		"bolt", "lever":
			state = "fired"              # follow through: the action waits for the trigger to be let go
		"semi":
			state = "cycle"
			_play(_anim_cycle())
			_fire_cool = stats["cycle"]
		"double":
			_fire_cool = stats["cycle"]

## The rifle is drawn with a field of view of its own: where something on it appears to be
## in the world.
func _in_view(at: Vector3) -> Vector3:
	var local: Vector3 = player.cam.global_transform.affine_inverse() * at
	var k := tan(deg_to_rad(WeaponModels.VIEW_FOV) * 0.5) / tan(deg_to_rad(player.cam.fov) * 0.5)
	local.x /= k
	local.y /= k
	return player.cam.global_transform * local

func muzzle_position() -> Vector3:
	if scoped() or not parts.has("muzzle"):
		var cam := player.cam.global_transform
		return cam.origin + cam.basis * Vector3(0.0, -0.06, -0.9)
	return _in_view(_muzzle().global_position)

func _muzzle() -> Node3D:
	return parts["muzzle_r"] if parts.has("muzzle_r") and chamber()[1] == R.LIVE else parts["muzzle"]

func _start_reload() -> void:
	if state != "idle" or rounds() >= mag_size():
		return
	_queued_reload = false
	if stats["type"] == "lever":
		if chamber()[0] != R.LIVE and in_magazine() > 0:
			state = "cycle"               # there are rounds in the tube: work the lever first
			_play(_anim_cycle())
			return
		state = "load"
		Sfx.play("rustle_1", -9.0)
		_play({"len": 0.26, "rig": [[0.0, V0, V0], [0.26, LOADING[0], LOADING[1]]], "hand_r": [[0.0, "grip", "loop"], [0.26, "pocket", "pinch"]]})
	else:
		state = "reload"
		_play(_anim_reload())

## How the lever gun is held for loading: rolled over, its gate up to the eye.
const LOADING := [Vector3(-0.050, 0.030, 0.050), Vector3(9, 15, 34)]

## Another cartridge, or done.
func _load_next() -> void:
	var held := [LOADING[0], LOADING[1]]
	if chamber()[0] != R.LIVE and in_magazine() > 0:
		# the first one in goes up into the chamber, which leaves room for one more
		var work := _anim_cycle()
		work["rig"] = [[0.0] + held]
		_play(_then({"len": 0.18, "hand_r": [[0.0, "pocket", "pinch"], [0.18, "grip", "loop"]], "rig": [[0.0] + held]}, work))
		return
	if in_magazine() >= mag_size() - 1:
		_end_loading()
		return
	var k: float = stats["reload"]
	var a := _retime(_anim_insert(), k)
	a["rig"] = [[0.0] + held, [0.60 * k] + held, [0.78 * k, LOADING[0] + Vector3(-0.004, 0, -0.003), LOADING[1] + Vector3(0, 1.5, 2)], [k] + held]
	_play(a)

func _end_loading() -> void:
	var back := {"len": 0.28, "rig": [[0.0, LOADING[0], LOADING[1]], [0.28, V0, V0]], "hand_r": [[0.0, "pocket", "pinch"], [0.26, "grip", "loop"]], "events": [[0.0, "hide"]]}
	if chamber()[0] != R.LIVE:
		back = _then(back, _anim_cycle())
	state = "reload"
	_play(back)

# ----------------------------------------------------------------- update
func _process(dt: float) -> void:
	if root == null or player == null:
		return
	if not player.active:
		_flash.visible = false
		_flash_light.light_energy = 0.0
		return
	var active: bool = enabled and player.controls_enabled() and not lowered_by_player
	_fire_cool = maxf(_fire_cool - dt, 0.0)
	var want_aim := false
	if active:
		if Settings.get_v("aim_toggle"):
			if Input.is_action_just_pressed("aim"):
				player.aim_latch = not player.aim_latch
			want_aim = player.aim_latch
		else:
			want_aim = Input.is_action_pressed("aim")
		if Input.is_action_just_pressed("fire"):
			_try_fire()
		if Input.is_action_just_pressed("reload"):
			if state == "idle" and rounds() >= mag_size():
				player.message.emit("Magazine is full", 1.6)
			_start_reload()
		if _queued_reload and state == "idle" and _fire_cool <= 0.0:
			_start_reload()
	var can_aim := state in ["idle", "fired", "cycle"] and not player.sprinting and not lowered_by_player
	var target := 1.0 if (want_aim and can_aim and active) else 0.0
	ads = move_toward(ads, target, dt / float(stats["ads_time"]))
	var on_trigger := state in ["idle", "fired", "cycle"] and (ads > 0.4 or _fired_t < 1.2)
	_finger = move_toward(_finger, 1.0 if on_trigger else 0.0, dt / 0.16)
	var held: bool = active and Input.is_action_pressed("fire")
	_squeeze = move_toward(_squeeze, 1.0 if held and state in ["idle", "fired"] else 0.0, dt / 0.10)
	_fired_t += dt

	_update_state(dt, held)
	_update_pose(dt)
	_update_flash(dt)

func _update_state(dt: float, held: bool) -> void:
	match state:
		"fired":
			if _fired_t > 0.12 and not held:
				state = "cycle"
				_play(_anim_cycle())
		"cycle", "reload":
			if _advance_anim(dt):
				_stop_anim()
				state = "idle"
		"load":
			if _advance_anim(dt):
				_load_next()
		"lower":
			_lower = move_toward(_lower, 1.0, dt / 0.22)
			if _lower >= 1.0:
				_swap(_pending_id)
				state = "raise"
				Sfx.play("rustle_2", -8.0)
		"raise":
			_lower = move_toward(_lower, 0.0, dt / 0.3)
			if _lower <= 0.0:
				state = "idle"

## Runs the timelines on; true when they are through.
func _advance_anim(dt: float) -> bool:
	if _anim.is_empty():
		return true
	_anim_t += dt
	var evs: Array = _anim.get("events", [])
	while _anim_ev < evs.size() and evs[_anim_ev][0] <= _anim_t:
		_event(evs[_anim_ev][1])
		_anim_ev += 1
	return _anim_t >= float(_anim["len"])

const MOVING := ["bolt", "mag", "lever", "hammer", "toplever", "barrels", "round"]

func _update_pose(dt: float) -> void:
	var rig_pos := V0
	var rig_rot := V0
	for part_name in MOVING:
		if not parts.has(part_name):
			continue
		var node: Node3D = parts[part_name]
		var base: Transform3D = rest[part_name]
		var off := V0
		var deg := V0
		if _anim.has(part_name):
			var s := _sample(_anim[part_name], _anim_t)
			off = s[0]
			deg = s[1]
		elif part_name == "bolt" and _open:
			off = Vector3(0, 0, float(stats["travel"]))
		elif part_name == "hammer" and not _cocked:
			deg = Vector3(-44, 0, 0)
		node.transform = base * Transform3D(Basis.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))), off)
	if _anim.has("rig"):
		var s := _sample(_anim["rig"], _anim_t)
		rig_pos = s[0]
		rig_rot = s[1]

	# recoil springs
	var sp := G.spring_v3(_kick_pos, _kick_pos_v, V0, 13.0, 0.62, dt)
	_kick_pos = sp[0]
	_kick_pos_v = sp[1]
	sp = G.spring_v3(_kick_rot, _kick_rot_v, V0, 12.0, 0.55, dt)
	_kick_rot = sp[0]
	_kick_rot_v = sp[1]
	# look lag: a heavy rifle trails the eye more
	var look := player.look_delta
	var heavy: float = stats["weight"]
	var lag_target := Vector2(clampf(-look.x * 0.9, -3.5, 3.5), clampf(-look.y * 0.9, -3.0, 3.0)) * (heavy / 3.6)
	var f := 11.0 * sqrt(3.6 / heavy)
	var sl := G.spring(_lag.x, _lag_v.x, lag_target.x, f, 0.75, dt)
	_lag.x = sl[0]
	_lag_v.x = sl[1]
	sl = G.spring(_lag.y, _lag_v.y, lag_target.y, f, 0.75, dt)
	_lag.y = sl[0]
	_lag_v.y = sl[1]
	# walk bob + breathing (fades to zero at full ADS so iron sights / red dot stay on the bullet axis)
	var e := smoothstep(0.0, 1.0, ads)
	_idle_t += dt
	var move := player.speed_ratio()
	_bob += dt * (5.2 + 7.5 * move) * (1.0 if player.on_ground else 0.3)
	var bob_amt := move * (1.0 - e)
	var bob := Vector3(sin(_bob) * 0.011, -absf(cos(_bob)) * 0.012, 0.0) * bob_amt
	bob += Vector3(sin(_idle_t * 0.9) * 0.0016, sin(_idle_t * 1.5) * 0.0022, 0.0) * (1.0 - e)
	bob.y += clampf(-player.vel.y * 0.006, -0.03, 0.03) * (1.0 - e)

	var want_lower := 1.0 if lowered_by_player else 0.0
	if state != "lower" and state != "raise":
		_lower = move_toward(_lower, want_lower, dt / 0.2)
	var want_sprint := 1.0 if (player.sprinting and not lowered_by_player and state == "idle") else 0.0
	_sprint_k = move_toward(_sprint_k, want_sprint, dt / (0.26 if want_sprint > _sprint_k else 0.18))
	var low := smoothstep(0.0, 1.0, _lower)
	var spr := smoothstep(0.0, 1.0, _sprint_k) * (1.0 - low)

	var hip: Vector3 = model["hip_pos"]
	var hip_r: Vector3 = model["hip_rot"]
	var ads_pos := Vector3(0.0, -float(model["sight_y"]), float(model["eye_f"]))
	var pos := hip.lerp(ads_pos, e)
	var rot := hip_r.lerp(V0, e)
	var anim_w := lerpf(1.0, 0.75, e)
	pos += rig_pos * anim_w + bob + _kick_pos * Vector3(0.01, 0.012, 0.022) * lerpf(1.0, 0.55, e)
	pos += Vector3(0.03, -0.3, 0.12) * low
	rot += rig_rot * anim_w + Vector3(_lag.y, _lag.x, _lag.x * 0.6) * (1.0 - e)
	rot += Vector3(-42, 16, 6) * low
	# running: carried across the body, the muzzle up and to the left
	pos = pos.lerp(Vector3(0.055, -0.205, -0.40), spr)
	rot = rot.lerp(Vector3(24, 48, 14) + Vector3(sin(_bob) * 1.5, cos(_bob) * 1.0, 0.0), spr)
	var kick := Vector3(_kick_rot.x * 0.11, _kick_rot.y * 0.12, _kick_rot.z * 0.12) * lerpf(1.0, 0.4, e)
	# the rifle kicks round the shoulder, not round its own middle
	var basis_k := Basis.from_euler(Vector3(deg_to_rad(kick.x), deg_to_rad(kick.y), deg_to_rad(kick.z)))
	var butt := Vector3(0, -0.07, 0.46)
	var basis_r := Basis.from_euler(Vector3(deg_to_rad(rot.x), deg_to_rad(rot.y), deg_to_rad(rot.z)))
	root.transform = Transform3D(basis_r * basis_k, pos + basis_r * (butt - basis_k * butt) * (1.0 - e))
	root.visible = not scoped() and _lower < 0.98

	# what the scope picture does while the action is worked
	scope_shift = Vector2(rig_rot.y * 0.006 + _kick_rot.y * 0.0012, rig_rot.x * 0.007 + rig_pos.y * 0.8 + _kick_rot.x * 0.0011)
	scope_roll = deg_to_rad(rig_rot.z * 0.45 + _kick_rot.z * 0.06)

	_update_hands(e)
	_update_shade(dt)

# ------------------------------------------------------------------ hands
func _hold_xf(hold: String, left: bool) -> Transform3D:
	var holds: Dictionary = model["holds"]
	if holds.has(hold):
		return root.transform * WeaponModels.hold_xf(model, holds[hold])
	# the pocket: down out of the picture
	var p := POCKET_R
	if left:
		p.x = -p.x
	return Transform3D(HandModel.facing(Vector3(-0.3 if not left else 0.3, 0.3, -0.9), Vector3(0.5 if not left else -0.5, 0.8, 0.2)), p)

## One hand along its timeline; at rest it stays on `idle`.
func _track(key: String, idle: String, idle_pose: String, left: bool) -> Array:
	if not _anim.has(key):
		return [_hold_xf(idle, left), idle_pose, idle_pose, 0.0]
	var rows: Array = _anim[key]
	var a: Array = rows[0]
	var b: Array = rows[0]
	for i in rows.size():
		if rows[i][0] <= _anim_t:
			a = rows[i]
			b = rows[mini(i + 1, rows.size() - 1)]
	var k := 0.0
	if b[0] > a[0]:
		k = smoothstep(0.0, 1.0, (_anim_t - float(a[0])) / (float(b[0]) - float(a[0])))
	var xa := _hold_xf(a[1], left)
	if a[1] == b[1]:
		return [xa, a[2], b[2], k]
	var xb := _hold_xf(b[1], left)
	var xf := Transform3D(Basis(xa.basis.get_rotation_quaternion().slerp(xb.basis.get_rotation_quaternion(), k)), xa.origin.lerp(xb.origin, k))
	# let go before moving off, and swing a little clear of the rifle on the way
	xf.origin += Vector3(-0.02 if left else 0.022, -0.012, 0.0) * sin(PI * k) * clampf(xa.origin.distance_to(xb.origin) / 0.12, 0.0, 1.0)
	return [xf, a[2], b[2], k]

func _update_hands(e: float) -> void:
	_hand_r.visible = root.visible
	_hand_l.visible = root.visible
	if not root.visible:
		return
	var lever: bool = stats["type"] == "lever"
	var r := _track("hand_r", "grip", "loop" if lever else "grip", false)
	var l := _track("hand_l", "forend", "forend", true)
	_hand_r.transform = r[0]
	_hand_l.transform = l[0]
	var k: float = r[3]
	var blend := [[HandModel.POSES[r[1]], 1.0 - k], [HandModel.POSES[r[2]], k]]
	var on := smoothstep(0.0, 1.0, _finger)
	if not _anim.has("hand_r") and on > 0.0:
		var t := "loop_trigger" if lever else "trigger"
		var s := "loop_squeeze" if lever else "squeeze"
		blend = [[HandModel.POSES["loop" if lever else "grip"], 1.0 - on], [HandModel.POSES[t], on * (1.0 - _squeeze)], [HandModel.POSES[s], on * _squeeze]]
	_hand_r.pose(blend)
	k = l[3]
	_hand_l.pose([[HandModel.POSES[l[1]], 1.0 - k], [HandModel.POSES[l[2]], k]])
	_hand_r.reach((ELBOW_R[0] as Vector3).lerp(ELBOW_R[1], e))
	_hand_l.reach((ELBOW_L[0] as Vector3).lerp(ELBOW_L[1], e))

## Tell the shader what stands close by and shades the rifle: the scope, the barrel, the
## stock, the hands; and how much forest there is overhead.
func _update_shade(dt: float) -> void:
	if not root.visible:
		return
	var m := WeaponModels.material()
	var a := PackedVector4Array()
	var b := PackedVector4Array()
	var add := func(xf: Transform3D, p0: Vector3, p1: Vector3, r: float) -> void:
		var q0 := xf * p0
		var q1 := xf * p1
		a.append(Vector4(q0.x, q0.y, q0.z, r))
		b.append(Vector4(q1.x, q1.y, q1.z, 0.0))
	for s in model["shade"]:
		add.call(root.global_transform, s[0], s[1], s[2])
	for h in [_hand_r, _hand_l]:
		add.call(h.global_transform, Vector3(0, 0, 0.0), Vector3(0, 0.0, -0.085), 0.0130)
		add.call(h.arm.global_transform, Vector3(0, 0, 0.06), Vector3(0, 0, 0.30), 0.034)
	m.set_shader_parameter("occ_n", a.size())
	a.resize(8)
	b.resize(8)
	m.set_shader_parameter("occ_a", a)
	m.set_shader_parameter("occ_b", b)
	_canopy_t -= dt
	if _canopy_t <= 0.0 and G.terrain and G.terrain.ready:
		_canopy_t = 0.25
		var p := player.global_position
		_canopy = lerpf(_canopy, smoothstep(0.35, 0.9, G.terrain.forest_at(p.x, p.z)), 0.4)
		m.set_shader_parameter("canopy", _canopy)

func _update_flash(dt: float) -> void:
	flash_amount = maxf(flash_amount - dt * 9.0, 0.0)
	if _flash_t > 0.0:
		_flash_t -= dt
		var m := muzzle_position()
		_flash_light.global_position = m
		_flash_light.light_energy = 5.0 * (_flash_t / 0.045)
		_flash.visible = not scoped() and parts.has("muzzle")
		if _flash.visible:
			_flash.global_position = _muzzle().global_position - player.cam.global_transform.basis.z * 0.05
			# in daylight there is little to see of it; at dusk it lights the trees
			var dim: float = 0.55 if G.sky == null or not G.sky.is_twilight() else 1.0
			var s := randf_range(0.8, 1.2) * (0.75 + float(stats["recoil"]) * 0.09) * lerpf(0.75, 1.0, dim)
			_flash.scale = Vector3(s, s, s)
			(_flash.material_override as StandardMaterial3D).albedo_color.a = dim
			_flash.rotation.z = randf() * TAU
	else:
		_flash.visible = false
		_flash_light.light_energy = 0.0

func cycle_zoom(step: int) -> void:
	var zs: Array = stats.get("zooms", [1.0])
	var before := zoom_index
	zoom_index = clampi(zoom_index + step, 0, zs.size() - 1)
	if zoom_index != before:
		Sfx.play("zoom_tick", -6.0)

func reset_for_hunt() -> void:
	chambers.clear()
	mags.clear()
	if id != "":
		fill(id)
	_stop_anim()
	for part_name in parts:
		(parts[part_name] as Node3D).transform = rest[part_name]
	ads = 0.0
	_lower = 1.0
	_sprint_k = 0.0
	_queued_reload = false
	_pending_id = ""
	_fire_cool = 0.0
	_fired_t = 9.0
	_finger = 0.0
	_squeeze = 0.0
	_flash_t = 0.0
	flash_amount = 0.0
	if _flash:
		_flash.visible = false
	if _flash_light:
		_flash_light.light_energy = 0.0
	_kick_pos = V0
	_kick_pos_v = V0
	_kick_rot = V0
	_kick_rot_v = V0
	_lag = Vector2.ZERO
	_lag_v = Vector2.ZERO
	lowered_by_player = false
	scope_shift = Vector2.ZERO
	scope_roll = 0.0
	state = "raise"
