extends RefCounted
## Turns a plane's published figures into the coefficients the flight model
## (aircraft.gd) needs, so every plane in the game can be added as data.
##
## Input: a "catalog entry" with
##   - "published": real figures (weights, wing, engine, top speed, stall, ...)
##   - "shape": geometry the code-built model and the landing gear use
##   - optional "handling" overrides (roll rate, stability) and "estimated" notes
## Output: a full spec dictionary in the same format as the hand-tuned Kestrel.
##
## The main trick: drag (cd0) is solved so the simulated top speed equals the
## published top speed at the published altitude, and maximum lift is solved
## from the published stall speed. tools/tests/spec_test.gd then flies every
## plane and checks the result.
##
## Units: SI. Body axes: -Z forward, +Y up, origin = centre of gravity.

const G := 9.81
const RHO0 := 1.225
const PILOT_KG := 80.0

## Brake specific fuel consumption, kg per kWh at full power.
const BSFC := {"rotary": 0.38, "inline": 0.30, "radial": 0.30}


static func air_density(h: float) -> float:
	# Same model as aircraft.gd.
	return RHO0 * exp(-maxf(h, 0.0) / 8500.0)


## Speed of sound (m/s) at height h, ISA temperature, constant above 11 km.
static func speed_of_sound(h: float) -> float:
	return 20.05 * sqrt(maxf(288.15 - 0.0065 * maxf(h, 0.0), 216.65))


## Transonic and supersonic wave drag coefficient at Mach m.
static func wave_drag(sp: Dictionary, m: float) -> float:
	var mcrit: float = sp.get("mach_crit", 0.85)
	var peak: float = sp.get("cd_wave", 0.0)
	if peak <= 0.0 or m <= mcrit:
		return 0.0
	if m < 1.05:
		return peak * smoothstep(mcrit, 1.05, m)
	return peak * pow(1.05 / m, 0.8)


## Jet thrust (N) at density rho and Mach m, for core power 0..1 and afterburner 0..1.
## Dry thrust falls with density; afterburning thrust gains more from ram air.
static func jet_thrust(sp: Dictionary, rho: float, m: float, pwr: float, ab: float) -> Vector2:
	var lapse := pow(rho / 1.225, 0.75)
	var dry: float = sp.thrust_dry * pwr * lapse * (1.0 + 0.15 * m)
	var reheat: float = (sp.thrust_ab - sp.thrust_dry) * ab * lapse * (1.0 + 1.5 * m)
	return Vector2(dry, reheat)


## Lift curve slope per radian (Helmbold), reduced for biplane/triplane interference.
## sweep_deg: quarter-chord sweep (DATCOM form; 0 gives Helmbold).
static func lift_slope(ar: float, wings: int, sweep_deg := 0.0) -> float:
	var t := tan(deg_to_rad(sweep_deg))
	var a := TAU * ar / (2.0 + sqrt(ar * ar * (1.0 + t * t) + 4.0))
	if wings == 2:
		a *= 0.88
	elif wings >= 3:
		a *= 0.82
	return a


## Height of wing w's chord line at distance ax (>= 0) from the centre line.
## Handles plain dihedral and gull wings ("gull": {"at": fraction of half span,
## "inner": inner dihedral deg}; "dihedral" is then the outer panel's).
static func wing_y(w: Dictionary, ax: float) -> float:
	var outer := deg_to_rad(w.get("dihedral", 0.0))
	if w.has("gull"):
		var brk: float = w.gull.at * w.span * 0.5
		var inner := deg_to_rad(w.gull.inner)
		if ax < brk:
			return w.y + ax * tan(inner)
		return w.y + brk * tan(inner) + (ax - brk) * tan(outer)
	return w.y + ax * tan(outer)


static func build(id: String, e: Dictionary) -> Dictionary:
	var pub: Dictionary = e.published
	var sh: Dictionary = e.shape
	var hd: Dictionary = e.get("handling", {})
	var s := {}
	s.id = id
	for k in ["name", "description", "era", "year", "country", "role", "insignia", "paint", "stores", "guns", "estimated", "sources"]:
		if e.has(k):
			s[k] = e[k]
	s.published = pub
	s.shape = sh
	s.model = e.get("model", "parametric")

	var wings: Array = sh.wings
	var n_wings := wings.size()
	var span: float = pub.span
	var area: float = pub.wing_area
	var gross: float = pub.mass_gross
	var empty: float = pub.mass_empty
	var engine: String = pub.get("engine_type", "inline")
	var jet := engine == "jet"
	var power_w: float = 0.0 if jet else pub.power_kw * 1000.0
	s.engine_type = engine

	# ---- fuel and mass. "mass_empty" in the sim = everything except fuel and
	# stores (airframe + pilot + ammunition), so a full tank gives gross weight.
	var bsfc: float = BSFC.get(engine, 0.3)
	var burn_full: float = 0.0 if jet else pub.power_kw * bsfc / 3600.0            # kg/s
	if jet:
		s.thrust_dry = pub.thrust_dry_kn * 1000.0
		s.thrust_ab = pub.get("thrust_ab_kn", pub.thrust_dry_kn) * 1000.0
		s.tsfc_dry = hd.get("tsfc_dry", 2.27e-5)
		s.tsfc_ab = hd.get("tsfc_ab", 5.7e-5)
		burn_full = float(s.thrust_dry) * float(s.tsfc_dry)
	var fuel: float = pub.get("fuel_kg", 0.0)
	if fuel <= 0.0:
		var endurance: float = pub.get("endurance_h", 2.0)
		fuel = minf(burn_full * 0.7 * endurance * 3600.0, (gross - empty - PILOT_KG) * 0.75)
	# Published gross weight is taken as the clean weight: stores come on top.
	s.fuel_max = fuel
	s.fuel_burn_full = burn_full
	s.mass_empty = gross - fuel

	# ---- wing aerodynamics
	s.wing_area = area
	s.wing_span = span
	var ar := span * span / area
	s.oswald = [0.8, 0.8, 0.9, 0.95][mini(n_wings, 3)]
	s.cl_alpha = hd.get("cl_alpha", lift_slope(ar, n_wings, wings[0].get("sweep", 0.0)))
	s.cl0 = hd.get("cl0", 0.05 if jet else 0.25)
	var k_ind := 1.0 / (PI * ar * float(s.oswald))
	var w := gross * G
	var cl_max: float = hd.get("cl_max", 1.25)
	if pub.has("stall_kmh"):
		var vs: float = pub.stall_kmh / 3.6
		cl_max = 2.0 * w / (RHO0 * vs * vs * area)
	s.cl_max = cl_max
	s.stall_deg = rad_to_deg((cl_max - float(s.cl0)) / float(s.cl_alpha))
	s.stall_neg_deg = -maxf(float(s.stall_deg) - 3.0, 8.0)

	# ---- flaps (none on early planes)
	s.flap_notches = sh.get("flap_notches", [0.0] if not sh.has("flaps") else [0.0, 0.5, 1.0])
	s.flap_max_deg = sh.get("flap_max_deg", 0.0)
	s.cl_flaps = sh.get("cl_flaps", 0.6 if sh.has("flaps") else 0.0)
	s.cd_flaps = sh.get("cd_flaps", 0.06 if sh.has("flaps") else 0.0)

	# ---- engine and propeller
	if jet:
		_jet_engine(s, pub, sh, hd)
	else:
		_prop_engine(s, pub, sh, hd, engine, power_w)
	var cs_prop: bool = pub.get("constant_speed_prop", false)

	# ---- drag: solve cd0 so thrust = drag at the published top speed.
	var retract: bool = sh.get("gear_retractable", false)
	s.gear_retractable = retract
	s.cd_gear = (0.022 if jet else 0.018) if retract else 0.0   # fixed gear drag is part of cd0
	var h: float = pub.get("top_speed_alt_m", 0.0)
	var vmax: float = pub.top_speed_kmh / 3.6 if pub.has("top_speed_kmh") else pub.top_mach * speed_of_sound(h)
	s.top_speed_pub = vmax   # m/s, from km/h or Mach at the published altitude
	var rho := air_density(h)
	var q := 0.5 * rho * vmax * vmax
	var cl := w / (q * area)
	var alpha: float = (cl - float(s.cl0)) / float(s.cl_alpha)
	var thrust := 0.0
	if jet:
		s.cd_wave = hd.get("cd_wave", 0.02)
		s.mach_crit = hd.get("mach_crit", 0.88)
		var m_top := vmax / speed_of_sound(h)
		var jt := jet_thrust(s, rho, m_top, 1.0, 1.0)
		thrust = jt.x + jt.y
	else:
		var lapse := rho / RHO0
		if pub.has("crit_alt_m"):
			lapse = minf(1.0, rho / air_density(pub.crit_alt_m))
		thrust = minf(float(s.static_thrust), float(s.prop_efficiency) * power_w * lapse / vmax)
	var cd_need := thrust / (q * area) - k_ind * cl * cl - 1.1 * pow(sin(alpha), 2)
	var cd0 := cd_need
	if jet:
		# Fighter top speeds are set by transonic/supersonic drag (and inlet
		# limits), not by the subsonic airframe drag: keep a typical cd0 and
		# solve the wave drag peak so the published top speed is matched.
		cd0 = hd.get("cd0", 0.021)
		var unit := {"cd_wave": 1.0, "mach_crit": s.mach_crit}
		var shape_k := wave_drag(unit, vmax / speed_of_sound(h))
		if shape_k > 0.05 and not hd.has("cd_wave"):
			s.cd_wave = maxf((cd_need - cd0) / shape_k, 0.008)
		cd0 = cd_need - float(s.cd_wave) * shape_k
	if cd0 < 0.012:
		push_warning("%s: solved cd0 %.4f is implausibly low; check published figures" % [id, cd0])
		cd0 = 0.012
	s.cd0 = cd0

	# ---- climb: a fixed-pitch propeller is less efficient at climb speed than
	# at top speed. Solve that low-speed efficiency from the published climb rate.
	if pub.has("climb_ms") and not jet:
		var vs := sqrt(2.0 * w / (RHO0 * area * cl_max))
		var vy := vs * (1.7 if cs_prop else 1.45)
		var qy := 0.5 * RHO0 * vy * vy
		var cly := w / (qy * area)
		var ay := (cly - float(s.cl0)) / float(s.cl_alpha)
		var drag := qy * area * (cd0 + k_ind * cly * cly + 1.1 * pow(sin(ay), 2))
		var t_req := drag + w * float(pub.climb_ms) / vy
		s.prop_eta_low = clampf(t_req * vy / power_w, 0.3, float(s.prop_efficiency))
		s.prop_v_low = vy
		s.prop_v_high = vmax

	# ---- speed limits
	s.never_exceed = vmax * hd.get("vne_factor", 1.02 if jet else 1.45)
	s.flap_speed_limit = minf(vmax * 0.7, 130.0) if jet else vmax * 0.7
	s.gear_speed_limit = (minf(vmax * 0.75, 140.0) if jet else vmax * 0.75) if retract else 9999.0
	if jet:
		s.g_limit = hd.get("g_limit", 7.0)
		s.tvc_power = hd.get("tvc_power", 0.0)
	_after_drag(s, e, id, pub, sh, hd, wings, vmax, gross, span, jet)
	return s


static func _jet_engine(s: Dictionary, pub: Dictionary, sh: Dictionary, hd: Dictionary) -> void:
	s.power = 0.0
	s.rpm_max = 100.0   # shown as % RPM on the tachometer
	s.rpm_idle = 65.0
	s.idle_power = 0.05
	s.static_thrust = s.thrust_ab
	s.prop_efficiency = 0.0
	s.torque_yaw = 0.0
	s.prop_wash = 0.0
	s.gyro = 0.0


static func _prop_engine(s: Dictionary, pub: Dictionary, sh: Dictionary, hd: Dictionary, engine: String, power_w: float) -> void:
	s.power = power_w
	s.rpm_max = pub.get("rpm_max", 1400.0)
	s.rpm_idle = pub.get("rpm_idle", 400.0 if engine == "rotary" else 550.0)
	s.idle_power = 0.05
	var prop_d: float = sh.prop_d
	var disc := PI * prop_d * prop_d / 4.0
	var ideal_static := pow(power_w, 2.0 / 3.0) * pow(2.0 * RHO0 * disc, 1.0 / 3.0)
	s.static_thrust = ideal_static * hd.get("static_factor", 0.6)
	var cs_prop: bool = pub.get("constant_speed_prop", false)
	s.prop_efficiency = hd.get("prop_efficiency", 0.82 if cs_prop else 0.72)
	s.static_thrust *= 1.25 if cs_prop else 1.0
	if pub.has("crit_alt_m"):
		s.crit_alt_m = pub.crit_alt_m
	s.torque_yaw = hd.get("torque_yaw", 0.15 if engine == "rotary" else 0.08)
	s.prop_wash = hd.get("prop_wash", 0.15)
	s.gyro = hd.get("gyro", 0.45 if engine == "rotary" else 0.0)


static func _after_drag(s: Dictionary, e: Dictionary, id: String, pub: Dictionary, sh: Dictionary, hd: Dictionary, wings: Array, vmax: float, gross: float, span: float, jet: bool) -> void:
	# ---- mass distribution (radii of gyration as fractions of span and length)
	var length: float = pub.length
	s.inertia = Vector3(
		gross * pow(0.17 * length, 2),            # pitch
		gross * pow(0.2 * (span + length) * 0.5, 2),  # yaw
		gross * pow(0.13 * span, 2))              # roll

	# ---- control power and stability (accelerations at ref_speed, sea level)
	s.ref_speed = minf(vmax * 0.75, 220.0) if jet else vmax * 0.75
	var roll_rate := deg_to_rad(hd.get("roll_rate_dps", 90.0))
	s.roll_damping = hd.get("roll_damping", 3.2)
	s.roll_power = roll_rate * float(s.roll_damping)
	# Jets: control powers are given at a much higher reference speed, so they
	# need bigger numbers to rotate at take-off speed (powered controls).
	s.pitch_power = hd.get("pitch_power", 16.0 if jet else 4.5)
	s.pitch_stability = hd.get("pitch_stability", 18.0 if jet else 6.0)
	s.pitch_damping = hd.get("pitch_damping", 6.0 if jet else 3.0)
	s.yaw_power = hd.get("yaw_power", 1.8)
	s.yaw_stability = hd.get("yaw_stability", 3.0)
	s.yaw_damping = hd.get("yaw_damping", 1.6)
	s.dihedral_effect = hd.get("dihedral_effect", 1.6)
	s.side_force = hd.get("side_force", 1.4)
	s.aileron_deg = hd.get("aileron_deg", 20.0)
	s.elevator_deg = hd.get("elevator_deg", 24.0)
	s.rudder_deg = hd.get("rudder_deg", 28.0)

	# ---- landing gear: tricycle (nose_z given) or tail-dragger (tail skid/wheel)
	var gear: Dictionary = sh.gear
	var r: float = gear.wheel_r
	var prop_y: float = sh.get("thrust_y", 0.0)
	var prop_d: float = sh.get("prop_d", 0.0)
	var axle_y: float = gear.get("axle_y", prop_y - prop_d * 0.5 - 0.22 + r)
	var main_z: float = gear.main_z
	var track: float = gear.track
	var brakes: bool = gear.get("brakes", false)
	s.wheels = [
		{"pos": Vector3(-track * 0.5, axle_y, main_z), "radius": r, "steer": false, "brake": brakes, "name": "MainL"},
		{"pos": Vector3(track * 0.5, axle_y, main_z), "radius": r, "steer": false, "brake": brakes, "name": "MainR"},
	]
	var gp := 0.0
	if gear.has("nose_z"):
		# Level on the ground unless the nose leg is shorter or longer.
		gp = deg_to_rad(gear.get("ground_angle_deg", 0.0))
		var nose_r: float = gear.get("nose_r", r * 0.7)
		var nose_z: float = gear.nose_z
		var nose_contact_y := (axle_y - r) + (nose_z - main_z) * tan(gp)
		s.wheels.push_front({"pos": Vector3(0.0, nose_contact_y + nose_r, nose_z), "radius": nose_r, "steer": true, "brake": false, "name": "Nose"})
	else:
		gp = deg_to_rad(gear.get("ground_angle_deg", 11.0))
		var tail_z: float = gear.tail_z
		var tail_contact_y := (axle_y - r) + (tail_z - main_z) * tan(gp)
		var tail_r: float = gear.get("tail_r", 0.06)
		s.wheels.append({"pos": Vector3(0.0, tail_contact_y + tail_r, tail_z), "radius": tail_r, "steer": true, "brake": false, "skid": gear.get("skid", true), "retract": gear.get("tail_retract", false), "name": "Tail"})
	s.ground_pitch_deg = rad_to_deg(gp)
	s.agl_offset = -(axle_y - r)
	var load_frac := gross / 3070.0  # relative to the Kestrel the gear was tuned on
	s.suspension_k = 150000.0 * load_frac
	s.suspension_c = 12000.0 * load_frac
	s.suspension_travel = gear.get("travel", 0.18)
	s.max_steer_deg = gear.get("max_steer_deg", 20.0)
	s.gear_time = gear.get("time", 7.0)
	s.has_canopy = sh.has("canopy")
	s.has_hook = sh.has("hook")
	if s.has_hook:
		s.hook_pivot = sh.hook.pivot
		s.hook_len = sh.hook.len

	# ---- crash points: prop tip, wing tips, top wing (nose-over), belly, tail
	var pts := []
	var fus: Dictionary = sh.fuselage
	if jet:
		pts.append(Vector3(0.0, 0.0, fus.nose_z))  # nose tip
		pts.append(Vector3(0.0, -fus.height * 0.5, fus.tail_z - 0.3))  # tail scrape
	else:
		var prop_z: float = sh.prop_z
		pts.append(Vector3(0.0, prop_y - prop_d * 0.5, prop_z))
		pts.append(Vector3(0.0, prop_y, prop_z - 0.25))
	for wg in wings:
		var half: float = wg.span * 0.5
		var wy := wing_y(wg, half)
		var mid_z: float = wg.le_z + wg.get("tip_chord", wg.chord) * 0.5 + half * tan(deg_to_rad(wg.get("sweep", 0.0)))
		pts.append(Vector3(-half, wy, mid_z))
		pts.append(Vector3(half, wy, mid_z))
	var top: Dictionary = wings[0]
	pts.append(Vector3(0.0, top.y + 0.1, top.le_z + top.chord * 0.5))
	pts.append(Vector3(0.0, -fus.height * 0.5, 0.0))
	if jet:
		var tl: Dictionary = sh.tail
		pts.append(Vector3(0.0, fus.get("tail_y", 0.05) + tl.fin_h, tl.z + tl.fin_chord * 0.5))  # top of fin
	else:
		pts.append(Vector3(0.0, fus.get("tail_y", 0.05) + 0.9, fus.tail_z))  # top of rudder
	s.crash_points = pts
	s.pilot_eye = Vector3(0.0, sh.get("eye_y", fus.height * 0.5 + 0.28), sh.cockpit_z)
