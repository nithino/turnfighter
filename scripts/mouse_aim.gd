extends RefCounted
## Mouse steering: the mouse moves an aim point, and this flies the plane toward
## it by banking into the turn and holding the nose on the point. It only writes
## the stick and rudder, so the plane still obeys the full flight model.
## The Unreal version has the same logic in unreal/.../Core/TfMouseAim.cpp.

const G := 9.81

var heading := 0.0   ## degrees, 0 = north
var pitch := 0.0     ## degrees above the horizon
var _hold := 0.0     ## integral term: the stick position that holds the turn


## Put the aim point straight ahead of the plane.
func reset(p) -> void:
	heading = p.heading
	pitch = 0.0 if p.on_ground else p.pitch_deg
	_hold = 0.0


## Right and up in degrees.
func move(right: float, up: float) -> void:
	heading = fposmod(heading + right, 360.0)
	pitch = clampf(pitch + up, -80.0, 80.0)


func direction() -> Vector3:
	var h := deg_to_rad(heading)
	var p := deg_to_rad(pitch)
	return Vector3(sin(h) * cos(p), sin(p), -cos(h) * cos(p))


## Writes in_pitch, in_roll and in_yaw. Call once before each physics step.
func fly(p, dt: float) -> void:
	var s: Dictionary = p.spec
	var head_err := wrapf(heading - p.heading, -180.0, 180.0)
	var stall_speed: float = p.approach_speed() / 1.3
	if p.on_ground:
		# Steer with the wheels, keep the wings level, lift the nose once fast enough.
		p.in_yaw = clampf(head_err * 0.12 + rad_to_deg(p.omega.y) * 0.03, -1.0, 1.0)
		p.in_roll = clampf(-p.bank_deg * 0.05, -1.0, 1.0)
		var rotate: bool = p.ias > stall_speed * 1.15 and pitch > 2.0
		p.in_pitch = clampf((clampf(pitch, 0.0, 10.0) - p.pitch_deg) * 0.1, 0.0, 1.0) if rotate else 0.0
		_hold = 0.0
		return

	var v := maxf(p.airspeed, 15.0)
	# Turn: pick the bank angle that gives the wanted turn rate, then roll to it.
	# The steepest bank is what 70 % of the lift available at this speed can hold level.
	var cl_max: float = s.cl0 + s.cl_alpha * deg_to_rad(s.stall_deg)
	var lift_g: float = 0.5 * 1.225 * p.ias * p.ias * s.wing_area * cl_max / (p.mass() * G)
	var max_g: float = minf(s.g_limit * 0.8, 5.5) if s.g_limit > 0.0 else 4.0
	var max_bank := rad_to_deg(acos(1.0 / clampf(lift_g * 0.7, 1.06, max_g)))
	var turn_rate := deg_to_rad(head_err) * 0.9
	var want_bank := clampf(rad_to_deg(atan(v * turn_rate / G)), -max_bank, max_bank)
	var roll_auth: float = maxf(s.roll_power / maxf(s.roll_damping, 0.1), 0.3)  # rad/s at full stick
	var want_roll := clampf(deg_to_rad(wrapf(want_bank - p.bank_deg, -180.0, 180.0)) * 2.5, -roll_auth, roll_auth)
	var roll_rate: float = -p.omega.z
	p.in_roll = clampf((want_roll + (want_roll - roll_rate) * 0.4) / (roll_auth * clampf(v / s.ref_speed, 0.35, 1.5)), -1.0, 1.0)

	# Pitch: follow the aim point, but do not climb steeper than the speed allows.
	var max_climb := lerpf(2.0, 80.0, clampf((p.ias / stall_speed - 1.15) / 0.6, 0.0, 1.0))
	var pitch_err := deg_to_rad(minf(pitch, max_climb) - p.pitch_deg)
	var bank := deg_to_rad(clampf(p.bank_deg, -80.0, 80.0))
	var level_turn := G / v * sin(bank) * tan(bank)  # pitch rate of a level turn
	var want_rate := clampf(pitch_err * 1.5, -0.5, 0.7) * maxf(cos(bank), 0.3) + level_turn
	var rate_err: float = want_rate - p.omega.x
	var rho: float = p._air_density(p.global_position.y)
	var qn := clampf(rho * v * v / (1.225 * s.ref_speed * s.ref_speed), 0.08, 2.0)
	var gain: float = 1.0 / (s.pitch_power * qn)
	_hold = clampf(_hold + rate_err * 6.0 * gain * s.pitch_damping * dt, -1.0, 1.0)
	var stick := _hold + rate_err * 4.0 * gain
	# Ease off before the wing stalls.
	var room: float = s.stall_deg - 3.0 * p.flaps - 3.0 - rad_to_deg(p.aoa)
	var limit := clampf(s.pitch_stability * p.aoa / s.pitch_power + room * 0.08, -1.0, 1.0)
	if stick > limit:
		stick = limit
		_hold = minf(_hold, limit)
	p.in_pitch = clampf(stick, -1.0, 1.0)
	p.in_yaw = 0.0  # auto-rudder keeps the turn coordinated
