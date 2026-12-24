extends Node
## Flies several planes with mouse steering only: take off, then turn 90 right,
## 150 left and 30 right. Run:
##   godot --headless --path . --fixed-fps 120 -- --test-script=res://tools/tests/mouse_test.gd
var main
const PLANES := ["kestrel", "sopwith_camel", "f4u4_corsair", "su27_flanker", "f35c"]
const DT := 1.0 / 120.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	var failed := 0
	var p = main.plane
	var aim = main.input.aim
	for id in PLANES:
		p.set_plane(id)
		p.spawn_on_ground(Vector3(0, main.world.FIELD_ELEVATION, main.world.RUNWAY_HALF.y - 45.0), 0.0)
		p._update_readouts(DT)
		p.brakes = 0.0
		p.throttle = 1.0
		aim.reset(p)
		aim.move(0.0, 8.0)
		var off := 0.0
		for i in 45 * 120:
			aim.fly(p, DT)
			p._physics_process(DT)
			if p.on_ground:
				off = maxf(off, absf(p.global_position.x))
			elif p.agl > 40.0 and p.gear_cmd_down:
				p.toggle_gear()
				p.set_flap_notch(0)
		var ok: bool = not p.crashed_flag and p.agl > 60.0 and off < 20.0
		var line := "%s: takeoff %s (%.1f m off centre, %.0f m up)" % [id, "ok" if ok else "FAILED", off, p.agl]
		p.spawn_in_air(Vector3(0, 1500, 0), 0.0, maxf(minf(85.0, p.spec.ref_speed * 1.05), p.approach_speed() * 1.2))
		p._update_readouts(DT)
		p.throttle = 1.0
		aim.reset(p)
		for mv in [[90.0, 5.0], [-150.0, -5.0], [30.0, -5.0]]:
			aim.move(mv[0], mv[1])
			var settled := -1.0
			for i in 40 * 120:
				aim.fly(p, DT)
				p._physics_process(DT)
				var err := Vector2(wrapf(aim.heading - p.heading, -180.0, 180.0), aim.pitch - p.pitch_deg).length()
				if err > 4.0 or p.stalled:
					settled = -1.0
				elif settled < 0.0:
					settled = i * DT
			line += ", turn %d in %.0f s" % [mv[0], settled]
			ok = ok and settled >= 0.0 and not p.crashed_flag
		print(("ok   " if ok else "FAIL ") + line)
		failed += 0 if ok else 1
	print("MOUSE TEST ", "PASSED" if failed == 0 else "FAILED")
	get_tree().quit(failed)
