extends Node
## Player progression: wallet, unlocked gear, records. Persisted to user://save.json.

signal changed

const PATH := "user://save.json"

var wallet := 0
var weapons: Array = ["varg308"]
var gear: Array = []
var equipped := "varg308"
var highscores: Array = []     # [{score, date, moose, longest, best, valley}]
var valley := TerrainData.HOME ## the seed of the valley being hunted
var visited: Array = []        ## seeds of the valleys hunted lately, latest first
var stats := {
	"hunts": 0, "moose": 0, "shots": 0, "hits": 0,
	"longest_shot": 0.0, "best_kill": 0, "total_earned": 0, "trophies": 0,
}

func _ready() -> void:
	load_game()

func owns_weapon(id: String) -> bool:
	return weapons.has(id)

func owns_gear(id: String) -> bool:
	return gear.has(id)

func buy_weapon(id: String, cost: int) -> bool:
	if owns_weapon(id) or wallet < cost:
		return false
	wallet -= cost
	weapons.append(id)
	save_game()
	return true

func buy_gear(id: String, cost: int) -> bool:
	if owns_gear(id) or wallet < cost:
		return false
	wallet -= cost
	gear.append(id)
	save_game()
	return true

func equip(id: String) -> void:
	if owns_weapon(id):
		equipped = id
		save_game()

## Records a finished hunt. Returns the 1-based rank on the high score table, or 0.
func submit_hunt(score: int, moose: int, longest: float, best: int, shots: int, hits: int, valley_name := "") -> int:
	stats["hunts"] += 1
	stats["moose"] += moose
	stats["shots"] += shots
	stats["hits"] += hits
	stats["longest_shot"] = maxf(float(stats["longest_shot"]), longest)
	stats["best_kill"] = maxi(int(stats["best_kill"]), best)
	stats["total_earned"] += score
	wallet += score
	var rank := 0
	if score > 0:
		var entry := {
			"score": score, "moose": moose, "longest": longest, "best": best,
			"date": Time.get_date_string_from_system(), "valley": valley_name,
		}
		highscores.append(entry)
		highscores.sort_custom(func(a, b): return int(a["score"]) > int(b["score"]))
		rank = highscores.find(entry) + 1
		if highscores.size() > 10:
			highscores.resize(10)
		if rank > 10:
			rank = 0
	save_game()
	return rank

## Move to another valley (it is built when the game reloads). The last few valleys
## are remembered so the hunter can go back; the terrain cached for one that drops off
## the list is deleted (a megabyte each).
func set_valley(seed: int) -> void:
	valley = seed
	visited.erase(seed)
	visited.push_front(seed)
	while visited.size() > 8:
		var gone: int = visited.pop_back()
		if gone != TerrainData.HOME:
			var cache := "user://world_%d_v%d.bin" % [gone, TerrainData.VERSION]
			if FileAccess.file_exists(cache):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(cache))
	save_game()

func best_score() -> int:
	return int(highscores[0]["score"]) if highscores.size() > 0 else 0

func reset_progress() -> void:
	wallet = 0
	weapons = ["varg308"]
	gear = []
	equipped = "varg308"
	highscores = []
	valley = TerrainData.HOME
	visited = []
	for k in stats:
		stats[k] = 0
	save_game()

func save_game() -> void:
	changed.emit()
	if G.no_save:
		return
	var tmp := PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"version": 1, "wallet": wallet, "weapons": weapons, "gear": gear,
		"equipped": equipped, "highscores": highscores, "stats": stats,
		"valley": valley, "visited": visited,
	}, "\t"))
	f.flush()
	f.close()
	var abs_tmp := ProjectSettings.globalize_path(tmp)
	var abs_dst := ProjectSettings.globalize_path(PATH)
	if DirAccess.rename_absolute(abs_tmp, abs_dst) != OK:
		# Fallback if atomic rename across mount fails
		var dst := FileAccess.open(PATH, FileAccess.WRITE)
		if dst:
			dst.store_string(FileAccess.get_file_as_string(tmp))
			dst.close()
		DirAccess.remove_absolute(abs_tmp)

func load_game() -> void:
	if G.test_mode != "" and not G.args.has("usesave"):
		if G.args.has("rich"):
			wallet = 99999
		if G.args.has("allgear"):
			weapons = ["varg308", "finnskog4570", "storm93", "tordenskjold", "nordlys300"]
			gear = ["binoculars", "rangefinder", "call", "boots", "dog"]
		if G.args.has("weapon"):
			equipped = G.args["weapon"]
			if not weapons.has(equipped):
				weapons.append(equipped)
		return
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		return
	var w_raw = d.get("wallet", 0)
	if typeof(w_raw) in [TYPE_INT, TYPE_FLOAT]:
		wallet = maxi(0, int(w_raw))
	var wep_raw = d.get("weapons", null)
	if typeof(wep_raw) == TYPE_ARRAY:
		var clean_w: Array = []
		for w in wep_raw:
			if typeof(w) == TYPE_STRING and WeaponDB.DATA.has(w) and not clean_w.has(w):
				clean_w.append(w)
		weapons = clean_w
	var gear_raw = d.get("gear", null)
	if typeof(gear_raw) == TYPE_ARRAY:
		var clean_g: Array = []
		for g in gear_raw:
			if typeof(g) == TYPE_STRING and WeaponDB.GEAR.has(g) and not clean_g.has(g):
				clean_g.append(g)
		gear = clean_g
	var eq_raw = d.get("equipped", equipped)
	if typeof(eq_raw) == TYPE_STRING:
		equipped = eq_raw
	var hs_raw = d.get("highscores", null)
	if typeof(hs_raw) == TYPE_ARRAY:
		var clean_hs: Array = []
		for e in hs_raw:
			if typeof(e) == TYPE_DICTIONARY and e.has("score"):
				clean_hs.append(e)
		if clean_hs.size() > 10:
			clean_hs.resize(10)
		highscores = clean_hs
	var val_raw = d.get("valley", TerrainData.HOME)
	if typeof(val_raw) in [TYPE_INT, TYPE_FLOAT]:
		valley = int(val_raw)
	var vis_raw = d.get("visited", null)
	if typeof(vis_raw) == TYPE_ARRAY:
		var clean_v: Array = []
		for x in vis_raw:
			if typeof(x) in [TYPE_INT, TYPE_FLOAT]:
				var sv := int(x)
				if not clean_v.has(sv):
					clean_v.append(sv)
		if clean_v.size() > 8:
			clean_v.resize(8)
		visited = clean_v
	var st = d.get("stats", null)
	if typeof(st) == TYPE_DICTIONARY:
		for k in stats:
			if st.has(k) and typeof(st[k]) in [TYPE_INT, TYPE_FLOAT]:
				stats[k] = float(st[k]) if k == "longest_shot" else int(st[k])
	if not weapons.has("varg308"):
		weapons.append("varg308")
	if not weapons.has(equipped):
		equipped = "varg308"
