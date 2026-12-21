extends RefCounted
## World War One (1914-1918) planes.
##
## "published" = real figures from the sources listed per plane (Wikipedia
## specification sections, which cite Bruce, Lamberton, Gray & Thetford and
## similar references). Anything not published is listed under "estimated".
## "shape" = geometry for the code-built model and the landing gear, estimated
## from three-view drawings and photos. Body axes: -Z forward, +Y up, origin at
## the centre of gravity, metres.
##
## aircraft_derive.gd turns each entry into flight-model coefficients.

const ERA := "ww1"

const PLANES := {
	"sopwith_camel": {
		"name": "Sopwith Camel F.1",
		"year": 1917,
		"country": "United Kingdom",
		"role": "Fighter",
		"insignia": "uk",
		"description": "Twitchy and fast-turning. The rotary engine spins the whole plane right much faster than left.",
		"paint": [Color(0.33, 0.31, 0.19), Color(0.36, 0.34, 0.21), Color(0.55, 0.42, 0.25)],
		"sources": ["https://en.wikipedia.org/wiki/Sopwith_Camel"],
		"published": {
			"length": 5.72, "span": 8.53, "height": 2.59, "wing_area": 21.5,
			"mass_empty": 422.0, "mass_gross": 659.0,
			"engine": "Clerget 9B rotary", "engine_type": "rotary", "power_kw": 97.0, "rpm_max": 1250.0,
			"top_speed_kmh": 182.0, "top_speed_alt_m": 1000.0,
			"stall_kmh": 77.0, "climb_ms": 5.51, "ceiling_m": 5800.0, "endurance_h": 2.5,
		},
		"estimated": ["top speed altitude (not published; 1,000 m assumed)", "fuel load (from endurance)", "roll rate", "geometry"],
		"handling": {"roll_rate_dps": 110.0, "pitch_stability": 3.5, "gyro": 0.7, "torque_yaw": 0.2},
		"guns": [
			{"name": "Vickers", "pos": Vector3(-0.12, 0.62, -0.9), "rate": 500.0, "speed": 744.0},
			{"name": "Vickers", "pos": Vector3(0.12, 0.62, -0.9), "rate": 500.0, "speed": 744.0},
		],
		"stores": [
			{"type": "bomb", "name": "Cooper 25 lb bomb", "mass": 11.3, "pos": Vector3(-0.21, -0.55, 0.05)},
			{"type": "bomb", "name": "Cooper 25 lb bomb", "mass": 11.3, "pos": Vector3(-0.07, -0.55, 0.05)},
			{"type": "bomb", "name": "Cooper 25 lb bomb", "mass": 11.3, "pos": Vector3(0.07, -0.55, 0.05)},
			{"type": "bomb", "name": "Cooper 25 lb bomb", "mass": 11.3, "pos": Vector3(0.21, -0.55, 0.05)},
		],
		"shape": {
			"fuselage": {"nose_z": -1.95, "tail_z": 3.55, "width": 0.78, "height": 0.95, "tail_y": 0.12, "nose": "rotary", "cowl_r": 0.5, "hump": true},
			"wings": [
				{"span": 8.53, "chord": 1.37, "y": 0.98, "le_z": -0.78, "dihedral": 0.0, "ailerons": true, "cutout": true},
				{"span": 8.53, "chord": 1.37, "y": -0.5, "le_z": -0.32, "dihedral": 5.0, "ailerons": true},
			],
			"struts": {"type": "pair", "at": [0.62]},
			"tail": {"z": 2.75, "span": 2.95, "chord": 0.85, "fin": true, "fin_h": 0.72, "fin_chord": 0.75, "rudder_h": 1.0, "rudder_chord": 0.55},
			"prop_d": 2.59, "prop_z": -2.05, "blades": 2,
			"cockpit_z": 0.55, "eye_y": 0.78,
			"gear": {"track": 1.52, "main_z": -0.82, "wheel_r": 0.33, "tail_z": 3.2, "ground_angle_deg": 11.0},
		},
	},
	"fokker_dr1": {
		"name": "Fokker Dr.I",
		"year": 1917,
		"country": "Germany",
		"role": "Fighter",
		"insignia": "de",
		"description": "The Red Baron's triplane. Slow but climbs and turns very well.",
		"paint": [Color(0.72, 0.07, 0.05), Color(0.72, 0.07, 0.05), Color(0.95, 0.95, 0.92)],
		"sources": ["https://en.wikipedia.org/wiki/Fokker_Dr.I"],
		"published": {
			"length": 5.77, "span": 7.19, "height": 2.95, "wing_area": 18.7,
			"mass_empty": 406.0, "mass_gross": 586.0,
			"engine": "Oberursel Ur.II rotary", "engine_type": "rotary", "power_kw": 82.0, "rpm_max": 1200.0,
			"top_speed_kmh": 180.0, "top_speed_alt_m": 2600.0,
			"stall_kmh": 72.0, "climb_ms": 5.7, "ceiling_m": 6100.0, "endurance_h": 1.5,
		},
		"estimated": ["fuel load (from range)", "roll rate", "geometry"],
		"handling": {"roll_rate_dps": 95.0, "pitch_stability": 4.0, "yaw_stability": 2.2, "gyro": 0.5},
		"guns": [
			{"name": "Spandau", "pos": Vector3(-0.12, 0.6, -0.95), "rate": 450.0, "speed": 870.0},
			{"name": "Spandau", "pos": Vector3(0.12, 0.6, -0.95), "rate": 450.0, "speed": 870.0},
		],
		"stores": [],
		"shape": {
			"fuselage": {"nose_z": -1.9, "tail_z": 3.7, "width": 0.76, "height": 0.9, "tail_y": 0.1, "nose": "rotary", "cowl_r": 0.5},
			"wings": [
				{"span": 7.19, "chord": 1.0, "y": 1.22, "le_z": -0.62, "dihedral": 0.0, "ailerons": true},
				{"span": 6.23, "chord": 1.0, "y": 0.38, "le_z": -0.45, "dihedral": 0.0, "ailerons": false},
				{"span": 5.7, "chord": 1.0, "y": -0.48, "le_z": -0.3, "dihedral": 0.0, "ailerons": false},
			],
			"axle_wing": {"span": 1.7, "chord": 0.55},
			"struts": {"type": "single", "at": [0.7]},
			"tail": {"z": 2.85, "span": 2.0, "chord": 0.95, "fin": false, "rudder_h": 1.05, "rudder_chord": 0.75},
			"prop_d": 2.62, "prop_z": -2.0, "blades": 2,
			"cockpit_z": 0.6, "eye_y": 0.78,
			"gear": {"track": 1.6, "main_z": -0.72, "wheel_r": 0.35, "tail_z": 3.35, "ground_angle_deg": 12.0},
		},
	},
	"spad_xiii": {
		"name": "SPAD S.XIII",
		"year": 1917,
		"country": "France",
		"role": "Fighter",
		"insignia": "fr",
		"description": "Fast, strong and heavy. Dives well, turns less tightly than the rotary planes.",
		"paint": [Color(0.55, 0.47, 0.32), Color(0.78, 0.74, 0.62), Color(0.15, 0.25, 0.55)],
		"sources": ["https://en.wikipedia.org/wiki/SPAD_S.XIII"],
		"published": {
			"length": 6.25, "span": 8.25, "height": 2.6, "wing_area": 21.11,
			"mass_empty": 601.5, "mass_gross": 856.5,
			"engine": "Hispano-Suiza 8B V8", "engine_type": "inline", "power_kw": 150.0, "rpm_max": 1550.0,
			"top_speed_kmh": 211.0, "top_speed_alt_m": 1000.0,
			"ceiling_m": 6800.0, "endurance_h": 2.0,
		},
		"estimated": ["stall speed (cl_max 1.25)", "fuel load (from endurance)", "roll rate", "propeller rpm (geared engine)", "geometry"],
		"handling": {"roll_rate_dps": 75.0, "pitch_stability": 6.5},
		"guns": [
			{"name": "Vickers", "pos": Vector3(-0.12, 0.6, -1.0), "rate": 500.0, "speed": 744.0},
			{"name": "Vickers", "pos": Vector3(0.12, 0.6, -1.0), "rate": 500.0, "speed": 744.0},
		],
		"stores": [],
		"shape": {
			"fuselage": {"nose_z": -2.05, "tail_z": 4.0, "width": 0.8, "height": 1.0, "tail_y": 0.12, "nose": "radiator_round", "cowl_r": 0.48},
			"wings": [
				{"span": 8.25, "chord": 1.45, "y": 0.95, "le_z": -0.62, "dihedral": 2.5, "ailerons": true},
				{"span": 7.8, "chord": 1.3, "y": -0.48, "le_z": -0.42, "dihedral": 2.5, "ailerons": false},
			],
			"struts": {"type": "pair", "at": [0.36, 0.7]},
			"tail": {"z": 3.15, "span": 2.9, "chord": 0.9, "fin": true, "fin_h": 0.8, "fin_chord": 0.8, "rudder_h": 1.05, "rudder_chord": 0.6},
			"prop_d": 2.5, "prop_z": -2.15, "blades": 2,
			"cockpit_z": 0.6, "eye_y": 0.82,
			"gear": {"track": 1.6, "main_z": -0.85, "wheel_r": 0.37, "tail_z": 3.65, "ground_angle_deg": 11.0},
		},
	},
	"fokker_dvii": {
		"name": "Fokker D.VII",
		"year": 1918,
		"country": "Germany",
		"role": "Fighter",
		"insignia": "de",
		"description": "Gentle stall and good at high angles. Often called the best fighter of the war.",
		"paint": [Color(0.38, 0.33, 0.45), Color(0.5, 0.45, 0.28), Color(0.92, 0.92, 0.9)],
		"sources": ["https://en.wikipedia.org/wiki/Fokker_D.VII"],
		"published": {
			"length": 6.954, "span": 8.9, "height": 2.75, "wing_area": 20.5,
			"mass_empty": 670.0, "mass_gross": 906.0,
			"engine": "Mercedes D.IIIa inline-6", "engine_type": "inline", "power_kw": 130.0, "rpm_max": 1600.0,
			"top_speed_kmh": 189.0, "top_speed_alt_m": 1000.0,
			"climb_ms": 3.92, "ceiling_m": 6000.0, "endurance_h": 1.5,
		},
		"estimated": ["top speed altitude (not published; 1,000 m assumed)", "stall speed (thick wing, cl_max 1.35)", "fuel load (from range)", "roll rate", "geometry"],
		"handling": {"roll_rate_dps": 80.0, "cl_max": 1.35, "pitch_stability": 6.0},
		"guns": [
			{"name": "Spandau", "pos": Vector3(-0.12, 0.66, -1.1), "rate": 450.0, "speed": 870.0},
			{"name": "Spandau", "pos": Vector3(0.12, 0.66, -1.1), "rate": 450.0, "speed": 870.0},
		],
		"stores": [],
		"shape": {
			"fuselage": {"nose_z": -2.2, "tail_z": 4.6, "width": 0.8, "height": 1.1, "tail_y": 0.12, "nose": "radiator_car", "cowl_r": 0.5},
			"wings": [
				{"span": 8.9, "chord": 1.55, "y": 1.02, "le_z": -0.78, "dihedral": 0.0, "ailerons": true, "thick": 0.12},
				{"span": 7.0, "chord": 1.05, "y": -0.52, "le_z": -0.35, "dihedral": 0.0, "ailerons": false, "thick": 0.12},
			],
			"axle_wing": {"span": 1.75, "chord": 0.45},
			"struts": {"type": "n", "at": [0.68]},
			"tail": {"z": 3.75, "span": 3.0, "chord": 1.0, "fin": true, "fin_h": 0.55, "fin_chord": 0.8, "rudder_h": 1.0, "rudder_chord": 0.6},
			"prop_d": 2.8, "prop_z": -2.3, "blades": 2,
			"cockpit_z": 0.7, "eye_y": 0.88,
			"gear": {"track": 1.7, "main_z": -0.9, "wheel_r": 0.38, "tail_z": 4.25, "ground_angle_deg": 11.0},
		},
	},
	"nieuport_17": {
		"name": "Nieuport 17",
		"year": 1916,
		"country": "France",
		"role": "Fighter",
		"insignia": "fr",
		"description": "Light and agile sesquiplane. Carries Le Prieur rockets on its wing struts.",
		"paint": [Color(0.74, 0.74, 0.71), Color(0.8, 0.8, 0.77), Color(0.15, 0.25, 0.55)],
		"sources": ["https://en.wikipedia.org/wiki/Nieuport_17"],
		"published": {
			"length": 5.8, "span": 8.16, "height": 2.4, "wing_area": 14.75,
			"mass_empty": 375.0, "mass_gross": 560.0,
			"engine": "Le Rhône 9Ja rotary", "engine_type": "rotary", "power_kw": 82.0, "rpm_max": 1200.0,
			"top_speed_kmh": 170.0, "top_speed_alt_m": 0.0,
			"ceiling_m": 5300.0, "endurance_h": 1.75,
		},
		"estimated": ["top speed altitude (not published; sea level assumed)", "stall speed (cl_max 1.2)", "fuel load (from endurance)", "roll rate", "geometry"],
		"handling": {"roll_rate_dps": 95.0, "cl_max": 1.2, "pitch_stability": 4.5, "gyro": 0.4},
		"guns": [
			{"name": "Vickers", "pos": Vector3(0.0, 0.6, -0.9), "rate": 500.0, "speed": 744.0},
		],
		"stores": [
			{"type": "rocket", "name": "Le Prieur rocket", "mass": 2.5, "pos": Vector3(-2.55, 0.25, -0.35)},
			{"type": "rocket", "name": "Le Prieur rocket", "mass": 2.5, "pos": Vector3(-2.45, 0.05, -0.35)},
			{"type": "rocket", "name": "Le Prieur rocket", "mass": 2.5, "pos": Vector3(-2.35, -0.15, -0.35)},
			{"type": "rocket", "name": "Le Prieur rocket", "mass": 2.5, "pos": Vector3(-2.25, -0.35, -0.35)},
			{"type": "rocket", "name": "Le Prieur rocket", "mass": 2.5, "pos": Vector3(2.55, 0.25, -0.35)},
			{"type": "rocket", "name": "Le Prieur rocket", "mass": 2.5, "pos": Vector3(2.45, 0.05, -0.35)},
			{"type": "rocket", "name": "Le Prieur rocket", "mass": 2.5, "pos": Vector3(2.35, -0.15, -0.35)},
			{"type": "rocket", "name": "Le Prieur rocket", "mass": 2.5, "pos": Vector3(2.25, -0.35, -0.35)},
		],
		"shape": {
			"fuselage": {"nose_z": -1.85, "tail_z": 3.85, "width": 0.74, "height": 0.9, "tail_y": 0.1, "nose": "rotary", "cowl_r": 0.48, "spinner": true},
			"wings": [
				{"span": 8.16, "chord": 1.2, "y": 0.92, "le_z": -0.62, "dihedral": 0.0, "sweep": 2.0, "ailerons": true},
				{"span": 7.8, "chord": 0.72, "y": -0.46, "le_z": -0.2, "dihedral": 2.0, "sweep": 2.0, "ailerons": false},
			],
			"struts": {"type": "v", "at": [0.66]},
			"tail": {"z": 3.05, "span": 2.7, "chord": 0.8, "fin": false, "rudder_h": 1.05, "rudder_chord": 0.7},
			"prop_d": 2.4, "prop_z": -1.95, "blades": 2,
			"cockpit_z": 0.5, "eye_y": 0.76,
			"gear": {"track": 1.6, "main_z": -0.72, "wheel_r": 0.33, "tail_z": 3.5, "ground_angle_deg": 11.0},
		},
	},
}
