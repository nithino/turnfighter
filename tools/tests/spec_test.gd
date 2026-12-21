extends Node
## Flies every catalog plane and compares the simulation with its published
## figures: top speed (level, full power, at the published altitude), stall
## speed (power off, slow deceleration) and a takeoff from the runway.
## Fails a plane when top speed or stall speed is more than TOL off.
## Run:
##   godot --headless --fixed-fps 120 --path . -- --test-script=res://tools/tests/spec_test.gd
## Optional: SPEC_TEST_ONLY=sopwith_camel to test one plane, SPEC_TEST_ERA=ww2 for one era.

const AircraftData := preload("res://scripts/aircraft_data.gd")
const TOL := 0.10

var main
var ids := []
var idx := -1
var stage := ""
var t := 0.0
var samples := []
var results := []
var row := {}
var vmax := 0.0
var vstall := 0.0
var start_z := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var only := OS.get_environment("SPEC_TEST_ONLY")
	var era := OS.get_environment("SPEC_TEST_ERA")
	for id in AircraftData.all_ids():
		var sp: Dictionary = AircraftData.get_plane(id)
		if sp.has("published") and (only == "" or only == id) and (era == "" or era == sp.era):
			ids.append(id)
	get_tree().physics_frame.connect(_tick)
	_next_plane()


func _next_plane() -> void:
	idx += 1
	if idx >= ids.size():
		_report()
		return
	var id: String = ids[idx]
	main.select_plane(id)
	if not main.plane.crashed.is_connected(_on_crash):
		main.plane.crashed.connect(_on_crash)
	main.input.set_physics_process(false)
	main.input.set_process_unhandled_input(false)
	var p = main.plane
	var pub: Dictionary = p.spec.published
	vmax = pub.top_speed_kmh / 3.6
	vstall = pub.get("stall_kmh", 0.0) / 3.6
	row = {"id": id, "name": p.spec.name}
	_start_top_speed()


func _start_top_speed() -> void:
	var p = main.plane
	stage = "top"
	t = 0.0
	samples.clear()
	p.spawn_in_air(Vector3(0, p.spec.published.get("top_speed_alt_m", 0.0) + 300.0, 4000), 0.0, vmax * 0.95)
	p.throttle = 1.0
	p.power = 1.0
	p.afterburner = 1.0 if p.is_jet() else 0.0
	_clean(p)


func _start_stall() -> void:
	var p = main.plane
	stage = "stall"
	t = 0.0
	p.spawn_in_air(Vector3(0, 1200.0, 4000), 0.0, minf(vmax * 0.6, p.approach_speed() * 1.6))
	p.throttle = 0.0
	p.power = 0.05
	_clean(p)


var climb_v := 0.0
var climb_pitch := 10.0
var energy_t0 := -1.0
var energy_h0 := 0.0
var energy_h1 := 0.0


## Full power at the best-climb speed the spec was fitted at.
func _start_climb(stall_ias: float) -> void:
	var p = main.plane
	stage = "climb"
	t = 0.0
	samples.clear()
	climb_pitch = 10.0
	energy_t0 = -1.0
	climb_v = p.spec.get("prop_v_low", stall_ias * 1.45)
	if p.is_jet():
		climb_v = minf(0.8 * 340.0, vmax * 0.9)  # jets: best climb near Mach 0.8 at sea level
	p.spawn_in_air(Vector3(0, 300.0, 4000), 0.0, climb_v)
	p.throttle = 1.0
	p.power = 1.0
	p.afterburner = 1.0 if p.is_jet() else 0.0
	_clean(p)


func _start_takeoff() -> void:
	stage = "takeoff"
	t = 0.0
	main.spawn_runway()
	# Jets take off with the first flap setting.
	if main.plane.is_jet() and main.plane.spec.flap_notches.size() > 1:
		main.plane.flap_notch = 1
		main.plane.flaps = main.plane.spec.flap_notches[1]
	start_z = main.plane.global_position.z
	row.takeoff = "no liftoff"


## Published figures are for a clean plane: no bombs or rockets hung on it.
func _clean(p) -> void:
	p.store_mass = 0.0
	p.store_drag = 0.0


func _hold_level(p, target_vs := 0.0) -> void:
	p.in_roll = clampf(-p.bank_deg * 0.05 - deg_to_rad(p.turn_rate) * 0.5, -1.0, 1.0)
	p.in_yaw = 0.0
	var err: float = target_vs - p.vspeed
	p.in_pitch = clampf(err * 0.08 - deg_to_rad(p.pitch_deg) * 0.0 - p.omega.x * 0.6, -1.0, 1.0)


func _tick() -> void:
	if idx >= ids.size() or idx < 0:
		return
	var p = main.plane
	t += 1.0 / 120.0
	match stage:
		"top":
			_hold_level(p)
			if t > 50.0:
				samples.append(p.airspeed)
			if t > 70.0:
				var v := 0.0
				for s in samples:
					v += s
				v /= samples.size()
				row.top_sim = v * 3.6
				row.top_pub = vmax * 3.6
				_start_stall()
		"stall":
			# Bleed speed at about 1 kt/s while holding altitude, until it stalls.
			var target_vs := 0.0
			_hold_level(p, target_vs)
			if p.stalled or p.vspeed < -6.0 or t > 120.0:
				row.stall_sim = p.ias * 3.6
				row.stall_pub = vstall * 3.6
				_start_climb(p.ias)
		"climb":
			p.in_roll = clampf(-p.bank_deg * 0.05, -1.0, 1.0)
			p.in_yaw = 0.0
			# Cascade: slow speed error -> pitch target, then a damped pitch hold.
			climb_pitch = clampf(climb_pitch + (p.ias - climb_v) * 0.4 * get_physics_process_delta_time(), -5.0, 35.0)
			p.in_pitch = clampf((climb_pitch - p.pitch_deg) * 0.06 - p.omega.x * 0.8, -1.0, 1.0)
			# Energy height (h + v^2/2g) rate ignores phugoid speed trades.
			if t > 15.0:
				var eh: float = p.global_position.y + p.airspeed * p.airspeed / 19.62
				if energy_t0 < 0.0:
					energy_t0 = t
					energy_h0 = eh
				energy_h1 = eh
				samples.append(p.vspeed)
			if OS.get_environment("SPEC_TEST_LOG") != "" and int(t * 120.0) % 600 == 0:
				print("climb %4.1fs tas %5.1f ias %5.1f vs %5.1f T %6.0f D %6.0f m %5.0f aoa %4.1f pitch %4.1f slip %4.1f power %.2f" % [t, p.airspeed, p.ias, p.vspeed, p.last_thrust, p.last_drag, p.mass(), rad_to_deg(p.aoa), p.pitch_deg, rad_to_deg(p.slip), p.power])
			if t > 35.0:
				row.climb_sim = (energy_h1 - energy_h0) / (t - energy_t0)
				row.climb_pub = main.plane.spec.published.get("climb_ms", 0.0)
				_start_takeoff()
		"takeoff":
			p.brakes = 0.0
			p.throttle = 1.0
			p.in_roll = clampf(-p.bank_deg * 0.05, -1.0, 1.0)
			p.in_yaw = clampf(-wrapf(p.heading, -180.0, 180.0) * 0.3 - p.omega.y * -0.5, -1.0, 1.0)
			var sp: Dictionary = p.spec
			var stall_v: float = sqrt(2.0 * p.mass() * 9.81 / (1.225 * sp.wing_area * sp.cl_max))
			if p.on_ground:
				# Stick forward to raise the tail, then rotate gently near flying speed.
				var tricycle: bool = sp.wheels.any(func(w): return w.name == "Nose")
				if tricycle:
					# Nose wheel stays down until rotation speed.
					p.in_pitch = 0.0 if p.ias < stall_v * 1.05 else clampf((12.0 - p.pitch_deg) * 0.08 - p.omega.x * 0.8, -0.3, 0.8)
				else:
					p.in_pitch = -0.5 if p.ias < stall_v * 0.8 else 0.35
			else:
				p.in_pitch = clampf(((12.0 if p.is_jet() else 8.0) - p.pitch_deg) * 0.06 - p.omega.x * (0.8 if p.is_jet() else 0.5), -1.0, 1.0)
			if OS.get_environment("SPEC_TEST_LOG") != "" and int(t * 120.0) % 60 == 0:
				print("%5.1fs ias %5.1f pitch %5.1f bank %5.1f hdg %5.1f agl %5.1f gnd %s comp %s in_p %.2f" % [t, p.ias * 3.6, p.pitch_deg, p.bank_deg, p.heading, p.agl, p.on_ground, str(p.wheel_compression), p.in_pitch])
			if p.crashed_flag:
				_finish_plane()
			elif not p.on_ground and p.agl > 15.0:
				row.takeoff = "ok, %d m roll+climb to 15 m" % int(absf(p.global_position.z - start_z))
				_finish_plane()
			elif t > 60.0:
				_finish_plane()


func _on_crash(reason: String) -> void:
	row.crash_reason = reason
	if stage == "takeoff":
		row.takeoff = "CRASHED: " + reason


func _finish_plane() -> void:
	results.append(row.duplicate())
	_next_plane()


func _report() -> void:
	var fails := 0
	print("\nSPEC TEST (tolerance %d%%)" % int(TOL * 100))
	for r in results:
		var top_err: float = (r.top_sim - r.top_pub) / r.top_pub
		var line := "%-22s top %5.1f km/h (pub %5.1f, %+4.1f%%)" % [r.name, r.top_sim, r.top_pub, top_err * 100.0]
		var ok := absf(top_err) <= TOL
		if r.stall_pub > 0.0:
			var st_err: float = (r.stall_sim - r.stall_pub) / r.stall_pub
			line += "  stall %5.1f km/h (pub %5.1f, %+4.1f%%)" % [r.stall_sim, r.stall_pub, st_err * 100.0]
			ok = ok and absf(st_err) <= TOL
		else:
			line += "  stall %5.1f km/h (no published figure)" % r.stall_sim
		ok = ok and r.takeoff.begins_with("ok")
		line += "  climb %.1f m/s" % r.climb_sim
		if r.climb_pub > 0.0:
			line += " (pub %.1f)" % r.climb_pub
		line += "  takeoff: %s  %s" % [r.takeoff, "PASS" if ok else "FAIL"]
		if not ok:
			fails += 1
		print(line)
	print("SPEC TEST %s (%d of %d planes failed)" % ["PASSED" if fails == 0 else "FAILED", fails, results.size()])
	get_tree().quit(1 if fails > 0 else 0)
