extends Node3D

const Derive := preload("res://scripts/aircraft_derive.gd")
## Realistic-style flight model for one aircraft.
##
## - Forces: lift (with stall), drag (parasite + induced + gear + flaps), thrust
##   from engine power and a propeller, gravity, landing-gear springs with tyre
##   friction, brakes and nose-wheel steering.
## - Rotation: control power and natural stability scale with dynamic pressure,
##   so the plane is sluggish when slow and can stall and drop a wing.
## - Fuel burns with power and the plane gets lighter.
##
## Controls are plain variables (in_pitch, in_roll, ...). A local PlayerInput
## node writes them now; for multiplayer a network node can write them instead,
## and get_state()/apply_state() carry the rest.

signal crashed(reason: String)
signal touched_down(sink_rate: float)
signal hook_caught(wire: int)

const G := 9.81
const AircraftData := preload("res://scripts/aircraft_data.gd")

var plane_id := "kestrel"
var spec: Dictionary
var world  ## world.gd (height_at)

# ---- controls (-1..1 unless noted). Positive: nose up, roll right, nose right.
var in_pitch := 0.0
var in_roll := 0.0
var in_yaw := 0.0
var throttle := 0.0          ## 0..1 lever
var brakes := 0.0            ## 0..1
var trim := 0.0              ## -1..1 elevator trim
var flap_notch := 0
var gear_cmd_down := true
var canopy_cmd_open := false
var hook_cmd_down := false   ## tailhook lever
var auto_rudder := true      ## assist: rudder cancels sideslip

# ---- systems
var flaps := 0.0             ## 0..1 actual position
var gear := 1.0              ## 0 = up, 1 = down
var canopy := 0.0            ## 0 = closed, 1 = open
var hook := 0.0              ## 0 = stowed, 1 = down
var hooked := 0              ## arresting wire caught (1-4), 0 = none
var power := 0.0             ## 0..1 engine output (lags the lever)
var rpm := 0.0
var fuel := 0.0
var engine_running := true

# ---- physics state
var velocity := Vector3.ZERO     ## world space, m/s
var omega := Vector3.ZERO        ## body space angular velocity (rad/s)
var crashed_flag := false
var on_ground := false
var wheel_compression: Array[float] = [0.0, 0.0, 0.0]
var wheel_spin: Array[float] = [0.0, 0.0, 0.0]

# ---- readouts for gauges / HUD (updated every physics step)
var airspeed := 0.0          ## true airspeed m/s
var ias := 0.0               ## indicated airspeed m/s
var altitude := 0.0          ## metres above sea level
var agl := 0.0               ## metres above ground
var vspeed := 0.0            ## m/s
var aoa := 0.0               ## radians
var slip := 0.0              ## radians
var g_load := 1.0
var stall_warning := false
var stalled := false
var heading := 0.0           ## degrees 0..360
var pitch_deg := 0.0
var bank_deg := 0.0
var turn_rate := 0.0         ## deg/s

var _elev_eff := 0.0
var _rud_eff := 0.0
var _ail_eff := 0.0
var _rng := RandomNumberGenerator.new()
var _hook_prev := Vector3.ZERO
var on_carrier := false      ## wheels on a carrier deck
var last_thrust := 0.0       ## N, for readouts and tests
var mach := 0.0              ## flight Mach number
var afterburner := 0.0       ## 0..1 reheat light-up (jets with afterburners)
var _fuel_flow := 0.0        ## kg/s, set by the engine model
var last_drag := 0.0         ## N

const HOOK_PIVOT := Vector3(0.0, -0.38, 3.6)
const HOOK_LEN := 2.0
const HOOK_UP_DEG := -8.0      ## stowed: tucked up under the tail
const HOOK_DOWN_DEG := 53.0    ## down: tip just touches the deck in a level attitude


var store_mass := 0.0         ## bombs, rockets, tanks still attached (stores.gd)
var store_drag := 0.0         ## extra drag coefficient from attached stores


func _ready() -> void:
	set_plane(plane_id)


## Switch to another aircraft type (see aircraft_data.gd). Call a spawn_* after.
func set_plane(id: String) -> void:
	spec = AircraftData.get_plane(id)
	plane_id = spec.id
	fuel = spec.fuel_max
	var n: int = spec.wheels.size()
	wheel_compression.resize(n)
	wheel_compression.fill(0.0)
	wheel_spin.resize(n)
	wheel_spin.fill(0.0)


func mass() -> float:
	return spec.mass_empty + fuel + store_mass


## Final approach speed: 1.3 x stall with full flaps at the current weight.
func approach_speed() -> float:
	var cl_max: float = spec.get("cl_max", spec.cl0 + spec.cl_alpha * deg_to_rad(spec.stall_deg))
	var flap_cl: float = spec.cl_flaps if spec.flap_notches.size() > 1 else 0.0
	# 1.3 x stall, but no slower than the lift at about 13 deg angle of attack:
	# low-aspect deltas only reach their cl_max far beyond a sane approach attitude.
	var cl_app := minf((cl_max + flap_cl) / 1.69, float(spec.cl0) + float(spec.cl_alpha) * deg_to_rad(13.0) + flap_cl)
	return sqrt(2.0 * mass() * 9.81 / (1.225 * spec.wing_area * cl_app))


# ---------------------------------------------------------------- spawn

## Parked on the runway, engine idling, brakes on.
func spawn_on_ground(pos: Vector3, heading_deg: float) -> void:
	_reset_common()
	var wheel: Dictionary = spec.wheels[0] if spec.wheels[0].name.begins_with("Main") else spec.wheels[1]
	var ground_clear: float = -(wheel.pos.y - wheel.radius)
	# Tail-draggers sit nose-high on their main wheels and tail skid.
	var pitch := deg_to_rad(spec.ground_pitch_deg)
	var lift_main: float = (wheel.pos as Vector3).z * sin(pitch)
	var b := Basis(Vector3.UP, deg_to_rad(-heading_deg)) * Basis(Vector3.RIGHT, pitch)
	global_transform = Transform3D(b, pos + Vector3.UP * (ground_clear * cos(pitch) + lift_main - 0.05))
	velocity = Vector3.ZERO
	gear = 1.0
	gear_cmd_down = true
	flap_notch = mini(1, spec.flap_notches.size() - 1)
	flaps = spec.flap_notches[flap_notch]
	throttle = 0.0
	brakes = 1.0
	on_ground = true


## In the air, level, gear up, at a cruising speed.
func spawn_in_air(pos: Vector3, heading_deg: float, speed: float) -> void:
	_reset_common()
	global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(-heading_deg)), pos)
	velocity = -global_basis.z * speed
	gear = 0.0 if spec.gear_retractable else 1.0
	gear_cmd_down = not spec.gear_retractable
	flap_notch = 0
	flaps = 0.0
	throttle = 0.7
	power = 0.7


func _reset_common() -> void:
	crashed_flag = false
	omega = Vector3.ZERO
	fuel = spec.fuel_max
	engine_running = true
	canopy = 0.0
	canopy_cmd_open = false
	hook = 0.0
	hook_cmd_down = false
	hooked = 0
	on_carrier = false
	trim = 0.0
	in_pitch = 0.0
	in_roll = 0.0
	in_yaw = 0.0
	power = 0.0
	rpm = spec.rpm_idle


# ---------------------------------------------------------------- systems

func set_flap_notch(n: int) -> void:
	flap_notch = clampi(n, 0, spec.flap_notches.size() - 1)


func toggle_gear() -> bool:
	if not spec.gear_retractable:
		return false  # fixed undercarriage
	if gear_cmd_down and on_ground:
		return false  # weight on wheels: the gear lever is locked
	gear_cmd_down = not gear_cmd_down
	return true


func _update_systems(dt: float) -> void:
	flap_notch = clampi(flap_notch, 0, spec.flap_notches.size() - 1)  # after a plane switch
	var flap_target: float = spec.flap_notches[flap_notch]
	flaps = move_toward(flaps, flap_target, dt / 4.0)
	gear = move_toward(gear, 1.0 if gear_cmd_down else 0.0, dt / spec.gear_time)
	canopy = move_toward(canopy, 1.0 if canopy_cmd_open and spec.has_canopy else 0.0, dt / 2.5)
	hook = move_toward(hook, 1.0 if hook_cmd_down and spec.has_hook else 0.0, dt / 1.5)
	if hooked and not hook_cmd_down:
		hooked = 0  # raising the hook drops the wire

	if fuel <= 0.0:
		fuel = 0.0
		engine_running = false
	var target: float = (spec.idle_power + (1.0 - spec.idle_power) * throttle) if engine_running else 0.0
	# Jet engines spool up much more slowly than piston engines.
	power = move_toward(power, target, dt * (0.35 if is_jet() else 0.8))
	# Afterburner: the last few percent of throttle, once the core is at full power.
	var want_ab: bool = is_jet() and spec.thrust_ab > spec.thrust_dry and engine_running and throttle > 0.97 and power > 0.95
	afterburner = move_toward(afterburner, 1.0 if want_ab else 0.0, dt / (1.2 if want_ab else 0.4))
	var rpm_target: float = lerpf(spec.rpm_idle, spec.rpm_max, clampf((power - spec.idle_power) / (1.0 - spec.idle_power), 0.0, 1.0)) if engine_running else 0.0
	# Windmilling: airflow keeps the propeller turning slowly with the engine off.
	if not engine_running:
		rpm_target = airspeed * 8.0
	rpm = move_toward(rpm, rpm_target, dt * 1500.0)
	fuel -= (_fuel_flow if is_jet() else spec.fuel_burn_full * power) * dt


# ---------------------------------------------------------------- physics

func _physics_process(delta: float) -> void:
	if crashed_flag:
		return
	_update_systems(delta)
	# Two sub-steps keep the stiff landing-gear springs stable.
	var steps := 2
	var dt := delta / steps
	for i in steps:
		_step(dt)
		if crashed_flag:
			return
	_update_readouts(delta)


func is_jet() -> bool:
	return spec.get("engine_type", "") == "jet"


## Engine power available at air density rho, as a fraction of rated power.
## A supercharged engine keeps full power up to its critical altitude.
func power_lapse(rho: float) -> float:
	if spec.has("crit_alt_m"):
		return minf(1.0, rho / _air_density(spec.crit_alt_m))
	return rho / 1.225


func _air_density(h: float) -> float:
	return 1.225 * exp(-maxf(h, 0.0) / 8500.0)


func _step(dt: float) -> void:
	var b := global_basis
	var m := mass()
	var inertia: Vector3 = spec.inertia
	var v := velocity.length()
	var vb := b.transposed() * velocity  # body-space velocity
	var rho := _air_density(global_position.y)
	var q := 0.5 * rho * v * v
	var q_ref: float = 0.5 * 1.225 * spec.ref_speed * spec.ref_speed
	var qn := q / q_ref
	var vn: float = v / spec.ref_speed

	# Angle of attack and sideslip.
	var alpha := 0.0
	var beta := 0.0
	if v > 1.0:
		alpha = atan2(-vb.y, -vb.z)
		beta = atan2(vb.x, -vb.z)
		if vb.z > 0.0:  # flying backwards (tail slide): keep numbers sane
			alpha = clampf(alpha, -PI / 2, PI / 2)
	aoa = alpha
	slip = beta

	# --- lift coefficient with stall
	var stall := deg_to_rad(spec.stall_deg - 3.0 * flaps)
	var stall_neg := deg_to_rad(spec.stall_neg_deg)
	var a_lin := clampf(alpha, stall_neg, stall)
	var cl_lin: float = spec.cl0 + spec.cl_alpha * a_lin + spec.cl_flaps * flaps
	var over := 0.0
	if alpha > stall:
		over = alpha - stall
	elif alpha < stall_neg:
		over = stall_neg - alpha
	var stall_blend := smoothstep(0.0, deg_to_rad(5.0), over)
	var cl_post: float = 1.15 * sin(2.0 * alpha) + spec.cl_flaps * flaps * 0.5
	var cl := lerpf(cl_lin, cl_post, stall_blend)
	stalled = stall_blend > 0.5
	stall_warning = alpha > stall - deg_to_rad(3.0) and v > 5.0 and not on_ground

	# --- drag coefficient
	var ar: float = spec.wing_span * spec.wing_span / spec.wing_area
	var k: float = 1.0 / (PI * ar * spec.oswald)
	# Ground effect: less induced drag within one wingspan of the ground.
	var ge := clampf(agl / spec.wing_span, 0.0, 1.0)
	k *= lerpf(0.55, 1.0, ge)
	mach = v / Derive.speed_of_sound(global_position.y)
	var cd: float = spec.cd0 + Derive.wave_drag(spec, mach) + spec.cd_gear * gear + spec.cd_flaps * flaps + k * cl * cl + 1.1 * pow(sin(alpha), 2)
	cd += canopy * 0.01 + store_drag

	var force := Vector3.DOWN * m * G
	if v > 0.5:
		var vdir := velocity / v
		var right := b.x
		var lift_dir := right.cross(vdir).normalized()
		var side_dir := b.x
		force += lift_dir * (q * spec.wing_area * cl)
		force += -vdir * (q * spec.wing_area * cd)
		last_drag = q * spec.wing_area * cd
		force += side_dir * (q * spec.wing_area * -spec.side_force * beta * 0.5)

	# --- thrust (power-limited propeller, weaker in thin air)
	var dens_ratio := rho / 1.225
	var thrust := 0.0
	_fuel_flow = 0.0
	if engine_running and is_jet():
		var jt := Derive.jet_thrust(spec, rho, mach, power, afterburner)
		thrust = jt.x + jt.y
		# Thrust-specific fuel consumption: ~0.8 lb/lbf/h dry, ~2 with reheat.
		_fuel_flow = jt.x * spec.tsfc_dry + jt.y * spec.tsfc_ab
	elif engine_running:
		var p_avail: float = spec.power * power * power_lapse(rho)
		var eta: float = spec.prop_efficiency
		if spec.has("prop_eta_low"):
			eta = lerpf(spec.prop_eta_low, eta, clampf((v - spec.prop_v_low) / (spec.prop_v_high - spec.prop_v_low), 0.0, 1.0))
		thrust = minf(spec.static_thrust * power, eta * p_avail / maxf(v, 1.0))
	force += -b.z * thrust
	last_thrust = thrust

	# --- control effectiveness and rotation (accelerations in rad/s^2)
	var p_rate := -omega.z  # roll right +
	var q_rate := omega.x   # pitch up +
	var r_rate := -omega.y  # yaw right +
	_ail_eff = clampf(in_roll, -1.0, 1.0)
	_elev_eff = clampf(in_pitch + trim * 0.35, -1.0, 1.0)
	# g limiter (fly-by-wire or a pilot respecting the limit): cap the elevator at
	# the angle of attack that pulls the plane's g limit at this dynamic pressure.
	if spec.get("g_limit", 0.0) > 0.0 and q > 1.0 and not on_ground:
		var a_g: float = (spec.g_limit * m * G / (q * spec.wing_area) - spec.cl0) / spec.cl_alpha
		var e_max: float = maxf(a_g * spec.pitch_stability / spec.pitch_power, 0.15)
		_elev_eff = clampf(_elev_eff, -e_max * 0.5, e_max)
	_rud_eff = clampf(in_yaw, -1.0, 1.0)
	if auto_rudder and not on_ground:
		_rud_eff = clampf(_rud_eff + beta * 6.0 + _ail_eff * 0.15, -1.0, 1.0)

	var p_dot: float = spec.roll_power * _ail_eff * qn - spec.roll_damping * vn * p_rate - spec.dihedral_effect * beta * qn
	# Propeller slipstream blows over the tail, so rudder and elevator work at
	# low speed with the engine running (lets tail-draggers raise the tail and steer).
	var qn_tail := maxf(qn, power * spec.prop_wash) if engine_running else qn
	var q_dot: float = spec.pitch_power * _elev_eff * qn_tail - spec.pitch_stability * alpha * qn - spec.pitch_damping * vn * q_rate - 0.35 * flaps * qn
	# Thrust vectoring: the nozzles add pitch authority, mostly at low speed
	# where the tail runs out of air (F-22 style post-stall handling).
	if spec.get("tvc_power", 0.0) > 0.0 and not on_ground:
		q_dot += spec.tvc_power * clampf(in_pitch, -1.0, 1.0) * last_thrust / (m * G) * clampf(1.0 - qn, 0.0, 1.0)
	var r_dot: float = spec.yaw_power * _rud_eff * qn_tail + spec.yaw_stability * beta * qn - spec.yaw_damping * vn * r_rate
	# Propeller torque / P-factor: pulls left at high power and low speed.
	r_dot -= spec.torque_yaw * power * clampf(1.0 - v / 60.0, 0.0, 1.0) * (1.0 if engine_running else 0.0)
	# Rotary engines (the whole engine spins): gyroscopic precession. Pulling
	# the nose up swings it right; yawing right pushes the nose down.
	if spec.gyro > 0.0:
		var spin: float = spec.gyro * rpm / spec.rpm_max
		q_dot -= spin * r_rate
		r_dot += spin * q_rate
	# Stall: ailerons lose bite, a wing drops toward the yaw, can enter a spin.
	if stall_blend > 0.0:
		p_dot *= 1.0 - 0.6 * stall_blend
		p_dot += stall_blend * (r_rate * 3.0 + beta * 6.0 + _rng.randf_range(-0.6, 0.6)) * clampf(qn * 4.0, 0.2, 1.5)

	var ang_acc := Vector3(q_dot, -r_dot, -p_dot)

	# --- landing gear
	var torque := Vector3.ZERO  # world space
	on_ground = false
	on_carrier = false
	if gear > 0.98 and world:
		var wheels: Array = spec.wheels
		for i in wheels.size():
			var w: Dictionary = wheels[i]
			var wf := _wheel_force(w, i, b, dt)
			if wf.size() > 0:
				force += wf[0]
				torque += (wf[1] - global_position).cross(wf[0])
	else:
		wheel_compression.fill(0.0)

	# --- tailhook and arresting wire
	force += _hook_force(b, m, thrust)

	# --- integrate
	velocity += force / m * dt
	var torque_b := b.transposed() * torque
	ang_acc += Vector3(torque_b.x / inertia.x, torque_b.y / inertia.y, torque_b.z / inertia.z)
	omega += ang_acc * dt
	omega = omega.limit_length(6.0)
	global_position += velocity * dt
	var ang := omega.length() * dt
	if ang > 0.0:
		global_basis = (global_basis * Basis(omega.normalized(), ang)).orthonormalized()

	if on_ground:
		if _air_time > 1.0:
			touched_down.emit(-velocity.y)
		_air_time = 0.0
	else:
		_air_time += dt

	_check_crash()


## Returns [force_world, contact_point_world] or [] when the wheel is in the air.
func _wheel_force(w: Dictionary, i: int, b: Basis, dt: float) -> Array:
	var travel: float = spec.suspension_travel
	var centre := global_position + b * (w.pos as Vector3)
	var ground := _surface(centre)
	var bottom: float = centre.y - w.radius
	var pen := ground - bottom
	if pen <= 0.0:
		wheel_compression[i] = 0.0
		return []
	on_ground = true
	var contact := Vector3(centre.x, ground, centre.z)
	# Point velocity relative to the surface (a carrier deck moves).
	var deck_v: Vector3 = world.surface_velocity(contact) if world.has_method("surface_velocity") else Vector3.ZERO
	if deck_v != Vector3.ZERO:
		on_carrier = true
	var pv := velocity - deck_v + b * omega.cross(b.transposed() * (contact - global_position))
	if pen > travel + 0.12:
		var over_deck := ground > maxf(world.height_at(centre.x, centre.z), 0.0) + 1.0
		_crash("Hit the back of the carrier (ramp strike)" if over_deck and pen > 1.5 else "Landing gear collapsed")
		return []
	wheel_compression[i] = clampf(pen / travel, 0.0, 1.0)
	var n := maxf(spec.suspension_k * pen - spec.suspension_c * pv.y, 0.0)
	if pen > travel:  # bottomed out: very stiff
		n += spec.suspension_k * 8.0 * (pen - travel)

	# Wheel rolling direction (nose wheel steers with the rudder, less when fast).
	var fwd := -b.z
	if w.steer:
		var steer_amt: float = deg_to_rad(spec.max_steer_deg) * clampf(1.0 - (velocity - deck_v).length() / 40.0, 0.15, 1.0)
		# A tail wheel or skid behind the centre of gravity steers the other way.
		var dir := -1.0 if (w.pos as Vector3).z > 0.0 else 1.0
		fwd = fwd.rotated(b.y, -in_yaw * steer_amt * dir)
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
	var lat := Vector3.UP.cross(fwd).normalized()
	var v_long := pv.dot(fwd)
	var v_lat := pv.dot(lat)
	wheel_spin[i] += v_long / w.radius * dt

	var skid: bool = w.get("skid", false)
	var mu_lat := 0.6 if skid else 0.9
	var f_lat := clampf(-v_lat * n * 2.5, -mu_lat * n, mu_lat * n)
	var roll_res := 0.3 if skid else 0.02
	var brake_amt := brakes * 0.75 if w.brake else 0.0
	var f_long := -clampf(v_long * 4.0, -1.0, 1.0) * (roll_res + brake_amt) * n
	return [Vector3.UP * n + lat * f_lat + fwd * f_long, contact]


func _ground_height(x: float, z: float) -> float:
	return maxf(world.height_at(x, z), 0.0) if world else 0.0


## Height of whatever is under p: terrain, sea, or a carrier deck.
func _surface(p: Vector3) -> float:
	if world and world.has_method("surface_height"):
		return world.surface_height(p)
	return _ground_height(p.x, p.z)


## World position of the tailhook tip.
func hook_tip() -> Vector3:
	var a := deg_to_rad(lerpf(HOOK_UP_DEG, HOOK_DOWN_DEG, hook))
	var local: Vector3 = spec.get("hook_pivot", HOOK_PIVOT) + Vector3(0.0, -sin(a), cos(a)) * spec.get("hook_len", HOOK_LEN)
	return global_position + global_basis * local


func _hook_force(b: Basis, m: float, thrust: float) -> Vector3:
	var tip := hook_tip()
	var carrier = world.get("carrier") if world else null
	if carrier == null or hook < 0.95 or not spec.has_hook:
		_hook_prev = tip
		return Vector3.ZERO
	if hooked == 0:
		var w: int = carrier.wire_caught(_hook_prev, tip)
		_hook_prev = tip
		if w > 0:
			hooked = w
			hook_caught.emit(w)
		else:
			return Vector3.ZERO
	# The wire pays out against hydraulic brakes: strong pull opposite the
	# motion over the deck, enough to stop the plane in roughly 40-60 m.
	var rel: Vector3 = velocity - carrier.point_velocity(global_position)
	rel.y = 0.0
	var v := rel.length()
	if v < 0.5:
		return -rel * m * 2.0  # holding: the wire keeps the plane from rolling
	var decel := clampf(v * v / (2.0 * 45.0), 6.0, 32.0)
	var pull := decel * m + maxf(thrust, 0.0)
	return -rel / v * pull


func _check_crash() -> void:
	if not world:
		return
	var b := global_basis
	var gear_up := gear < 0.98
	var carrier = world.get("carrier")
	for p in spec.crash_points:
		var wp := global_position + b * (p as Vector3)
		if carrier and carrier.hits_island(wp):
			_crash("Hit the carrier's island")
			return
		var surf := _surface(wp)
		var h: float = world.height_at(wp.x, wp.z)
		if wp.y < surf:
			if surf > maxf(h, 0.0) + 1.0:
				if gear_up and b.y.y > 0.9 and (velocity - carrier.point_velocity(wp)).length() < 40.0:
					_crash("Belly landing on the carrier: the gear was up")
				else:
					_crash("Crashed into the carrier")
			elif h < 0.0:
				_crash("Ditched in the water")
			elif gear_up and velocity.length() < 40.0 and b.y.y > 0.9:
				_crash("Belly landing: the gear was up")
			else:
				_crash("Crashed into the ground")
			return
	if global_position.y < 0.5 and _surface(global_position) <= 0.01:
		_crash("Ditched in the water")


func _crash(reason: String) -> void:
	if crashed_flag:
		return
	crashed_flag = true
	velocity = Vector3.ZERO
	omega = Vector3.ZERO
	crashed.emit(reason)


# ---------------------------------------------------------------- readouts

func _update_readouts(delta: float) -> void:
	var b := global_basis
	airspeed = velocity.length()
	ias = airspeed * sqrt(_air_density(global_position.y) / 1.225)
	altitude = global_position.y
	agl = global_position.y - _surface(global_position) - spec.agl_offset
	vspeed = velocity.y
	var fwd := -b.z
	heading = fposmod(rad_to_deg(atan2(fwd.x, -fwd.z)), 360.0)
	pitch_deg = rad_to_deg(asin(clampf(fwd.y, -1.0, 1.0)))
	bank_deg = rad_to_deg(atan2(-b.x.y, b.y.y))
	turn_rate = rad_to_deg(-omega.y) if not on_ground else 0.0
	# Load factor: specific force along the body up axis, in g.
	var accel := (velocity - _last_velocity) / maxf(delta, 0.0001)
	_last_velocity = velocity
	var spec_force := accel + Vector3.UP * G
	g_load = lerpf(g_load, spec_force.dot(b.y) / G, 0.2)


var _last_velocity := Vector3.ZERO
var _air_time := 0.0


## Visual control surface positions (-1..1) for the 3D model.
func surface_inputs() -> Vector3:
	return Vector3(_ail_eff, _elev_eff, _rud_eff)


# ---------------------------------------------------------------- multiplayer hooks

## Everything another computer needs to draw this plane. Small on purpose.
func get_state() -> Dictionary:
	return {
		"p": global_position, "r": global_basis.get_rotation_quaternion(), "v": velocity,
		"c": Vector3(_ail_eff, _elev_eff, _rud_eff), "f": flaps, "g": gear, "k": canopy, "rpm": rpm, "h": hook,
	}


func apply_state(s: Dictionary) -> void:
	global_position = s.p
	global_basis = Basis(s.r as Quaternion)
	velocity = s.v
	var c: Vector3 = s.c
	_ail_eff = c.x
	_elev_eff = c.y
	_rud_eff = c.z
	flaps = s.f
	gear = s.g
	canopy = s.k
	rpm = s.rpm
	hook = s.get("h", 0.0)
