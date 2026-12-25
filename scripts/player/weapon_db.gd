class_name WeaponDB
extends RefCounted
## Rifles and equipment: stats, prices, descriptions.

const ORDER := ["varg308", "finnskog4570", "storm93", "tordenskjold", "nordlys300"]

const DATA := {
	"varg308": {
		"name": "Varg .308", "kind": "Bolt-action",
		"desc": "The rifle every Nordic hunter starts with. Honest, accurate and forgiving.",
		"type": "bolt", "cost": 0,
		"damage": 80.0, "velocity": 820.0, "drag": 0.0010, "mag": 5,
		"cycle": 1.1, "reload": 2.5, "recoil": 2.6, "sway": 1.0,
		"cal": "308", "travel": 0.082, "weight": 3.4,
		"sound": "shot_308", "sight": "scope", "zooms": [3.0, 4.5, 6.0], "zero": 100.0, "ads_time": 0.24,
	},
	"finnskog4570": {
		"name": "Finnskog .45-70", "kind": "Lever-action",
		"desc": "Fast, heavy-hitting brush gun with open sights, loaded one cartridge at a time through the gate. The bullet drops like a stone past 150 m.",
		"type": "lever", "cost": 2500,
		"damage": 98.0, "velocity": 560.0, "drag": 0.0016, "mag": 6,
		"cycle": 0.62, "reload": 0.55, "recoil": 3.4, "sway": 1.15,
		"cal": "4570", "travel": 0.066, "weight": 3.3,
		"sound": "shot_4570", "sight": "iron", "zooms": [1.35], "zero": 75.0, "ads_time": 0.18,
	},
	"storm93": {
		"name": "Storm 9.3 Auto", "kind": "Semi-automatic",
		"desc": "Self-loading driven-hunt rifle with a red dot. Follow-up shots as fast as you can pull.",
		"type": "semi", "cost": 6000,
		"damage": 90.0, "velocity": 740.0, "drag": 0.0011, "mag": 4,
		"cycle": 0.24, "reload": 2.3, "recoil": 3.0, "sway": 1.1,
		"cal": "93", "travel": 0.080, "weight": 3.7,
		"sound": "shot_93", "sight": "reddot", "zooms": [1.6], "zero": 100.0, "ads_time": 0.17,
	},
	"tordenskjold": {
		"name": "Tordenskjold .470", "kind": "Double rifle",
		"desc": "Two barrels, two triggers, two cartridges as long as your hand. Drops anything it touches - if you can ride out the recoil.",
		"type": "double", "cost": 9500,
		"damage": 155.0, "velocity": 650.0, "drag": 0.0012, "mag": 2,
		"cycle": 0.28, "reload": 2.8, "recoil": 6.0, "sway": 1.25,
		"cal": "470", "travel": 0.0, "weight": 4.8,
		"sound": "shot_470", "sight": "iron", "zooms": [1.3], "zero": 60.0, "ads_time": 0.2,
	},
	"nordlys300": {
		"name": "Nordlys .300 Magnum", "kind": "Long-range bolt-action",
		"desc": "Heavy fluted barrel with a muzzle brake, flat trajectory and a 4-16x scope. Built for the shot across the lake.",
		"type": "bolt", "cost": 14000,
		"damage": 112.0, "velocity": 960.0, "drag": 0.0008, "mag": 4,
		"cycle": 1.3, "reload": 2.7, "recoil": 2.9, "sway": 0.8,
		"cal": "300", "travel": 0.096, "weight": 5.2,
		"sound": "shot_300", "sight": "scope", "zooms": [4.0, 8.0, 12.0, 16.0], "zero": 200.0, "ads_time": 0.3,
		"variant": "magnum",
	},
}

## The cartridges, in millimetres: radii of the rim, the head, the shoulder, the neck and
## the bullet, how far up the case the shoulder and the neck begin, the length of the case
## and of the whole round, and the radius of the bullet's tip.
const CALIBRES := {
	"308": {"rim": 6.0, "head": 6.0, "shoulder_at": 39.6, "shoulder": 5.77, "neck_at": 43.5, "neck": 4.36, "case": 51.2, "total": 70.5, "bullet": 3.91, "tip": 0.9},
	"4570": {"rim": 7.7, "head": 6.4, "shoulder_at": 26.0, "shoulder": 6.25, "neck_at": 50.0, "neck": 6.1, "case": 53.5, "total": 64.8, "bullet": 5.82, "tip": 3.4},
	"93": {"rim": 6.0, "head": 6.05, "shoulder_at": 51.0, "shoulder": 5.72, "neck_at": 54.0, "neck": 4.95, "case": 62.0, "total": 83.6, "bullet": 4.64, "tip": 1.3},
	"470": {"rim": 8.2, "head": 7.25, "shoulder_at": 60.5, "shoulder": 6.7, "neck_at": 64.0, "neck": 6.35, "case": 82.5, "total": 101.0, "bullet": 6.03, "tip": 2.4},
	"300": {"rim": 6.7, "head": 6.6, "shoulder_at": 55.9, "shoulder": 6.2, "neck_at": 59.9, "neck": 4.3, "case": 66.6, "total": 84.8, "bullet": 3.91, "tip": 0.8},
}

const GEAR_ORDER := ["binoculars", "rangefinder", "call", "boots", "dog"]

const GEAR := {
	"binoculars": {"name": "Binoculars 8x42", "desc": "Hold B to glass distant shores and bogs.", "cost": 800},
	"rangefinder": {"name": "Laser Rangefinder", "desc": "Shows the distance to whatever you aim at through scope or binoculars.", "cost": 1800},
	"call": {"name": "Birch-bark Moose Call", "desc": "Press V to call. Bulls within earshot come looking.", "cost": 3200},
	"boots": {"name": "Felt-sole Boots", "desc": "Softer footsteps: moose hear you from much closer.", "cost": 4500},
	"dog": {"name": "Grey Elkhound", "desc": "Fant, a grey Norwegian elkhound with a GPS collar. Press G to let him loose: he ranges out into the wind, finds moose by scent or on their tracks, and holds them at bay, barking, while you close in under cover of the noise - or follows a runner until it stands. G again whistles him in. The compass and the map show where he is.", "cost": 7500},
}

static func get_weapon(id: String) -> Dictionary:
	return DATA.get(id, DATA["varg308"])

## Normalised 0..1 bars for the gear screen.
static func bars(id: String) -> Dictionary:
	var w: Dictionary = get_weapon(id)
	return {
		"Power": clampf(float(w["damage"]) / 160.0, 0.0, 1.0),
		"Velocity": clampf((float(w["velocity"]) - 400.0) / 600.0, 0.0, 1.0),
		"Fire rate": clampf(1.0 - (float(w["cycle"]) - 0.2) / 1.3, 0.05, 1.0),
		"Handling": clampf(1.0 - (float(w["recoil"]) - 2.0) / 5.0, 0.05, 1.0),
		"Optics": clampf(float((w["zooms"] as Array)[-1]) / 16.0, 0.05, 1.0),
	}
