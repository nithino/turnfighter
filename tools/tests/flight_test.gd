extends Node
## Automated takeoff/climb/turn/stall test. Run:
##   godot --headless --path . -- --test-script=res://tools/tests/flight_test.gd
# Scripted takeoff / climb / turn / stall / landing-ish test. Prints readouts.
var main
var t := 0.0
var phase := ""
func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().physics_frame.connect(_tick)

func log_state():
	var p = main.plane
	print("%5.1fs %-10s ias %5.1f kt alt %6.1f ft agl %5.1f vs %6.0f fpm pitch %5.1f bank %6.1f aoa %5.1f g %4.1f gnd %s gear %.2f flaps %.2f thr %.2f rpm %4d fuel %5.1f stall %s hdg %5.1f x %.0f z %.0f" % [t, phase, p.ias*1.944, p.altitude*3.281, p.agl, p.vspeed*196.85, p.pitch_deg, p.bank_deg, rad_to_deg(p.aoa), p.g_load, p.on_ground, p.gear, p.flaps, p.throttle, p.rpm, p.fuel, p.stalled, p.heading, p.global_position.x, p.global_position.z])

var _last := -1.0
func _tick():
	var p = main.plane
	if not main.input: return
	main.input.set_physics_process(false)
	main.input.set_process_unhandled_input(false)
	t += 1.0/120.0
	if p.crashed_flag:
		print("CRASHED at ", t); log_state(); get_tree().quit(); return
	# --- script
	if t < 2.0:
		phase = "parked"
	elif t < 30.0:
		phase = "takeoff"
		p.brakes = 0.0; p.throttle = 1.0
		var ias_kt = p.ias * 1.944
		# keep heading with rudder
		var herr = wrapf(p.heading - 0.0, -180, 180)
		p.in_yaw = clampf(-herr * 0.3, -1, 1)
		if ias_kt > 80:
			p.in_pitch = clampf((10.0 - p.pitch_deg) * 0.1, -1, 1)
		p.in_roll = clampf(-p.bank_deg * 0.05, -1, 1)
		if p.agl > 30 and p.gear_cmd_down: p.toggle_gear()
	elif t < 45.0:
		phase = "climb"
		p.set_flap_notch(0)
		p.in_pitch = clampf((8.0 - p.pitch_deg) * 0.1, -1, 1)
		p.in_roll = clampf(-p.bank_deg * 0.05, -1, 1)
		p.in_yaw = 0
	elif t < 60.0:
		phase = "turn45"
		p.throttle = 0.8
		p.in_roll = clampf((45.0 - p.bank_deg) * 0.05, -1, 1)
		p.in_pitch = clampf((3.0 - p.pitch_deg) * 0.1 + 0.25, -1, 1)
	elif t < 70.0:
		phase = "level"
		p.in_roll = clampf(-p.bank_deg * 0.05, -1, 1)
		p.in_pitch = clampf((0.0 - p.pitch_deg) * 0.1, -1, 1)
	elif t < 90.0:
		phase = "stall"
		p.throttle = 0.0
		p.in_roll = clampf(-p.bank_deg * 0.05, -1, 1)
		p.in_pitch = 1.0 if t < 85 else -0.5
	elif t < 110.0:
		phase = "recover"
		p.throttle = 1.0
		p.in_roll = clampf(-p.bank_deg * 0.05, -1, 1)
		p.in_pitch = clampf((5.0 - p.pitch_deg) * 0.08, -1, 1)
	else:
		log_state(); print("DONE"); get_tree().quit(); return
	if t - _last >= 1.0:
		_last = t
		log_state()
