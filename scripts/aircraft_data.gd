extends RefCounted
## Aircraft definitions. Every plane is data, so more free planes can be added
## by copying an entry and changing numbers (and later pointing "model" at a
## Blender .glb). Units: SI (kg, m, N, W, seconds, radians unless *_deg).
##
## The flight model (aircraft.gd) reads these. The placeholder 3D model
## (aircraft_model.gd) is built around the same wheel positions.

## Eras in the order the plane picker shows them.
const ERAS := [
	{"id": "trainer", "name": "Trainers"},
	{"id": "ww1", "name": "World War One (1914-1918)"},
	{"id": "interwar", "name": "Between the wars (1919-1938)"},
	{"id": "ww2", "name": "World War Two (1939-1945)"},
	{"id": "early_jet", "name": "Early jets and Korea (1944-1955)"},
	{"id": "cold_war", "name": "Cold War (1955-1990)"},
	{"id": "modern", "name": "Modern (1990-today)"},
	{"id": "airliner", "name": "Airliners"},
	{"id": "helicopter", "name": "Helicopters"},
]

## Catalog files: each holds PLANES (entries with "published" + "shape") that
## aircraft_derive.gd turns into full specs.
const CATALOGS := [
	preload("res://scripts/planes/ww1.gd"),
	preload("res://scripts/planes/ww2.gd"),
	preload("res://scripts/planes/cold_war.gd"),
	preload("res://scripts/planes/modern.gd"),
]

const Derive := preload("res://scripts/aircraft_derive.gd")

## Defaults for keys older hand-tuned specs do not set.
const DEFAULTS := {
	"engine_type": "inline",
	"gyro": 0.0,
	"prop_wash": 0.0,
	"gear_retractable": true,
	"has_canopy": true,
	"has_hook": true,
	"ground_pitch_deg": 0.0,
	"agl_offset": 2.08,
	"model": "kestrel",
	"stores": [],
	"thrust_dry": 0.0,
	"thrust_ab": 0.0,
	"tsfc_dry": 2.27e-5,   ## kg/(N s), ~0.8 lb/lbf/h
	"tsfc_ab": 5.7e-5,     ## ~2.0 lb/lbf/h for the reheat part
	"cd_wave": 0.0,
	"mach_crit": 0.85,
	"g_limit": 0.0,
	"tvc_power": 0.0,
}

## Hand-tuned planes (full specs).
const PLANES := {
	"kestrel": {
		"name": "Kestrel T-1",
		"era": "trainer",
		"year": 2026,
		"country": "Fictional",
		"role": "Trainer-fighter",
		"description": "Single-engine piston trainer-fighter. Tricycle gear, 4-notch flaps.",
		"mass_empty": 2650.0,
		"fuel_max": 420.0,            ## kg (about 580 litres of avgas)
		"fuel_burn_full": 0.075,      ## kg/s at full power (~270 kg/h)
		"inertia": Vector3(9500.0, 13000.0, 6500.0),  ## body x = pitch, y = yaw, z = roll (kg m^2)
		"wing_area": 20.0,
		"wing_span": 11.2,
		"oswald": 0.8,
		"cl0": 0.2,                   ## lift at zero angle of attack (camber + wing incidence)
		"cl_alpha": 4.8,              ## per radian
		"stall_deg": 15.0,
		"stall_neg_deg": -12.0,
		"cd0": 0.024,
		"cd_gear": 0.018,
		"cd_flaps": 0.05,             ## at full flaps
		"cl_flaps": 0.6,              ## extra lift at full flaps
		"flap_notches": [0.0, 0.33, 0.66, 1.0],   ## 0, 10, 20, 35 degrees
		"flap_max_deg": 35.0,
		"flap_speed_limit": 72.0,     ## m/s (~140 kt) white arc top
		"gear_speed_limit": 85.0,     ## m/s (~165 kt)
		"never_exceed": 160.0,        ## m/s (~310 kt) red line
		"power": 850000.0,            ## W (about 1,140 hp)
		"static_thrust": 15000.0,     ## N
		"prop_efficiency": 0.8,
		"idle_power": 0.04,
		"rpm_idle": 700.0,
		"rpm_max": 2700.0,
		# Control power (angular acceleration at reference speed) and damping.
		"ref_speed": 90.0,
		"roll_power": 7.0,
		"roll_damping": 3.2,
		"pitch_power": 4.5,
		"pitch_stability": 6.0,
		"pitch_damping": 3.0,
		"yaw_power": 1.8,
		"yaw_stability": 3.0,
		"yaw_damping": 1.6,
		"dihedral_effect": 1.6,
		"side_force": 1.2,
		"torque_yaw": 0.12,           ## left-turning tendency at high power, low speed
		# Control surface throws (for the visual model)
		"aileron_deg": 18.0,
		"elevator_deg": 22.0,
		"rudder_deg": 25.0,
		# Landing gear. Wheel centre positions with gear fully down (body space,
		# -Z forward, +Y up). Origin = centre of gravity.
		"wheels": [
			{"pos": Vector3(0.0, -1.83, -3.2), "radius": 0.25, "steer": true, "brake": false, "name": "Nose"},
			{"pos": Vector3(-1.75, -1.75, 0.35), "radius": 0.33, "steer": false, "brake": true, "name": "MainL"},
			{"pos": Vector3(1.75, -1.75, 0.35), "radius": 0.33, "steer": false, "brake": true, "name": "MainR"},
		],
		"suspension_k": 150000.0,
		"suspension_c": 12000.0,
		"suspension_travel": 0.28,
		"max_steer_deg": 35.0,
		"gear_time": 5.0,             ## seconds to retract or extend
		# Points that must never touch the ground (crash if they do).
		"crash_points": [
			Vector3(0, 0, -5.3),          # spinner
			Vector3(0, -1.35, -4.75),     # lowest propeller tip
			Vector3(-5.6, -0.1, 0.4),     # left wingtip
			Vector3(5.6, -0.1, 0.4),      # right wingtip
			Vector3(0, -0.85, -1.0),      # belly
			Vector3(0, -0.6, 2.5),        # rear belly
			Vector3(0, 0.1, 5.3),         # tail
		],
		"pilot_eye": Vector3(0.0, 1.04, 0.76),
	},
}


static var _cache := {}


## Full spec of a plane (hand-tuned or derived from its catalog entry).
static func get_plane(id: String) -> Dictionary:
	if _cache.has(id):
		return _cache[id]
	var spec := {}
	if PLANES.has(id):
		spec = PLANES[id].duplicate(true)
		spec.id = id
	else:
		for cat in CATALOGS:
			if cat.PLANES.has(id):
				spec = Derive.build(id, cat.PLANES[id])
				spec.era = cat.ERA
				break
	if spec.is_empty():
		push_warning("Unknown plane '%s', using the Kestrel" % id)
		return get_plane("kestrel")
	for k in DEFAULTS:
		if not spec.has(k):
			spec[k] = DEFAULTS[k]
	_cache[id] = spec
	return spec


## Every plane id, grouped by era in ERAS order.
static func all_ids() -> Array:
	var out := []
	for era in ERAS:
		out.append_array(ids_in_era(era.id))
	return out


static func ids_in_era(era: String) -> Array:
	var out := []
	for id in PLANES:
		if PLANES[id].get("era", "") == era:
			out.append(id)
	for cat in CATALOGS:
		if cat.ERA == era:
			var ids: Array = cat.PLANES.keys()
			ids.sort_custom(func(a, b): return cat.PLANES[a].get("year", 0) < cat.PLANES[b].get("year", 0))
			out.append_array(ids)
	return out


static func era_name(era: String) -> String:
	for e in ERAS:
		if e.id == era:
			return e.name
	return era
