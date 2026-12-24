extends Control
## Head-up display (green, like a fighter HUD): pitch ladder, boresight,
## flight-path marker, speed and altitude tapes, heading tape, and warnings.

var plane   ## aircraft.gd
var camera: Camera3D
var input   ## player_input.gd

const HUD := Color(0.35, 1.0, 0.45, 0.9)
const WARN := Color(1.0, 0.25, 0.2, 0.95)
var _font: Font
var _blink := 0.0


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_blink += delta
	queue_redraw()


func _t(pos: Vector2, s: String, size: int, col := HUD, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := pos.x
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		x -= w * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		x -= w
	draw_string(_font, Vector2(x + 1, pos.y + size * 0.35 + 1), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.6))
	draw_string(_font, Vector2(x, pos.y + size * 0.35), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _draw() -> void:
	if not plane or not camera or plane.crashed_flag:
		return
	var vp := get_viewport_rect().size
	var centre := vp * Vector2(0.5, 0.42)
	var fs := int(clampf(vp.y * 0.024, 13.0, 30.0))
	var ppd := (vp.y * 0.5) / tan(deg_to_rad(camera.fov * 0.5)) * deg_to_rad(1.0)

	var t: Transform3D = plane.get_global_transform_interpolated()
	var fwd := -t.basis.z
	# Boresight: where the nose points
	var bore := centre
	var far_pt: Vector3 = t.origin + fwd * 2000.0
	if not camera.is_position_behind(far_pt):
		bore = camera.unproject_position(far_pt)
	if input and input.mouse_steering() and camera.get("mode") != 2:
		# White circle: where the mouse points. Small green circle: where the nose points.
		var aim_pt: Vector3 = t.origin + input.aim.direction() * 2000.0
		if not camera.is_position_behind(aim_pt):
			draw_arc(camera.unproject_position(aim_pt), fs * 1.1, 0, TAU, 32, Color(1, 1, 1, 0.85), 2.0, true)
		if not camera.is_position_behind(far_pt):
			draw_arc(bore, fs * 0.35, 0, TAU, 16, HUD, 2.0, true)
	# Pitch ladder and boresight only in the cockpit view (they would cover the plane outside).
	var cockpit: bool = camera.get("mode") == 1
	if not cockpit:
		_draw_tapes_and_warnings(vp, centre, fs)
		return
	# Flight path marker: where the plane is actually going
	if plane.airspeed > 5.0:
		var fp_pt: Vector3 = t.origin + plane.velocity.normalized() * 2000.0
		if not camera.is_position_behind(fp_pt):
			var fp := camera.unproject_position(fp_pt)
			draw_arc(fp, fs * 0.5, 0, TAU, 16, HUD, 2.0, true)
			draw_line(fp + Vector2(-fs * 1.3, 0), fp + Vector2(-fs * 0.5, 0), HUD, 2.0)
			draw_line(fp + Vector2(fs * 0.5, 0), fp + Vector2(fs * 1.3, 0), HUD, 2.0)
			draw_line(fp + Vector2(0, -fs * 0.5), fp + Vector2(0, -fs * 1.0), HUD, 2.0)
	# Boresight "W"
	var w := fs * 0.9
	draw_polyline(PackedVector2Array([bore + Vector2(-w * 1.6, 0), bore + Vector2(-w * 0.8, 0), bore + Vector2(-w * 0.4, w * 0.5), bore, bore + Vector2(w * 0.4, w * 0.5), bore + Vector2(w * 0.8, 0), bore + Vector2(w * 1.6, 0)]), HUD, 2.0, true)

	# Pitch ladder, centred on the boresight, rotated with the bank
	var rot := Transform2D(deg_to_rad(-plane.bank_deg), bore)
	var pitch: float = plane.pitch_deg
	for deg in range(-90, 91, 5):
		var dy := (pitch - deg) * ppd
		if absf(dy) > vp.y * 0.3:
			continue
		var half := fs * (6.0 if deg == 0 else (3.0 if deg % 10 == 0 else 1.5))
		var gapw := fs * (1.8 if deg != 0 else 2.2)
		var col := HUD
		if deg < 0:
			# dashed below the horizon
			for side in [-1.0, 1.0]:
				var k := 0.0
				while k < half - gapw:
					var a := Vector2(side * (gapw + k), dy)
					var b := Vector2(side * (gapw + minf(k + fs * 0.5, half - gapw)), dy)
					draw_line(rot * a, rot * b, col, 1.5, true)
					k += fs * 0.8
		else:
			draw_line(rot * Vector2(-half, dy), rot * Vector2(-gapw, dy), col, 2.0 if deg == 0 else 1.5, true)
			draw_line(rot * Vector2(gapw, dy), rot * Vector2(half, dy), col, 2.0 if deg == 0 else 1.5, true)
		if deg != 0 and deg % 10 == 0:
			_t(rot * Vector2(half + fs * 1.2, dy), str(deg), int(fs * 0.8), col)
			_t(rot * Vector2(-half - fs * 1.2, dy), str(deg), int(fs * 0.8), col)

	_draw_tapes_and_warnings(vp, centre, fs)


func _draw_tapes_and_warnings(vp: Vector2, centre: Vector2, fs: int) -> void:
	# Speed (left) and altitude (right) boxes with tapes
	var spd := Settings.speed_value(plane.ias)
	var alt := Settings.alt_value(plane.altitude)
	var lx := vp.x * 0.27
	var rx := vp.x * 0.73
	_tape(Vector2(lx, centre.y), spd, 10.0, fs, true)
	_tape(Vector2(rx, centre.y), alt, 100.0, fs, false)
	_t(Vector2(lx, centre.y - vp.y * 0.21), Settings.speed_unit().to_upper(), int(fs * 0.8))
	_t(Vector2(rx, centre.y - vp.y * 0.21), Settings.alt_unit().to_upper(), int(fs * 0.8))
	_t(Vector2(rx, centre.y + vp.y * 0.2), "VS %+d" % int(Settings.vs_value(plane.vspeed)), int(fs * 0.85))
	if plane.agl < 300.0:
		_t(Vector2(rx, centre.y + vp.y * 0.235), "R %d" % int(Settings.alt_value(maxf(plane.agl, 0.0))), int(fs * 0.85))
	_t(Vector2(lx, centre.y + vp.y * 0.2), "G %.1f" % plane.g_load, int(fs * 0.85))
	_t(Vector2(lx, centre.y + vp.y * 0.235), "AOA %d°" % int(rad_to_deg(plane.aoa)), int(fs * 0.85))
	_t(Vector2(lx, centre.y + vp.y * 0.27), "THR %d%%%s" % [int(plane.throttle * 100.0), "  AB" if plane.afterburner > 0.5 else ""], int(fs * 0.85))
	if plane.is_jet() or plane.mach > 0.5:
		_t(Vector2(lx, centre.y - vp.y * 0.245), "M %.2f" % plane.mach, int(fs * 0.85))

	# Heading tape (top)
	_heading_tape(Vector2(vp.x * 0.5, vp.y * 0.07), fs)

	# Warnings
	var warns: Array[String] = []
	var on := fmod(_blink, 0.6) < 0.4
	if plane.stalled:
		warns.append("STALL")
	elif plane.stall_warning:
		warns.append("STALL WARNING")
	if not plane.on_ground and plane.agl < 150.0 and plane.vspeed < -12.0 and plane.vspeed * 6.0 < -plane.agl:
		warns.append("PULL UP")
	if not plane.on_ground and plane.gear < 0.99 and plane.agl < 120.0 and plane.airspeed < 60.0 and plane.vspeed < 0.0:
		warns.append("GEAR UP!")
	if plane.airspeed > plane.spec.never_exceed:
		warns.append("OVERSPEED")
	if plane.flaps > 0.05 and plane.ias > plane.spec.flap_speed_limit:
		warns.append("FLAP SPEED")
	if plane.gear > 0.01 and plane.ias > plane.spec.gear_speed_limit:
		warns.append("GEAR SPEED")
	if plane.fuel < plane.spec.fuel_max * 0.12:
		warns.append("LOW FUEL" if plane.engine_running else "OUT OF FUEL")
	var wy := centre.y + vp.y * 0.12
	for s in warns:
		if on:
			_t(Vector2(vp.x * 0.5, wy), s, int(fs * 1.3), WARN)
		wy += fs * 1.6
	if plane.on_ground and plane.brakes > 0.1:
		_t(Vector2(vp.x * 0.5, wy), "BRAKES", fs, Color(1, 0.7, 0.2))


func _tape(c: Vector2, value: float, step: float, fs: int, left: bool) -> void:
	var h := fs * 9.0
	var px_per := fs * 1.6 / step   # pixels per unit
	var x_line := c.x + (fs * 2.6 if left else -fs * 2.6)
	draw_line(Vector2(x_line, c.y - h), Vector2(x_line, c.y + h), HUD, 1.5)
	var first := floorf((value - h / px_per) / step) * step
	var v := first
	while v <= value + h / px_per:
		var y := c.y - (v - value) * px_per
		if absf(y - c.y) <= h and v >= 0.0:
			var major := int(round(v / step)) % 5 == 0
			var tick := fs * (0.8 if major else 0.4)
			var dir := -1.0 if left else 1.0
			draw_line(Vector2(x_line, y), Vector2(x_line + dir * tick, y), HUD, 1.5)
			if major and absf(y - c.y) > fs * 1.2 and absf(y - c.y) < h - fs * 0.6:
				_t(Vector2(x_line + dir * fs * 2.2, y), str(int(v)), int(fs * 0.8), HUD)
		v += step
	# Current value box
	var bw := fs * 4.2
	var rect := Rect2(c.x - bw * 0.5 - (fs * 0.4 if left else -fs * 0.4), c.y - fs * 0.8, bw, fs * 1.6)
	draw_rect(rect, Color(0, 0, 0, 0.45))
	draw_rect(rect, HUD, false, 1.5)
	_t(rect.get_center(), str(int(round(value))), fs, HUD)


func _heading_tape(c: Vector2, fs: int) -> void:
	var hdg: float = plane.heading
	var px_per := fs * 0.45  # pixels per degree
	var half := fs * 14.0
	draw_line(Vector2(c.x - half, c.y + fs), Vector2(c.x + half, c.y + fs), HUD, 1.5)
	var start := int(floor((hdg - half / px_per) / 5.0)) * 5
	var d := start
	while d <= hdg + half / px_per:
		var x := c.x + (d - hdg) * px_per
		if absf(x - c.x) <= half:
			var dd := posmod(d, 360)
			var major := dd % 10 == 0
			draw_line(Vector2(x, c.y + fs), Vector2(x, c.y + fs * (0.4 if major else 0.7)), HUD, 1.5)
			if dd % 30 == 0:
				var lbl: String = {0: "N", 90: "E", 180: "S", 270: "W"}.get(dd, str(dd / 10))
				_t(Vector2(x, c.y - fs * 0.3), lbl, int(fs * 0.85), HUD)
		d += 5
	var box := Rect2(c.x - fs * 1.6, c.y + fs * 1.3, fs * 3.2, fs * 1.4)
	draw_rect(box, Color(0, 0, 0, 0.45))
	draw_rect(box, HUD, false, 1.5)
	_t(box.get_center(), "%03d" % (int(round(hdg)) % 360), fs, HUD)
