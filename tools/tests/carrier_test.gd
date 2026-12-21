extends Node
## Automated carrier test: deck takeoff, then a separate approach and trap.
## Run:  godot --headless --path . -- --test-script=res://tools/tests/carrier_test.gd
var main
var t := 0.0
var phase := ""
var _last := -1.0
var stage := "takeoff"
var caught := 0
var td := false
var result := []
var integ := 0.0
var taildragger := false
var rotate_v := 37.0
var app_kt := 80.0

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.get_environment("CARRIER_TEST") == "approach":
		stage = "approach"
		main.spawn_carrier_approach()
	else:
		main.spawn_carrier()
	main.plane.touched_down.connect(func(s): td = true; print("TOUCHDOWN sink %.0f fpm on_carrier %s hook %.2f" % [s*196.85, main.plane.on_carrier, main.plane.hook]))
	main.plane.hook_caught.connect(func(w): caught = w; print("HOOK CAUGHT wire ", w, " at t=", t))
	main.plane.crashed.connect(func(r): print("CRASH: ", r))
	get_tree().physics_frame.connect(_tick)
	taildragger = main.plane.spec.wheels.any(func(w): return w.name == "Tail")
	rotate_v = main.plane.approach_speed() / 1.3 * 1.15 if taildragger else 72.0 / 1.944
	app_kt = main.plane.approach_speed() * 1.944
	print("plane %s taildragger %s rotate %.0f kt approach %.0f kt" % [main.plane.spec.get("name", "?"), taildragger, rotate_v * 1.944, app_kt])

func deck_local(p: Vector3) -> Vector3:
	return main.world.carrier.global_transform.affine_inverse() * p

func rel_speed() -> float:
	var p = main.plane
	return (p.velocity - main.world.surface_velocity(p.global_position)).length()

func log_state():
	var p = main.plane
	var l := deck_local(p.global_position)
	print("%5.1fs %-9s ias %5.1f kt rel %5.1f agl %6.1f vs %6.0f pitch %5.1f bank %5.1f gnd %s deck x %6.1f y %6.1f z %7.1f hook %.2f hooked %d" % [t, phase, p.ias*1.944, rel_speed(), p.agl, p.vspeed*196.85, p.pitch_deg, p.bank_deg, p.on_ground, l.x, l.y, l.z, p.hook, p.hooked])

func finish(msg: String):
	result.append(msg)
	print(msg)

func _tick():
	var p = main.plane
	main.input.set_physics_process(false)
	main.input.set_process_unhandled_input(false)
	t += 1.0/120.0
	var c = main.world.carrier
	var l := deck_local(p.global_position)
	if p.crashed_flag:
		log_state(); finish("FAIL crashed in stage " + stage)
		_next(); return
	if stage == "takeoff":
		var hdg_err = wrapf(rad_to_deg(atan2(-c.global_basis.z.x, c.global_basis.z.z)) - p.heading, -180, 180)
		if t < 2.0:
			phase = "parked"
			p.brakes = 1.0
			p.throttle = 0.0
			if t > 1.9:
				print("parked drift rel speed %.3f m/s, deck x %.2f z %.2f" % [rel_speed(), l.x, l.z])
		elif t < 5.0:
			phase = "runup"
			p.brakes = 1.0
			p.throttle = 1.0
			p.in_pitch = 1.0 if taildragger else 0.0  # stick back or it noses over
		else:
			phase = "roll"
			p.brakes = 0.0
			p.throttle = 1.0
			if taildragger:
				# Tail-draggers are unstable on the ground: hold heading with rate damping, don't chase the centreline.
				p.in_yaw = clampf(hdg_err * 0.3 + p.omega.y * 0.5, -1, 1)
			else:
				var lat_v: float = main.world.carrier.global_basis.x.dot(p.velocity - main.world.surface_velocity(p.global_position))
				p.in_yaw = clampf(-l.x * 0.15 - lat_v * 0.4 + hdg_err * 0.05, -1, 1)
			p.in_roll = clampf(-p.bank_deg * 0.1 + p.omega.z * 0.3, -1, 1)  # hold wings level against torque
			p.in_pitch = 0.0
			if taildragger:
				# Stick back to keep the tail planted, then ease forward to lift it.
				p.in_pitch = 0.6 if p.ias < 15.0 else clampf((2.0 - p.pitch_deg) * 0.1, -0.6, 0.6)
			if p.ias > rotate_v:
				p.in_pitch = clampf((8.0 - p.pitch_deg) * 0.1, -1, 1)
			if not p.on_ground:
				phase = "airborne"
				p.in_pitch = clampf((10.0 - p.pitch_deg) * 0.1, -1, 1)
				p.in_roll = clampf(-p.bank_deg * 0.05, -1, 1)
			if phase == "airborne" and p.agl > 30:
				log_state(); finish("PASS takeoff, left deck at t=%.1f" % t)
				_next(); return
		if t > 60:
			log_state(); finish("FAIL takeoff timeout"); _next(); return
	else:
		# Approach: hold deck centreline and a 3.5 deg glide toward the wires.
		var fwd: Vector3 = -c.global_basis.z
		var target_z := 96.0  # between wires 2 and 3
		var dist := l.z - target_z
		var tip_y: float = deck_local(p.hook_tip()).y  # (for debugging)
		var hdg_c = rad_to_deg(atan2(fwd.x, -fwd.z))
		var want_hdg = hdg_c - clampf(l.x * 0.5, -12, 12)  # right of the centreline: steer left
		var herr = wrapf(want_hdg - p.heading, -180, 180)
		var want_bank = clampf(herr * 2.0, -15, 15)
		if not p.on_ground:
			p.in_roll = clampf((want_bank - p.bank_deg) * 0.05, -1, 1)
		var ias = p.ias * 1.944
		if not p.on_ground and not p.hooked:
			phase = "approach"
			var target_y: float = c.DECK_Y + p.spec.agl_offset + maxf(dist, 0.0) * tan(deg_to_rad(3.5)) - 0.5
			var closing: float = p.velocity.dot(fwd) - c.speed
			var target_vs: float = clampf((target_y - l.y) * 0.5, -6, 3) - closing * tan(deg_to_rad(3.5))
			if dist < 0: target_vs = -3.0
			# Cascade: sink-rate error -> pitch attitude, then a damped pitch hold.
			# Gains are in attitude terms so they suit any plane's pitch authority.
			integ = clampf(integ + (target_vs - p.vspeed) * (1.0/120.0) * 0.4, -8.0, 12.0)
			var want_pitch := clampf(2.0 + (target_vs - p.vspeed) * 1.2 + integ, -10.0, 15.0)
			p.in_pitch = clampf((want_pitch - p.pitch_deg) * 0.06 - p.omega.x * 0.8, -1, 1)
			p.throttle = clampf(p.throttle + (app_kt - ias) * 0.003, 0.0, 1.0)
		else:
			phase = "trap" if p.hooked else "rollout"
			p.throttle = 0.0 if p.hooked else 1.0
			p.in_pitch = 0.0
			p.in_roll = 0.0
		if p.hooked and rel_speed() < 0.3 and phase == "trap":
			log_state(); finish("PASS trap on wire %d, stopped at deck z %.1f" % [p.hooked, l.z]); get_tree().quit(); return
		if td and not p.hooked and l.z < 40:
			log_state(); finish("FAIL bolter (no wire)"); get_tree().quit(); return
		if t > 150:
			log_state(); finish("FAIL approach timeout"); get_tree().quit(); return
	if t - _last >= 2.0 or (phase in ["trap", "roll"] and t - _last >= 0.5) or (phase == "approach" and l.z < 400 and t - _last >= 0.5):
		_last = t
		log_state()

func _next():
	if stage == "takeoff":
		stage = "approach"
		t = 0.0
		_last = -1.0
		main.spawn_carrier_approach()
	else:
		get_tree().quit()
