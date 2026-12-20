extends Node
## Automated approach and landing test. Run:
##   godot --headless --path . -- --test-script=res://tools/tests/landing_test.gd
var main
var t := 0.0
var phase := ""
var _last := -1.0
func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	main.spawn_air()
	main.plane.touched_down.connect(func(s): print("TOUCHDOWN sink ", s*196.85, " fpm at t=", t, " ias ", main.plane.ias*1.944))
	get_tree().physics_frame.connect(_tick)
func log_state():
	var p = main.plane
	print("%5.1fs %-8s ias %5.1f kt agl %6.1f vs %6.0f pitch %5.1f bank %5.1f aoa %5.1f gnd %s gear %.2f flaps %.2f thr %.2f x %.0f z %.0f comp %.2f %.2f %.2f" % [t, phase, p.ias*1.944, p.agl, p.vspeed*196.85, p.pitch_deg, p.bank_deg, rad_to_deg(p.aoa), p.on_ground, p.gear, p.flaps, p.throttle, p.global_position.x, p.global_position.z, p.wheel_compression[0], p.wheel_compression[1], p.wheel_compression[2]])
func _tick():
	var p = main.plane
	main.input.set_physics_process(false)
	main.input.set_process_unhandled_input(false)
	t += 1.0/120.0
	if p.crashed_flag:
		print("CRASHED"); log_state(); get_tree().quit(); return
	var ias = p.ias*1.944
	# lateral: hold x=0 using bank
	var want_hdg = clampf(-p.global_position.x * 0.3, -15, 15)  # heading offset deg (x>0 -> head left)
	var herr = wrapf(want_hdg - wrapf(p.heading, -180, 180), -180, 180)
	var want_bank = clampf(herr * 2.0, -20, 20)
	if not p.on_ground:
		p.in_roll = clampf((want_bank - p.bank_deg) * 0.05, -1, 1)
	if t < 3:
		phase = "setup"
		p.throttle = 0.3
		p.set_flap_notch(1)
		if not p.gear_cmd_down: p.toggle_gear()
		p.in_pitch = clampf((0 - p.vspeed) * 0.05 + 0.1, -1, 1)
	elif p.agl > 6 and not p.on_ground:
		phase = "approach"
		p.set_flap_notch(3)
		# glide slope 3 deg toward z=-500 (touchdown point at z=+550)
		var dist = p.global_position.z - 550.0
		var target_alt = 10.0 + 2.08 + maxf(dist, 0) * tan(deg_to_rad(3.0))
		var target_vs = clampf((target_alt - p.global_position.y) * 0.1, -8, 3) - (p.airspeed * sin(deg_to_rad(3.0)))
		p.in_pitch = clampf((target_vs - p.vspeed) * 0.08 + 0.15, -1, 1)
		p.throttle = clampf(p.throttle + (90 - ias) * 0.002, 0.0, 1.0)
	elif not p.on_ground:
		phase = "flare"
		p.throttle = 0.0
		p.in_pitch = clampf((-1.0 - p.vspeed) * 0.15 + 0.2, -1, 1)
	else:
		phase = "rollout"
		p.throttle = 0.0
		p.in_pitch = 0.0
		p.in_roll = 0.0
		p.brakes = 1.0 if ias < 70 else 0.0
		p.in_yaw = clampf(-wrapf(p.heading, -180, 180) * 0.3, -1, 1)
		if p.airspeed < 0.3 and t > 20:
			log_state(); print("STOPPED OK"); get_tree().quit(); return
	if t > 200:
		log_state(); print("TIMEOUT"); get_tree().quit(); return
	if t - _last >= 2.0 or (phase in ["flare"] and t - _last >= 0.25):
		_last = t
		log_state()
