extends RefCounted
## Aircraft definitions. Every plane is data, so more free planes can be added
## by copying an entry and changing numbers (and later pointing "model" at a
## Blender .glb). Units: SI (kg, m, N, W, seconds, radians unless *_deg).
##
## The flight model (aircraft.gd) reads these. The placeholder 3D model
## (aircraft_model.gd) is built around the same wheel positions.

const PLANES := {
	"kestrel": {
		"name": "Kestrel T-1",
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


static func get_plane(id: String) -> Dictionary:
	return PLANES.get(id, PLANES["kestrel"])
