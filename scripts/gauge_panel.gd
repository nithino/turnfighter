extends Control
## Analog instrument panel drawn in code (no image assets):
## airspeed, attitude (artificial horizon), altimeter, heading, vertical speed,
## turn coordinator with slip ball, engine RPM, fuel, plus gear lights,
## flaps, trim and G meter. Sits along the bottom of the screen.

var plane  ## aircraft.gd
## true = drawn into the 3D cockpit's instrument panel (SubViewport): gauges in
## two rows of four, filling the whole viewport, with a painted panel behind.
var cockpit_layout := false
const COCKPIT_SIZE := Vector2i(1024, 420)
const COCKPIT_PANEL := Color(0.13, 0.135, 0.14)

const FACE := Color(0.07, 0.075, 0.08)
const BEZEL := Color(0.22, 0.23, 0.25)
const INK := Color(0.95, 0.95, 0.92)
const NEEDLE := Color(1.0, 1.0, 1.0)
const SKY := Color(0.2, 0.5, 0.85)
const GROUND := Color(0.5, 0.32, 0.16)
const ORANGE := Color(1.0, 0.6, 0.1)

var _font: Font
var _r := 60.0

## The panel is drawn in two layers. The face layer (dials, ticks, numbers)
## only changes with the window size or units, so it is drawn once and kept;
## only the needles layer is redrawn each frame. This cuts the per-frame UI
## cost a lot, which matters at 120+ FPS.
var _face_layer: Control
var _needle_layer: Control
var _ci: CanvasItem
var _face := false            ## true while drawing the face layer
var _face_key := ""


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for n in ["Face", "Needles"]:
		var c := Control.new()
		c.name = n
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(c)
		if n == "Face":
			_face_layer = c
			c.draw.connect(func(): _draw_layer(c, true))
		else:
			_needle_layer = c
			c.draw.connect(func(): _draw_layer(c, false))


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var key := "%s|%s" % [get_viewport_rect().size, Settings.metric_units]
	if key != _face_key:
		_face_key = key
		_face_layer.queue_redraw()
	_needle_layer.queue_redraw()


## Gauge centres and radius for the cockpit layout, in viewport pixels.
## aircraft_cockpit.gd uses the same numbers to put 3D bezels over the gauges.
static func cockpit_slots() -> Dictionary:
	var size := Vector2(COCKPIT_SIZE)
	var r := size.y * 0.205
	var step := r * 2.0 + r * 0.22
	var x0 := r * 1.25
	var rows := [size.y * 0.27, size.y * 0.73]
	var centres := []
	for row in 2:
		for col in 4:
			centres.append(Vector2(x0 + col * step, rows[row]))
	return {"r": r, "centres": centres, "annunciators": Vector2(x0 + 4 * step - r * 0.85, size.y * 0.08)}


func _draw_cockpit() -> void:
	var size := get_viewport_rect().size
	if _face:
		_ci.draw_rect(Rect2(Vector2.ZERO, size), COCKPIT_PANEL)
	var slots := cockpit_slots()
	_r = slots.r
	var c: Array = slots.centres
	# Panel screws and placard lines for a bit of realism
	for p in ([Vector2(14, 14), Vector2(size.x - 14, 14), Vector2(14, size.y - 14), Vector2(size.x - 14, size.y - 14)] if _face else []):
		_ci.draw_circle(p, 6.0, Color(0.3, 0.3, 0.32))
		_ci.draw_line(p - Vector2(4, 0), p + Vector2(4, 0), Color(0.1, 0.1, 0.1), 1.5)
	_airspeed(c[0])
	_attitude(c[1])
	_altimeter(c[2])
	_rpm(c[3])
	_turn(c[4])
	_heading(c[5])
	_vsi(c[6])
	_fuel(c[7])
	_annunciators(slots.annunciators)


func _draw_layer(ci: CanvasItem, face: bool) -> void:
	_ci = ci
	_face = face
	_draw_panel()


func _draw_panel() -> void:
	if not plane:
		return
	if cockpit_layout:
		_draw_cockpit()
		return
	var vp := get_viewport_rect().size
	# Gauge radius scales with the screen height; 8 gauges in one row.
	_r = clampf(vp.y * 0.075, 42.0, 95.0)
	var gap := _r * 0.25
	var count := 8
	var strip := _r * 2.2
	var total := count * (2.0 * _r + gap) + strip
	var x0 := (vp.x - total) * 0.5 + _r
	var cy := vp.y - _r - 10.0
	# Panel backing
	if _face: _ci.draw_rect(Rect2(x0 - _r - gap, cy - _r - gap, total + gap, 2.0 * _r + gap * 1.6), Color(0.1, 0.1, 0.11, 0.82))
	var step := 2.0 * _r + gap
	var c := Vector2(x0, cy)
	_airspeed(c)
	c.x += step
	_attitude(c)
	c.x += step
	_altimeter(c)
	c.x += step
	_heading(c)
	c.x += step
	_vsi(c)
	c.x += step
	_turn(c)
	c.x += step
	_rpm(c)
	c.x += step
	_fuel(c)
	c.x += step - _r + gap * 0.5
	_annunciators(Vector2(c.x, cy - _r))


# ---------------------------------------------------------------- helpers

func _bezel(c: Vector2, title: String) -> void:
	if not _face:
		return
	_ci.draw_circle(c, _r + 3.0, BEZEL)
	_ci.draw_circle(c, _r, FACE)
	if title != "":
		_text(c + Vector2(0, _r * 0.42), title, _r * 0.14, Color(0.7, 0.7, 0.7))


func _text(pos: Vector2, s: String, size: float, col := INK) -> void:
	var fs := int(maxf(size, 8.0))
	var w := _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_ci.draw_string(_font, pos + Vector2(-w * 0.5, fs * 0.35), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _dir(angle_deg: float) -> Vector2:
	# 0 deg = straight up, clockwise positive (like a clock face)
	var a := deg_to_rad(angle_deg - 90.0)
	return Vector2(cos(a), sin(a))


func _needle(c: Vector2, angle_deg: float, length: float, width: float, col := NEEDLE) -> void:
	if _face:
		return
	var d := _dir(angle_deg)
	var n := Vector2(-d.y, d.x)
	var tip := c + d * length
	var tail := c - d * length * 0.15
	_ci.draw_colored_polygon(PackedVector2Array([tail + n * width, tip, tail - n * width]), col)
	_ci.draw_circle(c, width * 1.2, Color(0.15, 0.15, 0.15))


func _ticks(c: Vector2, a0: float, a1: float, count: int, len_frac: float, width: float, col := INK) -> void:
	if not _face:
		return
	for i in count + 1:
		var a := lerpf(a0, a1, float(i) / count)
		var d := _dir(a)
		_ci.draw_line(c + d * _r * (0.92 - len_frac), c + d * _r * 0.92, col, width, true)


func _arc(c: Vector2, radius: float, a0: float, a1: float, col: Color, width: float) -> void:
	if not _face:
		return
	_ci.draw_arc(c, radius, deg_to_rad(a0 - 90.0), deg_to_rad(a1 - 90.0), 32, col, width, true)


# ---------------------------------------------------------------- gauges

func _airspeed(c: Vector2) -> void:
	_bezel(c, Settings.speed_unit().to_upper())
	var full := Settings.speed_value(170.0)   # dial range
	var to_a := func(v: float) -> float: return lerpf(20.0, 340.0, clampf(v / full, 0.0, 1.0))
	if not _face:
		_needle(c, to_a.call(Settings.speed_value(plane.ias)), _r * 0.85, _r * 0.05)
		return
	var sp: Dictionary = plane.spec
	var vs0 := Settings.speed_value(34.0)
	var vs1 := Settings.speed_value(41.0)
	var vfe := Settings.speed_value(sp.flap_speed_limit)
	var vno := Settings.speed_value(115.0)
	var vne := Settings.speed_value(sp.never_exceed)
	_arc(c, _r * 0.86, to_a.call(vs0), to_a.call(vfe), INK, _r * 0.06)
	_arc(c, _r * 0.8, to_a.call(vs1), to_a.call(vno), Color(0.1, 0.8, 0.2), _r * 0.06)
	_arc(c, _r * 0.8, to_a.call(vno), to_a.call(vne), Color(0.95, 0.85, 0.1), _r * 0.06)
	var d := _dir(to_a.call(vne))
	_ci.draw_line(c + d * _r * 0.7, c + d * _r * 0.92, Color(1, 0.1, 0.1), 3.0)
	_ticks(c, 20.0, 340.0, 34, 0.08, 1.0)
	_ticks(c, 20.0, 340.0, 17, 0.15, 2.0)
	var step := 40.0 if not Settings.metric_units else 50.0
	var v := step
	while v <= full:
		_text(c + _dir(to_a.call(v)) * _r * 0.62, str(int(v)), _r * 0.16)
		v += step
	_text(c + Vector2(0, -_r * 0.3), "AIRSPEED", _r * 0.11, Color(0.7, 0.7, 0.7))


func _attitude(c: Vector2) -> void:
	if _face:
		_ci.draw_circle(c, _r + 3.0, BEZEL)
		return
	var roll := deg_to_rad(plane.bank_deg)
	var pitch: float = plane.pitch_deg
	var ppd := _r / 35.0   # pixels per degree of pitch
	# Circle polygon for clipping
	var circle := PackedVector2Array()
	for i in 48:
		var a := float(i) / 48.0 * TAU
		circle.append(c + Vector2(cos(a), sin(a)) * _r)
	_ci.draw_colored_polygon(circle, SKY)
	# Ground half-plane, rotated with the bank and moved with pitch
	var rot := Transform2D(-roll, c)
	var off := pitch * ppd
	var big := _r * 4.0
	var ground := PackedVector2Array([
		rot * Vector2(-big, off), rot * Vector2(big, off), rot * Vector2(big, big), rot * Vector2(-big, big)])
	for poly in Geometry2D.intersect_polygons(circle, ground):
		_ci.draw_colored_polygon(poly, GROUND)
	# Horizon line and pitch ladder (clipped to an inner radius)
	for deg in range(-30, 31, 5):
		var y := off - deg * ppd
		var half := _r * (0.6 if deg == 0 else (0.28 if deg % 10 == 0 else 0.14))
		var p0 := Vector2(-half, y)
		var p1 := Vector2(half, y)
		if absf(y) > _r * 0.8 and deg != 0:
			continue
		var col := INK if deg != 0 else Color(1, 1, 1)
		_ci.draw_line(rot * p0, rot * p1, col, 2.0 if deg == 0 else 1.2, true)
		if deg != 0 and deg % 10 == 0:
			_text(rot * Vector2(half + _r * 0.12, y), str(absi(deg)), _r * 0.12)
	# Bank scale at the top (fixed) with a moving pointer
	for a in [-60, -45, -30, -20, -10, 0, 10, 20, 30, 45, 60]:
		var d := _dir(a)
		var l := 0.14 if a % 30 == 0 else 0.08
		_ci.draw_line(c + d * _r * (0.98 - l), c + d * _r * 0.98, INK, 2.0, true)
	var pd := _dir(-plane.bank_deg)
	var pn := Vector2(-pd.y, pd.x)
	var pt := c + pd * _r * 0.8
	_ci.draw_colored_polygon(PackedVector2Array([pt, pt + pd * _r * 0.12 + pn * _r * 0.06, pt + pd * _r * 0.12 - pn * _r * 0.06]), ORANGE)
	# Fixed miniature aircraft
	var w := _r * 0.45
	_ci.draw_line(c + Vector2(-w, 0), c + Vector2(-w * 0.3, 0), ORANGE, 4.0)
	_ci.draw_line(c + Vector2(w * 0.3, 0), c + Vector2(w, 0), ORANGE, 4.0)
	_ci.draw_line(c + Vector2(-w * 0.3, 0), c + Vector2(0, w * 0.18), ORANGE, 4.0)
	_ci.draw_line(c + Vector2(w * 0.3, 0), c + Vector2(0, w * 0.18), ORANGE, 4.0)
	_ci.draw_circle(c, 3.0, ORANGE)
	_ci.draw_arc(c, _r, 0, TAU, 48, BEZEL, 3.0, true)


func _altimeter(c: Vector2) -> void:
	_bezel(c, Settings.alt_unit().to_upper())
	if not _face:
		var alt := Settings.alt_value(plane.altitude)
		# Thousands hand (short, wide) and hundreds hand (long), like a real altimeter
		_needle(c, fmod(alt / 10000.0, 1.0) * 360.0, _r * 0.35, _r * 0.03, Color(0.8, 0.8, 0.8))
		_needle(c, fmod(alt / 1000.0, 1.0) * 360.0, _r * 0.55, _r * 0.07)
		_needle(c, fmod(alt / 100.0, 1.0) * 360.0, _r * 0.85, _r * 0.04)
		_text(c + Vector2(0, -_r * 0.3), "%d" % int(alt), _r * 0.15, ORANGE)
		return
	_ticks(c, 0.0, 360.0, 50, 0.07, 1.0)
	_ticks(c, 0.0, 360.0, 10, 0.15, 2.0)
	for i in 10:
		_text(c + _dir(i * 36.0) * _r * 0.65, str(i), _r * 0.2)


func _heading(c: Vector2) -> void:
	_bezel(c, "")
	if _face:
		return
	var hdg: float = plane.heading
	var labels := {0: "N", 3: "3", 6: "6", 9: "E", 12: "12", 15: "15", 18: "S", 21: "21", 24: "24", 27: "W", 30: "30", 33: "33"}
	for i in 72:
		var a := i * 5.0 - hdg
		var d := _dir(a)
		var l := 0.14 if i % 2 == 0 else 0.07
		_ci.draw_line(c + d * _r * (0.92 - l), c + d * _r * 0.92, INK, 1.5, true)
	for k in labels.keys():
		var a: float = k * 10.0 - hdg
		var col := ORANGE if k == 0 else INK
		_text(c + _dir(a) * _r * 0.62, labels[k], _r * 0.18, col)
	# Fixed aircraft symbol and lubber line
	_ci.draw_line(c + Vector2(0, -_r * 0.98), c + Vector2(0, -_r * 0.8), ORANGE, 3.0)
	var s := _r * 0.25
	_ci.draw_line(c + Vector2(0, -s), c + Vector2(0, s), ORANGE, 3.0)
	_ci.draw_line(c + Vector2(-s * 0.9, -s * 0.1), c + Vector2(s * 0.9, -s * 0.1), ORANGE, 3.0)
	_ci.draw_line(c + Vector2(-s * 0.4, s * 0.8), c + Vector2(s * 0.4, s * 0.8), ORANGE, 3.0)
	_text(c + Vector2(0, _r * 0.42), "%03d°" % int(round(hdg)) , _r * 0.14, ORANGE)


func _vsi(c: Vector2) -> void:
	_bezel(c, "")
	# +/- 2000 ft/min (or +/- 10 m/s) mapped to +/- 160 degrees, zero at 9 o'clock
	var full := 10.0 if Settings.metric_units else 2000.0
	var to_a := func(v: float) -> float: return -90.0 + clampf(v / full, -1.0, 1.0) * 160.0
	if not _face:
		_needle(c, to_a.call(Settings.vs_value(plane.vspeed)), _r * 0.85, _r * 0.05)
		return
	_text(c + Vector2(_r * 0.3, 0), "VS" if Settings.metric_units else "x100", _r * 0.11, Color(0.7, 0.7, 0.7))
	for i in range(-4, 5):
		var v := full * i / 4.0
		var d := _dir(to_a.call(v))
		_ci.draw_line(c + d * _r * 0.75, c + d * _r * 0.92, INK, 2.0, true)
		var lbl := str(int(absf(v) / (1.0 if Settings.metric_units else 100.0))) if i != 0 else "0"
		if absi(i) < 4:
			_text(c + d * _r * 0.58, lbl, _r * 0.15)
	_text(c + Vector2(-_r * 0.15, -_r * 0.35), "UP", _r * 0.11, Color(0.7, 0.7, 0.7))
	_text(c + Vector2(-_r * 0.15, _r * 0.25), "DN", _r * 0.11, Color(0.7, 0.7, 0.7))


func _turn(c: Vector2) -> void:
	_bezel(c, "TURN / SLIP")
	var tube_c := c + Vector2(0, -_r * 1.2)
	var tube_r := _r * 1.65
	if _face:
		# Standard-rate turn (3 deg/s) marks at +/- 20 degrees of wing tilt
		for a in [-20.0, 20.0]:
			for side in [-1.0, 1.0]:
				var d := Vector2(side, 0).rotated(deg_to_rad(a))
				_ci.draw_line(c + d * _r * 0.7, c + d * _r * 0.9, INK, 3.0)
		_ci.draw_line(c + Vector2(-_r * 0.9, 0), c + Vector2(-_r * 0.7, 0), INK, 3.0)
		_ci.draw_line(c + Vector2(_r * 0.7, 0), c + Vector2(_r * 0.9, 0), INK, 3.0)
		_text(c + Vector2(-_r * 0.65, _r * 0.25), "L", _r * 0.14)
		_text(c + Vector2(_r * 0.65, _r * 0.25), "R", _r * 0.14)
		# Slip ball tube
		_ci.draw_arc(tube_c, tube_r, deg_to_rad(90 - 18), deg_to_rad(90 + 18), 16, Color(0.25, 0.25, 0.2), _r * 0.16, true)
		_ci.draw_line(tube_c + Vector2(-_r * 0.12, tube_r - _r * 0.1), tube_c + Vector2(-_r * 0.12, tube_r + _r * 0.1), INK, 1.5)
		_ci.draw_line(tube_c + Vector2(_r * 0.12, tube_r - _r * 0.1), tube_c + Vector2(_r * 0.12, tube_r + _r * 0.1), INK, 1.5)
		return
	var tilt := deg_to_rad(clampf(plane.turn_rate / 3.0 * 20.0, -40.0, 40.0))
	var rot := Transform2D(tilt, c)
	var w := _r * 0.7
	_ci.draw_line(rot * Vector2(-w, 0), rot * Vector2(w, 0), INK, 4.0)
	_ci.draw_circle(c, _r * 0.1, INK)
	_ci.draw_line(rot * Vector2(0, -_r * 0.1), rot * Vector2(0, -_r * 0.25), INK, 3.0)
	var ball_a := deg_to_rad(90.0 - clampf(rad_to_deg(plane.slip) * 2.0, -16.0, 16.0))
	_ci.draw_circle(tube_c + Vector2(cos(ball_a), sin(ball_a)) * tube_r, _r * 0.075, Color(0.05, 0.05, 0.05))
	_ci.draw_arc(tube_c + Vector2(cos(ball_a), sin(ball_a)) * tube_r, _r * 0.075, 0, TAU, 12, INK, 1.0)


func _rpm(c: Vector2) -> void:
	_bezel(c, "RPM x100")
	var to_a := func(v: float) -> float: return lerpf(-130.0, 130.0, clampf(v / 3000.0, 0.0, 1.0))
	if not _face:
		_needle(c, to_a.call(plane.rpm), _r * 0.85, _r * 0.05)
		_text(c + Vector2(0, -_r * 0.35), "THR %d%%" % int(plane.throttle * 100.0), _r * 0.12, ORANGE)
		if not plane.engine_running:
			_text(c + Vector2(0, _r * 0.22), "ENGINE OFF", _r * 0.13, Color(1, 0.2, 0.2))
		return
	_arc(c, _r * 0.85, to_a.call(2000.0), to_a.call(2600.0), Color(0.1, 0.8, 0.2), _r * 0.07)
	var d := _dir(to_a.call(2700.0))
	_ci.draw_line(c + d * _r * 0.72, c + d * _r * 0.92, Color(1, 0.1, 0.1), 3.0)
	for i in 7:
		var v := i * 500.0
		var dd := _dir(to_a.call(v))
		_ci.draw_line(c + dd * _r * 0.75, c + dd * _r * 0.92, INK, 2.0, true)
		_text(c + dd * _r * 0.58, str(int(v / 100.0)), _r * 0.15)


func _fuel(c: Vector2) -> void:
	_bezel(c, "FUEL")
	var to_a := func(v: float) -> float: return lerpf(-120.0, 120.0, v)
	if not _face:
		var frac: float = plane.fuel / plane.spec.fuel_max
		_needle(c, to_a.call(frac), _r * 0.85, _r * 0.05, ORANGE if frac > 0.12 else Color(1, 0.2, 0.1))
		var kg: float = plane.fuel
		var label := "%d kg" % int(kg) if Settings.metric_units else "%d gal" % int(kg / 2.72)
		_text(c + Vector2(0, -_r * 0.3), label, _r * 0.13, ORANGE)
		return
	_arc(c, _r * 0.85, to_a.call(0.0), to_a.call(0.12), Color(1, 0.15, 0.1), _r * 0.07)
	var marks := ["E", "1/4", "1/2", "3/4", "F"]
	for i in 5:
		var d := _dir(to_a.call(i / 4.0))
		_ci.draw_line(c + d * _r * 0.75, c + d * _r * 0.92, INK, 2.0, true)
		_text(c + d * _r * 0.58, marks[i], _r * 0.15)


func _annunciators(top_left: Vector2) -> void:
	if _face:
		return
	var x := top_left.x
	var y := top_left.y
	var w := _r * 2.0
	var fs := _r * 0.15
	_text_left(Vector2(x, y + fs), "GEAR", fs, Color(0.7, 0.7, 0.7))
	var g: float = plane.gear
	var names := ["L", "N", "R"]
	for i in 3:
		var col: Color
		if g >= 0.999:
			col = Color(0.1, 0.9, 0.2)
		elif g <= 0.001:
			col = Color(0.2, 0.2, 0.2)
		else:
			col = Color(1.0, 0.15, 0.1)
		var cc := Vector2(x + w * 0.22 + i * w * 0.28, y + fs * 2.4)
		_ci.draw_circle(cc, fs * 0.65, col)
		_text(cc, names[i], fs * 0.8, Color(0, 0, 0) if g >= 0.999 else INK)
	if g > 0.001 and g < 0.999:
		_text_left(Vector2(x, y + fs * 4.1), "IN TRANSIT", fs * 0.9, Color(1, 0.4, 0.2))
	# Flaps indicator bar
	var fy := y + fs * 5.4
	_text_left(Vector2(x, fy), "FLAPS %d°" % int(plane.flaps * plane.spec.flap_max_deg), fs, INK)
	_ci.draw_rect(Rect2(x, fy + fs * 0.6, w * 0.9, fs * 0.6), Color(0.25, 0.25, 0.25))
	_ci.draw_rect(Rect2(x, fy + fs * 0.6, w * 0.9 * plane.flaps, fs * 0.6), Color(0.95, 0.95, 0.9))
	# Trim
	var ty := fy + fs * 2.3
	_text_left(Vector2(x, ty), "TRIM", fs, INK)
	var bar := Rect2(x + w * 0.45, ty - fs * 0.5, w * 0.12, fs * 2.2)
	_ci.draw_rect(bar, Color(0.25, 0.25, 0.25))
	var tpos: float = bar.position.y + bar.size.y * (0.5 - plane.trim * 0.5)
	_ci.draw_line(Vector2(bar.position.x - 4, tpos), Vector2(bar.end.x + 4, tpos), ORANGE, 3.0)
	# G meter and brakes
	var gy := ty + fs * 2.6
	_text_left(Vector2(x, gy), "G %.1f" % plane.g_load, fs * 1.1, Color(1, 0.3, 0.2) if absf(plane.g_load) > 6.0 else INK)
	if plane.brakes > 0.1:
		_text_left(Vector2(x + w * 0.55, gy), "BRAKE", fs * 0.9, Color(1, 0.6, 0.1))


func _text_left(pos: Vector2, s: String, size: float, col := INK) -> void:
	var fs := int(maxf(size, 8.0))
	_ci.draw_string(_font, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
