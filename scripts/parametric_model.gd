extends "res://scripts/aircraft_model.gd"

const Derive := preload("res://scripts/aircraft_derive.gd")
## Code-built aircraft model generated from a plane's "shape" data
## (scripts/planes/*.gd), so any plane in the catalog can be shown before a
## hand-made Blender model exists.
##
## Builds piston planes:
## - "biplane" (default): fabric biplanes and triplanes with rotary or
##   water-cooled engines, struts and bracing wires, open cockpit with a pilot
##   in a leather helmet and scarf, fixed tail-skid undercarriage.
## - "monoplane": WW2-style stressed-skin fighters with inline or radial
##   engines and a spinner, elliptical / tapered / gull wings with flaps,
##   sliding canopy, retractable gear (folding inward, outward or back),
##   tail wheel, radiators and tailhook.
## Both get national markings, guns and the plane's paint scheme.
##
## Moving parts reuse aircraft_model.gd's animation (propeller, ailerons,
## elevators, rudder, wheel spin and suspension, tail-skid steering) and add
## the second pair of ailerons, the pilot turning his head and a fluttering scarf.

var spec: Dictionary
var _shape: Dictionary
var _head: Node3D
var _scarf: Node3D
var _head_yaw := 0.0
var _head_pitch := 0.0

const INSIGNIA := {
	"uk": [Color(0.1, 0.18, 0.5), Color(0.95, 0.95, 0.93), Color(0.75, 0.1, 0.1)],
	"fr": [Color(0.75, 0.1, 0.1), Color(0.95, 0.95, 0.93), Color(0.1, 0.18, 0.5)],
	"in": [Color(0.95, 0.5, 0.12), Color(0.95, 0.95, 0.93), Color(0.08, 0.45, 0.16)],
}


func rebuild() -> void:
	spec = plane.spec if plane else AircraftData_get("sopwith_camel")
	_shape = spec.shape
	if spec.has("paint") and not _painted:
		var p: Array = spec.paint
		primary = p[0]
		secondary = p[1]
		trim = p[2]
	for c in get_children():
		c.free()
	_surfaces.clear()
	_gear.clear()
	_strobes.clear()
	_beacon = null
	_canopy_slide = null
	_hook = null
	_make_mats()
	_mats["prop"] = _mat(Color(0.45, 0.28, 0.14), 0.45, 0.0, true)
	_mats["prop_tip"] = _mats["prop"]
	_mats["wood"] = _mat(Color(0.5, 0.36, 0.2), 0.6, 0.0)
	_mats["leather"] = _mat(Color(0.32, 0.2, 0.12), 0.75, 0.0)
	_mats["scarf"] = _mat(Color(0.95, 0.95, 0.92), 0.9, 0.0)
	_mats["wire"] = _mat(Color(0.3, 0.3, 0.3), 0.4, 0.8)
	_mats["black"] = _mat(Color(0.03, 0.03, 0.03), 0.6, 0.0)
	_mats["white"] = _mat(Color(0.95, 0.95, 0.93), 0.6, 0.0)
	var seg := maxi(segments, 8)
	_mono = _shape.get("kind", "biplane") in ["monoplane", "jet"]
	if _shape.get("kind", "") == "jet":
		_build_jet(seg)
		return
	_build_fuselage_p(seg)
	_build_wings_p(seg)
	if _shape.wings.size() > 1:
		_build_struts_p(seg)
	_build_tail_p(seg)
	_build_cockpit_p(seg)
	_build_prop_p(seg)
	if _mono:
		_build_retract_gear_p(seg)
		_build_mono_details_p(seg)
	else:
		_build_gear_p(seg)
	_build_guns_p(seg)
	_build_insignia_p(seg)


var _mono := false


## Overridden by jet_model.gd.
func _build_jet(_seg: int) -> void:
	pass


static func AircraftData_get(id: String) -> Dictionary:
	return load("res://scripts/aircraft_data.gd").get_plane(id)


var _painted := false


func set_paint(p: Color, s: Color, t: Color) -> void:
	_painted = true
	super.set_paint(p, s, t)


# ---------------------------------------------------------------- fuselage

## [half width, top y, bottom y, centre y, superellipse power] at z.
func _fus(z: float) -> Array:
	if _mono:
		return _fus_mono(z)
	var f: Dictionary = _shape.fuselage
	var nz: float = f.nose_z
	var tz: float = f.tail_z
	var hw: float = f.width * 0.5
	var hh: float = f.height * 0.5
	var ty: float = f.get("tail_y", 0.1)
	var cr: float = f.get("cowl_r", 0.5)
	var nose: String = f.get("nose", "rotary")
	var cz: float = _shape.cockpit_z
	var w := hw
	var top := hh
	var bot := -hh
	var pw := 4.0
	var rear0 := cz + 0.5
	if z > rear0:
		var u := clampf((z - rear0) / (tz - rear0), 0.0, 1.0)
		w = lerpf(hw, 0.04, pow(u, 0.9))
		top = lerpf(hh, ty + 0.1, u)
		bot = lerpf(-hh, ty - 0.12, pow(u, 0.8))
	var into := z - nz
	if nose == "radiator_car":
		var k := smoothstep(0.0, 0.4, into)
		w = lerpf(hw * 0.85, w, k)
		top = lerpf(hh * 0.8, top, k)
		bot = lerpf(-hh * 0.8, bot, k)
	else:
		# Round cowl at the front, blending into the box body.
		var lip := lerpf(0.82, 1.0, smoothstep(0.0, 0.14, into))
		var blend := smoothstep(0.55, 1.05, into)
		w = lerpf(cr * lip, w, blend)
		top = lerpf(cr * lip, top, blend)
		bot = lerpf(-cr * lip, bot, blend)
		pw = lerpf(2.0, 4.0, blend)
	if f.get("hump", false):
		top += 0.1 * smoothstep(nz + 0.6, nz + 0.9, z) * (1.0 - smoothstep(cz - 0.45, cz - 0.15, z))
	if z < nz:
		w = 0.0
	return [maxf(w, 0.01), top, bot, (top + bot) * 0.5, pw]


## Streamlined stressed-skin fuselage: spinner/cowl at the front, round radial
## cowl or tapering inline nose, deepest at the cockpit, tapering to the tail.
func _fus_mono(z: float) -> Array:
	var f: Dictionary = _shape.fuselage
	var hw: float = f.width * 0.5
	var hh: float = f.height * 0.5
	var ty: float = f.get("tail_y", 0.25)
	var cz: float = _shape.cockpit_z
	var s0: float = _nose_start()
	var w := hw
	var top := hh
	var bot := -hh
	var pw := 2.3
	if f.get("nose", "inline") == "radial":
		var cr: float = f.cowl_r
		var k := smoothstep(s0 + 0.9, s0 + 1.9, z)
		var lip := lerpf(0.9, 1.0, smoothstep(s0, s0 + 0.2, z))
		w = lerpf(cr * lip, hw, k)
		top = lerpf(cr * lip, hh, k)
		bot = lerpf(-cr * lip, -hh, k)
		pw = lerpf(2.0, 2.3, k)
	else:
		var sr: float = f.get("spinner_r", 0.3) * 1.04
		var k := sqrt(clampf((z - s0) / 1.9, 0.0, 1.0))
		w = lerpf(sr, hw, k)
		top = lerpf(sr, hh * 0.92, k)
		bot = lerpf(-sr, -hh, sqrt(k))
	# Rear: taper to the tail post.
	var rear0 := cz + 0.7
	if z > rear0:
		var u := clampf((z - rear0) / (f.tail_z - rear0), 0.0, 1.0)
		w = lerpf(hw, 0.05, pow(u, 0.85))
		top = lerpf(hh * 0.92, ty + 0.14, u)
		bot = lerpf(-hh, ty - 0.14, pow(u, 0.75))
	return [maxf(w, 0.02), top, bot, (top + bot) * 0.5, pw]


## Where the cowling starts (behind the spinner).
func _nose_start() -> float:
	var f: Dictionary = _shape.fuselage
	if f.get("nose", "inline") == "radial":
		return f.nose_z + 0.3
	return f.nose_z + 0.6


func _fus_ring(z: float, n: int) -> PackedVector3Array:
	var s := _fus(z)
	return MB.section(z, s[0], s[1], s[2], s[3], n, s[4])


func _fus_loft(nm: String, z0: float, z1: float, rings: int, n: int, mat: String, cap0 := false, cap1 := false) -> void:
	var mb := MB.new()
	var ids := []
	for k in rings + 1:
		ids.append(mb.add_ring(_fus_ring(lerpf(z0, z1, float(k) / rings), n)))
	for k in rings:
		mb.bridge(ids[k], ids[k + 1], n)
	if cap0:
		mb.cap(ids[0], n, Vector3(0, _fus(z0)[3], z0), true)
	if cap1:
		mb.cap(ids[rings], n, Vector3(0, _fus(z1)[3], z1), false)
	_add(nm, mb.commit(false), null, mat)


func _build_fuselage_p(seg: int) -> void:
	if _mono:
		_build_fuselage_mono(seg)
		return
	var f: Dictionary = _shape.fuselage
	var nz: float = f.nose_z
	var tz: float = f.tail_z
	var n := maxi(seg / 2, 10)
	var r := maxi(seg / 6, 3)
	var nose: String = f.get("nose", "rotary")
	var split := nz + 0.62
	_fus_loft("Cowl", nz, split, r * 2, n, "metal" if nose == "rotary" else "primary", true)
	_fus_loft("Body", split, tz, r * 5, n, "primary", false, true)
	var cr: float = f.get("cowl_r", 0.5)
	match nose:
		"rotary":
			# Dark engine opening with the cylinders of the rotary engine inside.
			var face := CylinderMesh.new()
			face.top_radius = cr * 0.72
			face.bottom_radius = cr * 0.72
			face.height = 0.02
			face.radial_segments = n
			var fi := _add("EngineFace", face, null, "dark")
			fi.position = Vector3(0, 0, nz + 0.06)
			fi.rotation_degrees = Vector3(90, 0, 0)
		"radiator_round":
			var rad := CylinderMesh.new()
			rad.top_radius = cr * 0.78
			rad.bottom_radius = cr * 0.78
			rad.height = 0.03
			rad.radial_segments = n
			var ri := _add("Radiator", rad, null, "dark")
			ri.position = Vector3(0, 0, nz + 0.02)
			ri.rotation_degrees = Vector3(90, 0, 0)
			for k in 5:
				var slat := BoxMesh.new()
				slat.size = Vector3(cr * 1.4, 0.025, 0.04)
				var si := _add("Shutter", slat, null, "metal")
				si.position = Vector3(0, (k - 2) * cr * 0.27, nz + 0.0)
		"radiator_car":
			var hw: float = f.width * 0.5 * 0.85
			var hh: float = f.height * 0.5 * 0.8
			var grille := BoxMesh.new()
			grille.size = Vector3(hw * 1.9, hh * 1.9, 0.08)
			var gi := _add("Radiator", grille, null, "dark")
			gi.position = Vector3(0, 0, nz + 0.02)
			var frame := BoxMesh.new()
			frame.size = Vector3(hw * 2.05, 0.06, 0.1)
			for y in [hh, -hh]:
				var fr := _add("RadiatorFrame", frame, null, "metal")
				fr.position = Vector3(0, y, nz + 0.02)
			# Exposed cylinder heads of the inline-six on top of the nose.
			for k in 6:
				var cyl := BoxMesh.new()
				cyl.size = Vector3(0.16, 0.14, 0.16)
				var ci := _add("Cylinder", cyl, null, "metal")
				ci.position = Vector3(0, _fus(nz + 0.45 + k * 0.17)[1] + 0.06, nz + 0.45 + k * 0.17)
			var pipe := PackedVector3Array([Vector3(0.42, 0.25, nz + 0.45), Vector3(0.5, 0.2, nz + 1.4), Vector3(0.52, -0.1, nz + 1.7)])
			_add("Exhaust", MB.tube(pipe, 0.05, maxi(seg / 6, 5)).commit(true), null, "exhaust")
	if nose != "radiator_car":
		# Exhaust stub(s) / oil-stained ring under the cowl.
		for side in [-1.0, 1.0]:
			var stub := PackedVector3Array([Vector3(side * cr * 0.6, -cr * 0.7, nz + 0.4), Vector3(side * cr * 0.55, -cr * 0.85, nz + 0.75)])
			_add("ExhaustStub", MB.tube(stub, 0.04, 6).commit(true), null, "exhaust")


func _build_fuselage_mono(seg: int) -> void:
	var f: Dictionary = _shape.fuselage
	var n := maxi(seg / 2, 12)
	var r := maxi(seg / 6, 3)
	var s0 := _nose_start()
	var radial: bool = f.get("nose", "inline") == "radial"
	var cowl_end := s0 + (1.3 if radial else 1.6)
	_fus_loft("Cowl", s0, cowl_end, r * 2, n, "trim" if radial else "primary", true)
	_fus_loft("Body", cowl_end, f.tail_z, r * 6, n, "primary", false, true)
	if radial:
		# Engine face: dark opening with the front row of cylinders.
		var cr: float = f.cowl_r
		var face := CylinderMesh.new()
		face.top_radius = cr * 0.82
		face.bottom_radius = cr * 0.82
		face.height = 0.02
		face.radial_segments = n
		var fi := _add("EngineFace", face, null, "dark")
		fi.position = Vector3(0, 0, s0 + 0.12)
		fi.rotation_degrees = Vector3(90, 0, 0)
		var cyls := 9 if cr < 0.7 else 9
		for k in cyls:
			var a := TAU * (k + 0.5) / cyls
			var c := PackedVector3Array([Vector3(cos(a) * cr * 0.3, sin(a) * cr * 0.3, s0 + 0.18), Vector3(cos(a) * cr * 0.74, sin(a) * cr * 0.74, s0 + 0.18)])
			_add("Cylinder", MB.tube(c, cr * 0.1, 6).commit(true), null, "metal")
		for side in [-1.0, 1.0]:
			var ex := PackedVector3Array([Vector3(side * cr * 0.7, -cr * 0.55, cowl_end - 0.2), Vector3(side * cr * 0.78, -cr * 0.62, cowl_end + 0.25)])
			_add("Exhaust", MB.tube(ex, 0.05, 6).commit(true), null, "exhaust")
	else:
		# Six exhaust stacks per side along the engine.
		for side in [-1.0, 1.0]:
			for k in 6:
				var z := s0 + 0.35 + k * 0.17
				var fs := _fus(z)
				var x: float = side * (float(fs[0]) - 0.01)
				var y: float = float(fs[1]) * 0.45
				var st := PackedVector3Array([Vector3(x, y, z), Vector3(x + side * 0.08, y - 0.02, z + 0.07)])
				_add("Exhaust", MB.tube(st, 0.035, 5).commit(true), null, "exhaust")
	if f.get("belly_scoop", false):
		var mb := MB.new()
		var ids := []
		var zs := [-0.2, 0.4, 1.4, 2.3, 3.0]
		var ws := [0.3, 0.34, 0.36, 0.3, 0.05]
		var hs := [0.32, 0.36, 0.38, 0.3, 0.04]
		var nn := maxi(seg / 3, 8)
		for k in zs.size():
			var z: float = zs[k]
			var base: float = float(_fus(z)[2]) + 0.1
			ids.append(mb.add_ring(MB.section(z, ws[k], base, base - hs[k], base - hs[k] * 0.5, nn, 2.6)))
		for k in zs.size() - 1:
			mb.bridge(ids[k], ids[k + 1], nn)
		mb.cap(ids[zs.size() - 1], nn, Vector3(0, float(_fus(3.0)[2]), 3.0), false)
		_add("BellyScoop", mb.commit(false), null, "primary")
		var mouth := BoxMesh.new()
		mouth.size = Vector3(0.56, 0.28, 0.03)
		var mi := _add("ScoopMouth", mouth, null, "dark")
		mi.position = Vector3(0, float(_fus(-0.2)[2]) - 0.08, -0.19)


# ---------------------------------------------------------------- wings

## Wing centre-line point (le) and chord at x for wing w.
func _wing_sec(w: Dictionary, x: float, side: float) -> Array:
	var half: float = w.span * 0.5
	var ax := absf(x)
	var u := clampf(ax / half, 0.0, 1.0)
	var root: float = w.chord
	var le_z: float = w.le_z + ax * tan(deg_to_rad(w.get("sweep", 0.0)))
	var c := root
	var planform: String = w.get("planform", "tapered")
	if planform == "elliptical":
		c = root * maxf(sqrt(maxf(1.0 - u * u, 0.0)), 0.14)
		le_z += (root - c) * 0.28
	else:
		c = lerpf(root, float(w.get("tip_chord", root)), u)
	# Rounded tip over the last 8% of the span.
	var tip := 0.0 if w.get("square_tip", false) else smoothstep(0.92, 1.0, u)
	var c2 := c * lerpf(1.0, 0.5, tip * tip)
	le_z += (c - c2) * 0.35
	var t: float = w.get("thick", 0.065) * lerpf(1.0, 0.7, u)
	return [Vector3(x * side if side != 0.0 else x, Derive.wing_y(w, ax), le_z), c2, t]


func _wing_secs(w: Dictionary, x0: float, x1: float, side: float, steps: int) -> Array:
	var out := []
	for k in steps + 1:
		out.append(_wing_sec(w, lerpf(x0, x1, float(k) / steps), side))
	return out


func _wing_root_x(w: Dictionary) -> float:
	# Wings that pass through the fuselage start at its side; the top wing is continuous.
	var f: Dictionary = _shape.fuselage
	var hh: float = f.height * 0.5
	if w.y > hh + 0.1:
		return 0.0
	return float(_fus(w.le_z + w.chord * 0.5)[0]) * (0.7 if _mono else 0.92)


func _build_wings_p(seg: int) -> void:
	var nprof := maxi(seg / 5, 5)
	var steps := maxi(seg / 10, 2)
	var camber := 0.02 if _mono else 0.05
	var ail_pairs := 0
	for wi in _shape.wings.size():
		var w: Dictionary = _shape.wings[wi]
		var half: float = w.span * 0.5
		var x0 := _wing_root_x(w)
		var mat := "secondary"
		if _mono:
			camber = 0.02
		for side in [-1.0, 1.0]:
			var tag := "L" if side < 0.0 else "R"
			if w.get("ailerons", false):
				var a0 := half * 0.55
				var a1 := half * 0.96
				var inner_x := x0
				if w.get("flaps", false):
					# Flap between the root and the aileron.
					var fl: Dictionary = _shape.get("flaps", {})
					var f1: float = half * fl.get("outer", 0.48)
					a0 = maxf(a0, f1 + 0.1)
					var fsteps := steps * (3 if w.has("gull") else 1)
					_add("WingFlapFwd%d%s" % [wi, tag], _airfoil_mesh(_wing_secs(w, x0, f1, side, fsteps), 0.0, 0.75, camber, nprof, Vector3.UP).commit(true), null, mat)
					_hinged("Flap" + tag, _wing_secs(w, x0, f1, side, fsteps), 0.75, camber, nprof, Vector3.UP, mat, Vector3.RIGHT)
					inner_x = f1
				_add("Wing%d%s" % [wi, tag], _airfoil_mesh(_wing_secs(w, inner_x, a0, side, steps), 0.0, 1.0, camber, nprof, Vector3.UP).commit(true), null, mat)
				_add("WingFwd%d%s" % [wi, tag], _airfoil_mesh(_wing_secs(w, a0, a1, side, steps), 0.0, 0.74, camber, nprof, Vector3.UP).commit(true), null, mat)
				_add("WingTip%d%s" % [wi, tag], _airfoil_mesh(_wing_secs(w, a1, half, side, 2), 0.0, 1.0, camber, nprof, Vector3.UP).commit(true), null, mat)
				var nm := "Aileron" + tag + ("" if ail_pairs == 0 else str(ail_pairs + 1))
				_hinged(nm, _wing_secs(w, a0, a1, side, steps), 0.74, camber, nprof, Vector3.UP, mat, Vector3.RIGHT)
			else:
				_add("Wing%d%s" % [wi, tag], _airfoil_mesh(_wing_secs(w, x0, half, side, steps * 2), 0.0, 1.0, camber, nprof, Vector3.UP).commit(true), null, mat)
		if w.get("ailerons", false):
			ail_pairs += 1
	# Small lifting fairing over the axle (Dr.I, D.VII).
	if _shape.has("axle_wing"):
		var aw: Dictionary = _shape.axle_wing
		var g: Dictionary = spec.wheels[0]
		var y: float = g.pos.y
		var z: float = g.pos.z - aw.chord * 0.4
		var secs := []
		for k in 3:
			var x := lerpf(-aw.span * 0.5, aw.span * 0.5, k / 2.0)
			secs.append([Vector3(x, y, z), aw.chord, 0.12])
		_add("AxleWing", _airfoil_mesh(secs, 0.0, 1.0, 0.03, nprof, Vector3.UP).commit(true), null, "secondary")


# ---------------------------------------------------------------- struts and wires

func _wing_point(w: Dictionary, x: float, c: float) -> Vector3:
	var s := _wing_sec(w, absf(x), 1.0)
	var le: Vector3 = s[0]
	return Vector3(x, le.y, le.z + c * float(s[1]))


func _strut(a: Vector3, b: Vector3, r: float, mat := "wood") -> void:
	_add("Strut", MB.tube(PackedVector3Array([a, b]), r, 6).commit(true), null, mat)


func _build_struts_p(seg: int) -> void:
	var wings: Array = _shape.wings
	var top: Dictionary = wings[0]
	var bottom: Dictionary = wings[wings.size() - 1]
	var st: Dictionary = _shape.struts
	var kind: String = st.get("type", "pair")
	var f: Dictionary = _shape.fuselage
	var wire_r := 0.006 if seg >= 24 else 0.0
	# Cabane struts: fuselage top to the centre of the top wing.
	if top.y > f.height * 0.5:
		for side in [-1.0, 1.0]:
			for c in [0.2, 0.65]:
				var tp := _wing_point(top, side * 0.35, c)
				var zb: float = tp.z + 0.05
				var base := Vector3(side * _fus(zb)[0] * 0.75, _fus(zb)[1] - 0.02, zb)
				_strut(base, tp, 0.022, "metal")
	# Interplane struts.
	for at in st.get("at", [0.65]):
		for side in [-1.0, 1.0]:
			var x: float = side * minf(float(at) * top.span * 0.5, bottom.span * 0.5 - 0.15)
			match kind:
				"v":
					var low := _wing_point(bottom, x, 0.45)
					_strut(low, _wing_point(top, x, 0.15), 0.028)
					_strut(low, _wing_point(top, x, 0.75), 0.028)
				"single":
					for c in [0.3, 0.6]:
						_strut(_wing_point(bottom, x, c), _wing_point(top, x, c), 0.032)
				"n":
					_strut(_wing_point(bottom, x, 0.2), _wing_point(top, x, 0.2), 0.026, "metal")
					_strut(_wing_point(bottom, x, 0.7), _wing_point(top, x, 0.7), 0.026, "metal")
					_strut(_wing_point(bottom, x, 0.2), _wing_point(top, x, 0.7), 0.024, "metal")
				_:
					_strut(_wing_point(bottom, x, 0.2), _wing_point(top, x, 0.2), 0.028)
					_strut(_wing_point(bottom, x, 0.72), _wing_point(top, x, 0.72), 0.028)
			# Flying and landing wires (an X in the front of each bay).
			if wire_r > 0.0 and kind != "single":
				var root_x: float = side * _wing_root_x(bottom)
				var root_low := _wing_point(bottom, root_x, 0.25)
				var root_top := _wing_point(top, side * 0.3, 0.25)
				_strut(root_low, _wing_point(top, x, 0.25), wire_r, "wire")
				_strut(root_top, _wing_point(bottom, x, 0.25), wire_r, "wire")


# ---------------------------------------------------------------- tail

func _build_tail_p(seg: int) -> void:
	var t: Dictionary = _shape.tail
	var f: Dictionary = _shape.fuselage
	var nprof := maxi(seg / 6, 4)
	var steps := maxi(seg / 10, 2)
	var ty: float = f.get("tail_y", 0.1)
	var tz: float = f.tail_z
	var sy := ty + 0.02
	for side in [-1.0, 1.0]:
		var tag := "L" if side < 0.0 else "R"
		var secs := []
		for k in steps + 1:
			var u := float(k) / steps
			var x: float = side * lerpf(0.0, t.span * 0.5, u)
			var c: float = t.chord * lerpf(1.0, 0.55, u * u)
			secs.append([Vector3(x, sy, t.z + (t.chord - c) * 0.5 * u), c, 0.07])
		_add("Stab" + tag, _airfoil_mesh(secs, 0.0, 0.6, 0.0, nprof, Vector3.UP).commit(true), null, "primary")
		_hinged("Elevator" + tag, secs, 0.6, 0.0, nprof, Vector3.UP, "primary", Vector3.RIGHT)
	var hinge_z := tz - 0.03
	var fsecs := []
	var rh: float = t.get("rudder_h", 1.0)
	var rc: float = t.get("rudder_chord", 0.6)
	if t.get("fin", true):
		var fh: float = t.fin_h
		var fc: float = t.fin_chord
		for k in steps + 1:
			var u := float(k) / steps
			var c := fc * lerpf(1.0, 0.35, u)
			fsecs.append([Vector3(0, ty + 0.05 + fh * u, hinge_z - c), c, 0.08])
		_add("Fin", _airfoil_mesh(fsecs, 0.0, 1.0, 0.0, nprof, Vector3.RIGHT).commit(true), null, "primary")
	# Rudder hinged at its leading edge; rounded "comma" outline.
	var rsecs := []
	var y0 := ty - 0.22
	for k in steps * 2 + 1:
		var u := float(k) / (steps * 2)
		var c := rc * (0.35 + 0.65 * sin(lerpf(0.15, 0.95, u) * PI))
		rsecs.append([Vector3(0, y0 + rh * u, hinge_z), c, 0.07])
	_hinged("Rudder", rsecs, 0.0, 0.0, nprof, Vector3.RIGHT, "primary", Vector3.UP)
	_rudder_stripes(rsecs, hinge_z)


func _rudder_stripes(rsecs: Array, hinge_z: float) -> void:
	var ins: String = spec.get("insignia", "")
	if not INSIGNIA.has(ins) or not _surfaces.has("Rudder"):
		return
	var pivot: Node3D = _surfaces["Rudder"][0]
	var cols: Array = INSIGNIA[ins]
	var y0: float = (rsecs[0][0] as Vector3).y
	var y1: float = (rsecs[rsecs.size() - 1][0] as Vector3).y
	var h := (y1 - y0) * 0.8
	var c: float = 0.0
	for s in rsecs:
		c = maxf(c, float(s[1]))
	# UK: red at the trailing edge; France: blue at the hinge (here: order in INSIGNIA).
	for k in 3:
		var b := BoxMesh.new()
		b.size = Vector3(0.075, h, c * 0.3)
		# Blue at the hinge, red at the trailing edge (UK and France).
		var mat := _mat(cols[k] if ins == "uk" else cols[2 - k], 0.6, 0.0)
		var mi := _add("RudderStripe", b, pivot)
		mi.material_override = mat
		mi.position = Vector3(0, (y0 + y1) * 0.5, hinge_z + c * (0.17 + 0.3 * k)) - pivot.position


# ---------------------------------------------------------------- cockpit and pilot

func _build_cockpit_p(seg: int) -> void:
	var cz: float = _shape.cockpit_z
	var top: float = _fus(cz)[1]
	var n := maxi(seg / 2, 10)
	var hole := CylinderMesh.new()
	hole.top_radius = 0.33
	hole.bottom_radius = 0.33
	hole.height = 0.02
	hole.radial_segments = n
	var hi := _add("CockpitOpening", hole, null, "interior")
	hi.position = Vector3(0, top + 0.005, cz)
	hi.scale = Vector3(1.0, 1.0, 1.5)
	if _shape.has("canopy"):
		_build_canopy_p(seg)
	else:
		var rim := PackedVector3Array()
		for k in n + 1:
			var a := float(k) / n * TAU
			rim.append(Vector3(cos(a) * 0.35, top + 0.02, cz + sin(a) * 0.52))
		_add("Coaming", MB.tube(rim, 0.03, 6).commit(true), null, "leather")
		var ws := BoxMesh.new()
		ws.size = Vector3(0.34, 0.2, 0.01)
		var wi := _add("Windscreen", ws, null, "glass")
		wi.position = Vector3(0, top + 0.12, cz - 0.62)
		wi.rotation_degrees = Vector3(-25, 0, 0)
	# Pilot
	_pilot = _node("Pilot", Vector3.ZERO)
	var torso := CapsuleMesh.new()
	torso.radius = 0.2
	torso.height = 0.7
	torso.radial_segments = maxi(seg / 2, 8)
	torso.rings = maxi(seg / 8, 2)
	var to := _add("Torso", torso, _pilot, "leather")
	to.position = Vector3(0, top - 0.05, cz + 0.12)
	to.rotation_degrees = Vector3(8, 0, 0)
	to.scale = Vector3(1.25, 1.0, 0.9)
	var eye: Vector3 = spec.pilot_eye
	_head = _node("Head", Vector3(0, eye.y - 0.04, cz + 0.05), _pilot)
	var face := _add("Face", _sphere(0.11, seg), _head, "skin")
	face.position = Vector3(0, -0.01, -0.03)
	var helmet := _add("Helmet", _sphere(0.125, seg), _head, "leather")
	helmet.position = Vector3(0, 0.03, 0.02)
	helmet.scale = Vector3(1.0, 0.95, 1.05)
	for side in [-1.0, 1.0]:
		var lens := CylinderMesh.new()
		lens.top_radius = 0.035
		lens.bottom_radius = 0.035
		lens.height = 0.03
		lens.radial_segments = 10
		var li := _add("Goggle", lens, _head, "chrome")
		li.position = Vector3(side * 0.045, 0.03, -0.12)
		li.rotation_degrees = Vector3(90, 0, 0)
	var strap := TorusMesh.new()
	strap.inner_radius = 0.118
	strap.outer_radius = 0.132
	strap.rings = 16
	strap.ring_segments = 4
	var sti := _add("GoggleStrap", strap, _head, "dark")
	sti.position = Vector3(0, 0.03, 0.0)
	if _mono:
		# Oxygen mask instead of the WW1 scarf.
		var mask := CapsuleMesh.new()
		mask.radius = 0.045
		mask.height = 0.12
		var mk := _add("OxygenMask", mask, _head, "dark")
		mk.position = Vector3(0, -0.06, -0.11)
		mk.rotation_degrees = Vector3(70, 0, 0)
		_add("Stick", MB.tube(PackedVector3Array([Vector3(0, top - 0.5, cz - 0.3), Vector3(0, top - 0.15, cz - 0.38)]), 0.018, 5).commit(true), _pilot, "dark")
		return
	# Scarf trailing in the wind (animated).
	_scarf = _node("Scarf", Vector3(0, eye.y - 0.17, cz + 0.12), _pilot)
	var path := PackedVector3Array([Vector3.ZERO, Vector3(0.03, 0.02, 0.25), Vector3(-0.02, 0.03, 0.5), Vector3(0.02, 0.02, 0.72)])
	_add("ScarfCloth", MB.tube(path, 0.035, 5).commit(true), _scarf, "scarf")
	var collar := TorusMesh.new()
	collar.inner_radius = 0.06
	collar.outer_radius = 0.1
	collar.rings = 12
	collar.ring_segments = 5
	var co := _add("ScarfCollar", collar, _pilot, "scarf")
	co.position = Vector3(0, eye.y - 0.16, cz + 0.05)
	# Stick
	_add("Stick", MB.tube(PackedVector3Array([Vector3(0, top - 0.5, cz - 0.3), Vector3(0, top - 0.15, cz - 0.38)]), 0.018, 5).commit(true), _pilot, "dark")


## Canopy: fixed windscreen + sliding hood (O opens it). "bubble" is
## all glass; "framed" adds frame bows.
func _canopy_arch_p(z: float, grow: float, n: int) -> PackedVector3Array:
	var c: Dictionary = _shape.canopy
	var u := clampf((z - c.z0) / (c.z1 - c.z0), 0.0, 1.0)
	var rise := smoothstep(0.0, 0.3, u)
	var fall := 1.0 - smoothstep(0.55, 1.0, u)
	var base: float = float(_fus(z)[1]) - 0.04
	var h: float = c.h * rise * lerpf(0.12, 1.0, fall) * grow
	var w: float = maxf(float(_fus(z)[0]) * 0.78, 0.12) * lerpf(0.75, 1.0, rise) * grow
	return _canopy_arch(z, w, base + maxf(h, 0.02), base, n)


func _canopy_loft_p(z0: float, z1: float, rings: int, n: int, grow: float) -> MB:
	var mb := MB.new()
	var ids := []
	for k in rings + 1:
		ids.append(mb.add_ring(_canopy_arch_p(lerpf(z0, z1, float(k) / rings), grow, n)))
	for k in rings:
		mb.bridge(ids[k], ids[k + 1], n + 1, false)
	return mb


func _build_canopy_p(seg: int) -> void:
	var c: Dictionary = _shape.canopy
	var n := maxi(seg / 2, 10)
	var rings := maxi(seg / 4, 5)
	var z0: float = c.z0
	var z1: float = c.z1
	var zw := lerpf(z0, z1, 0.28)
	_add("Windscreen", _canopy_loft_p(z0, zw, maxi(rings / 2, 2), n, 1.0).commit(false), null, "glass")
	_canopy_slide = _node("CanopySlide", Vector3.ZERO)
	_add("Hood", _canopy_loft_p(zw, z1, rings, n, 1.04).commit(false), _canopy_slide, "glass")
	var fr := maxi(seg / 8, 4)
	_add("WindscreenFrame", MB.tube(_canopy_arch_p(zw, 1.01, n), 0.022, fr).commit(true), null, "dark")
	if c.type == "framed":
		for k in 3:
			var z := lerpf(zw + 0.05, z1 - 0.1, (k + 1) / 4.0)
			_add("HoodFrame", MB.tube(_canopy_arch_p(z, 1.05, n), 0.018, fr).commit(true), _canopy_slide, "dark")
		var spine := PackedVector3Array()
		for k in 6:
			var z := lerpf(zw, z1 - 0.15, k / 5.0)
			var arch := _canopy_arch_p(z, 1.05, 2)
			spine.append(arch[1])
		_add("HoodSpine", MB.tube(spine, 0.016, fr).commit(true), _canopy_slide, "dark")
	else:
		_add("HoodFrame", MB.tube(_canopy_arch_p(zw + 0.04, 1.05, n), 0.02, fr).commit(true), _canopy_slide, "dark")


# ---------------------------------------------------------------- propeller

func _build_prop_p(seg: int) -> void:
	var r: float = _shape.prop_d * 0.5
	_prop = _node("Propeller", Vector3(0, _shape.get("thrust_y", 0.0), _shape.prop_z))
	var boss := CylinderMesh.new()
	boss.top_radius = 0.11
	boss.bottom_radius = 0.11
	boss.height = 0.16
	boss.radial_segments = maxi(seg / 3, 8)
	var bi := _add("Hub", boss, _prop, "metal")
	bi.rotation_degrees = Vector3(90, 0, 0)
	if _shape.fuselage.get("spinner", false):
		var sp := _add("Spinner", _sphere(0.22, seg), _prop, "metal")
		sp.position = Vector3(0, 0, -0.05)
		sp.scale = Vector3(1.0, 1.0, 1.4)
	if _mono:
		# Ogive spinner from the tip (nose_z) back to the cowling.
		var f: Dictionary = _shape.fuselage
		var sr: float = f.get("spinner_r", 0.3)
		var tip_z: float = float(f.nose_z) - float(_shape.prop_z)
		var back_z: float = _nose_start() - float(_shape.prop_z)
		var mb := MB.new()
		var nn := maxi(seg / 2, 10)
		var ids := []
		var steps := maxi(seg / 6, 4)
		for k in steps + 1:
			var u := float(k) / steps
			var rr := maxf(sr * sqrt(u) , 0.005)
			ids.append(mb.add_ring(MB.section(lerpf(tip_z, back_z, u), rr, rr, -rr, 0.0, nn, 2.0)))
		for k in steps:
			mb.bridge(ids[k], ids[k + 1], nn)
		mb.cap(ids[steps], nn, Vector3(0, 0, back_z), false)
		_add("Spinner", mb.commit(true), _prop, "trim")
	_prop_blades = _node("Blades", Vector3.ZERO, _prop)
	var nb: int = _shape.get("blades", 2)
	var bn := maxi(seg / 8, 3)
	for b in nb:
		var holder := _node("Blade%d" % b, Vector3.ZERO, _prop_blades)
		holder.rotation = Vector3(0, 0, TAU * b / nb)
		var secs := []
		var steps := maxi(seg / 8, 3)
		var wide := 1.35 if _mono else 1.0
		for k in steps + 1:
			var u := float(k) / steps
			var chord := (0.19 * sin(lerpf(0.25, 0.92, u) * PI) + 0.03) * wide
			secs.append([lerpf(0.08, r, u), chord, lerpf(0.2, 0.08, u), lerpf(40.0, 16.0, u)])
		_add("Blade", _blade_mesh(secs, bn).commit(true), holder, "dark" if _mono else "prop")
	var disc := CylinderMesh.new()
	disc.top_radius = r
	disc.bottom_radius = r
	disc.height = 0.005
	disc.radial_segments = maxi(seg, 16)
	_prop_disc = _add("PropBlur", disc, _prop, "blur")
	_prop_disc.rotation_degrees = Vector3(90, 0, 0)
	_prop_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _shape.fuselage.get("nose", "") == "rotary":
		# The whole rotary engine spins with the propeller: cylinders in the cowl mouth.
		var cr: float = _shape.fuselage.get("cowl_r", 0.5)
		for k in 9:
			var a := TAU * k / 9.0
			var cyl := PackedVector3Array([Vector3(cos(a) * 0.12, sin(a) * 0.12, 0.22), Vector3(cos(a) * cr * 0.7, sin(a) * cr * 0.7, 0.22)])
			_add("RotaryCylinder", MB.tube(cyl, 0.055, 6).commit(true), _prop, "metal")


# ---------------------------------------------------------------- landing gear

func _build_gear_p(seg: int) -> void:
	var f: Dictionary = _shape.fuselage
	var wheels: Array = spec.wheels
	var fr := maxi(seg / 6, 5)
	var main_l: Dictionary = wheels[0]
	var axle_y: float = main_l.pos.y
	var mz: float = main_l.pos.z
	# V struts from the fuselage bottom to the axle, and the axle itself.
	for side in [-1.0, 1.0]:
		var ax := Vector3(side * 0.32, axle_y + 0.04, mz)
		for dz in [-0.45, 0.4]:
			var zb: float = mz + dz
			_strut(Vector3(side * _fus(zb)[0] * 0.8, _fus(zb)[2] + 0.02, zb), ax, 0.026, "metal")
	_strut(Vector3(-absf(main_l.pos.x) + 0.06, axle_y, mz), Vector3(absf(main_l.pos.x) - 0.06, axle_y, mz), 0.025, "metal")
	for i in wheels.size():
		var w: Dictionary = wheels[i]
		var p: Vector3 = w.pos
		var radius: float = w.radius
		var is_tail: bool = w.name == "Tail"
		var pivot := _node(String(w.name) + "Gear", p)
		var slider := _node("Slider", Vector3.ZERO, pivot)
		var wheel := _node("Wheel", Vector3.ZERO, slider)
		if is_tail:
			# Tail skid: an ash runner from the fuselage bottom to the ground.
			var bot: float = _fus(p.z - 0.35)[2]
			var skid := PackedVector3Array([Vector3(0, bot - p.y + 0.02, -0.35), Vector3(0, -radius * 0.5, 0.05), Vector3(0, -radius, 0.12)])
			_add("Skid", MB.tube(skid, 0.03, fr).commit(true), slider, "wood")
		else:
			var tyre := TorusMesh.new()
			tyre.inner_radius = radius * 0.72
			tyre.outer_radius = radius
			tyre.rings = maxi(seg / 2, 10)
			tyre.ring_segments = maxi(seg / 6, 5)
			var ty := _add("Tyre", tyre, wheel, "tyre")
			ty.rotation_degrees = Vector3(0, 0, 90)
			ty.scale = Vector3(1.0, 1.4, 1.0)
			# Fabric wheel cover (disc), with a mark so the spin shows.
			var cover := CylinderMesh.new()
			cover.top_radius = radius * 0.8
			cover.bottom_radius = radius * 0.8
			cover.height = 0.1
			cover.radial_segments = maxi(seg / 2, 10)
			var cv := _add("WheelCover", cover, wheel, "trim")
			cv.rotation_degrees = Vector3(0, 0, 90)
			var mark := BoxMesh.new()
			mark.size = Vector3(0.11, radius * 1.2, 0.05)
			_add("WheelMark", mark, wheel, "dark")
		_gear.append({"pivot": pivot, "slider": slider, "wheel": wheel, "axis": Vector3.RIGHT, "angle": 0.0, "nose": is_tail})


# ---------------------------------------------------------------- retractable gear (monoplanes)

func _build_retract_gear_p(seg: int) -> void:
	var wheels: Array = spec.wheels
	var gear: Dictionary = _shape.gear
	var w0: Dictionary = _shape.wings[0]
	var fr := maxi(seg / 6, 6)
	var fold: String = gear.get("fold", "inward")
	for i in wheels.size():
		var w: Dictionary = wheels[i]
		var p: Vector3 = w.pos
		var radius: float = w.radius
		var is_tail: bool = w.name == "Tail"
		var top_y: float
		if is_tail:
			top_y = float(_fus(p.z)[2]) + 0.05
		else:
			var sec := _wing_sec(w0, absf(p.x), 1.0)
			top_y = Derive.wing_y(w0, absf(p.x)) - float(sec[1]) * float(sec[2]) * 0.3
		var length := top_y - p.y
		var pivot := _node(String(w.name) + "Gear", Vector3(p.x, top_y, p.z))
		var axis := Vector3.RIGHT
		var ang := 0.0
		if is_tail:
			if w.get("retract", false):
				ang = -PI / 2.0
		elif fold == "back":
			ang = -PI / 2.0
		else:
			axis = Vector3.BACK
			var inward := PI / 2.0 if p.x < 0.0 else -PI / 2.0
			ang = inward if fold == "inward" else -inward
		var leg_r := 0.035 if is_tail else 0.07
		_add("Oleo", MB.tube(PackedVector3Array([Vector3(0, 0.05, 0), Vector3(0, -length * 0.55, 0)]), leg_r, fr).commit(true), pivot, "metal")
		if not is_tail:
			var door := BoxMesh.new()
			door.size = Vector3(0.025, length * 0.75, radius * 1.4)
			var d := _add("Door", door, pivot, "secondary")
			d.position = Vector3(signf(p.x) * 0.13 * (1.0 if fold != "outward" else -1.0), -length * 0.38, 0)
		var slider := _node("Slider", Vector3.ZERO, pivot)
		_add("Piston", MB.tube(PackedVector3Array([Vector3(0, -length * 0.5, 0), Vector3(0, -length, 0)]), leg_r * 0.7, fr).commit(true), slider, "chrome")
		var wheel := _node("Wheel", Vector3(0, -length, 0), slider)
		var tyre := TorusMesh.new()
		tyre.inner_radius = radius * 0.55
		tyre.outer_radius = radius
		tyre.rings = maxi(seg / 2, 10)
		tyre.ring_segments = maxi(seg / 6, 5)
		var ty := _add("Tyre", tyre, wheel, "tyre")
		ty.rotation_degrees = Vector3(0, 0, 90)
		ty.scale = Vector3(1.0, 1.5 if not is_tail else 1.2, 1.0)
		var hub := CylinderMesh.new()
		hub.top_radius = radius * 0.58
		hub.bottom_radius = radius * 0.58
		hub.height = radius * 0.5
		hub.radial_segments = maxi(seg / 2, 8)
		var hb := _add("Hub", hub, wheel, "metal")
		hb.rotation_degrees = Vector3(0, 0, 90)
		var mark := BoxMesh.new()
		mark.size = Vector3(radius * 0.52, radius * 0.9, 0.04)
		_add("HubMark", mark, wheel, "dark")
		_gear.append({"pivot": pivot, "slider": slider, "wheel": wheel, "axis": axis, "angle": ang, "nose": is_tail})


func _build_mono_details_p(seg: int) -> void:
	var f: Dictionary = _shape.fuselage
	var w0: Dictionary = _shape.wings[0]
	if f.get("wing_radiators", false):
		for side in [-1.0, 1.0]:
			var x: float = side * (float(_fus(0.0)[0]) + 0.75)
			var sec := _wing_sec(w0, absf(x), 1.0)
			var le: Vector3 = sec[0]
			var rad := BoxMesh.new()
			rad.size = Vector3(0.45, 0.2, 1.1)
			var ri := _add("Radiator", rad, null, "primary")
			ri.position = Vector3(x, Derive.wing_y(w0, absf(x)) - float(sec[1]) * 0.07 - 0.1, le.z + float(sec[1]) * 0.5)
			var mouth := BoxMesh.new()
			mouth.size = Vector3(0.4, 0.15, 0.02)
			var mo := _add("RadiatorMouth", mouth, null, "dark")
			mo.position = ri.position + Vector3(0, 0, -0.56)
	if _shape.has("hook"):
		var h: Dictionary = _shape.hook
		_hook = _node("Tailhook", h.pivot)
		var l: float = h.len
		_add("HookRod", MB.tube(PackedVector3Array([Vector3(0, 0, -0.05), Vector3(0, 0, l - 0.1)]), 0.03, 6).commit(true), _hook, "dark")
		_add("HookShoe", MB.tube(PackedVector3Array([Vector3(0, 0.02, l - 0.15), Vector3(0, -0.07, l), Vector3(0, 0.0, l + 0.1)]), 0.045, 6).commit(true), _hook, "trim")
		_hook.basis = Basis(Vector3.RIGHT, deg_to_rad(-8.0))


# ---------------------------------------------------------------- guns and markings

func _build_guns_p(seg: int) -> void:
	for g in spec.get("guns", []):
		var p: Vector3 = g.pos
		var body := PackedVector3Array([p + Vector3(0, 0, 0.75 if not _mono else 0.5), p])
		_add("Gun", MB.tube(body, 0.045, maxi(seg / 6, 6)).commit(true), null, "dark")
		var muzzle := PackedVector3Array([p, p + Vector3(0, 0, -0.12)])
		_add("Muzzle", MB.tube(muzzle, 0.02, 6).commit(true), null, "black")


func _build_insignia_p(seg: int) -> void:
	var ins: String = spec.get("insignia", "")
	if ins == "":
		return
	var wings: Array = _shape.wings
	var top: Dictionary = wings[0]
	var bottom: Dictionary = wings[wings.size() - 1]
	var n := maxi(seg / 2, 16)
	for side in [-1.0, 1.0]:
		# Upper surface of the top wing, lower surface of the bottom wing.
		for spot in [[top, 1.0], [bottom, -1.0]]:
			var w: Dictionary = spot[0]
			var up: float = spot[1]
			var x: float = side * w.span * 0.5 * 0.72
			var s := _wing_sec(w, absf(x), 1.0)
			var c: float = s[1]
			var surf := MB.airfoil(0.4, w.get("thick", 0.065), 0.05)
			var p := _wing_point(w, x, 0.4) + Vector3(0, (surf.x if up > 0.0 else surf.y) * c + up * 0.012, 0)
			_mark(ins, p, Basis.IDENTITY if up > 0.0 else Basis(Vector3.RIGHT, PI), c * 0.36, n)
		# Fuselage sides.
		var cz: float = _shape.cockpit_z
		var z: float = lerpf(cz, _shape.fuselage.tail_z, 0.42)
		var fs := _fus(z)
		var p2 := Vector3(side * (float(fs[0]) + 0.012), fs[3], z)
		_mark(ins, p2, Basis(Vector3.BACK, -side * PI * 0.5), (float(fs[1]) - float(fs[2])) * 0.38, n)


## A national marking lying on a surface. basis * UP = the surface normal.
func _mark(ins: String, pos: Vector3, b: Basis, r: float, n: int) -> void:
	var root := _node("Insignia", pos)
	root.basis = b
	if ins == "de":
		# Straight-armed cross with a white outline.
		for layer in [["white", 2.0, 0.62, 0.0], ["black", 1.72, 0.36, 0.006]]:
			for rot in [0.0, PI * 0.5]:
				var bar := BoxMesh.new()
				bar.size = Vector3(r * float(layer[1]), 0.004, r * float(layer[2]))
				var bi := _add("Cross", bar, root, layer[0])
				bi.position = Vector3(0, layer[3], 0)
				bi.rotation = Vector3(0, rot, 0)
		return
	if ins == "jp":
		var d := CylinderMesh.new()
		d.top_radius = r * 0.85
		d.bottom_radius = d.top_radius
		d.height = 0.004
		d.radial_segments = n
		var di := _add("Hinomaru", d, root)
		di.material_override = _mat(Color(0.75, 0.06, 0.06), 0.6, 0.0)
		return
	if ins == "su":
		# Red star with a white border.
		var w := _add("StarBorder", _star_mesh(r * 1.12), root, "white")
		var red := _add("Star", _star_mesh(r * 0.95), root)
		red.material_override = _mat(Color(0.75, 0.06, 0.06), 0.6, 0.0)
		red.position = Vector3(0, 0.003, 0)
		return
	if ins == "us":
		var blue := _mat(Color(0.08, 0.13, 0.35), 0.6, 0.0)
		for side in [-1.0, 1.0]:
			var bar := BoxMesh.new()
			bar.size = Vector3(r * 0.95, 0.004, r * 0.45)
			var bo := _add("BarOutline", bar, root)
			bo.material_override = blue
			bo.position = Vector3(side * r * 1.25, 0.0, 0)
			var wb := BoxMesh.new()
			wb.size = Vector3(r * 0.85, 0.004, r * 0.3)
			var bi := _add("Bar", wb, root, "white")
			bi.position = Vector3(side * r * 1.25, 0.003, 0)
		var disc := CylinderMesh.new()
		disc.top_radius = r
		disc.bottom_radius = r
		disc.height = 0.004
		disc.radial_segments = n
		var dd := _add("StarDisc", disc, root)
		dd.material_override = blue
		var star := _add("Star", _star_mesh(r * 0.95), root, "white")
		star.position = Vector3(0, 0.004, 0)
		return
	if not INSIGNIA.has(ins):
		return
	var cols: Array = INSIGNIA[ins]
	for k in 3:
		var d := CylinderMesh.new()
		d.top_radius = r * (1.0 - k * 0.33)
		d.bottom_radius = d.top_radius
		d.height = 0.004
		d.radial_segments = n
		var di := _add("Roundel", d, root)
		di.material_override = _mat(cols[k], 0.6, 0.0)
		di.position = Vector3(0, 0.003 * k, 0)


## Flat five-pointed star in the XZ plane (both faces), first point toward -Z.
func _star_mesh(r: float) -> ArrayMesh:
	var v := PackedVector3Array()
	var c := Vector3(0, 0.002, 0)
	var pts := []
	for k in 10:
		var a := -PI * 0.5 + TAU * k / 10.0
		var rr := r if k % 2 == 0 else r * 0.38
		pts.append(Vector3(cos(a) * rr, 0.002, sin(a) * rr))
	for k in 10:
		var a: Vector3 = pts[k]
		var b: Vector3 = pts[(k + 1) % 10]
		v.append_array([c, a, b, c, b, a])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in v:
		st.add_vertex(p)
	st.index()
	st.generate_normals()
	return st.commit()


# ---------------------------------------------------------------- animation

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var ail := 0.0
	var roll_in := 0.0
	var yaw_in := 0.0
	var pitch_in := 0.0
	var speed := 30.0
	if plane:
		ail = plane.surface_inputs().x
		roll_in = plane.in_roll
		yaw_in = plane.in_yaw
		pitch_in = plane.in_pitch
		speed = plane.airspeed
	var a_max := deg_to_rad(18.0)
	if plane:
		_set_surface("FlapL", plane.flaps * deg_to_rad(spec.flap_max_deg))
		_set_surface("FlapR", plane.flaps * deg_to_rad(spec.flap_max_deg))
	_set_surface("AileronR2", -ail * a_max)
	_set_surface("AileronL2", ail * a_max)
	# Pilot looks into the turn and up when pulling.
	if _head:
		var want_yaw := clampf(roll_in * 35.0 + yaw_in * 20.0, -60.0, 60.0)
		var want_pitch := clampf(pitch_in * 12.0, -10.0, 15.0)
		var k := 1.0 - exp(-3.0 * delta)
		_head_yaw = lerpf(_head_yaw, want_yaw, k)
		_head_pitch = lerpf(_head_pitch, want_pitch, k)
		_head.basis = Basis(Vector3.UP, deg_to_rad(-_head_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(_head_pitch))
	if _scarf:
		var flap := clampf(speed / 40.0, 0.2, 1.5)
		_scarf.basis = Basis(Vector3.UP, sin(_time * 9.0) * 0.18 * flap) * Basis(Vector3.RIGHT, 0.05 + sin(_time * 13.0 + 1.0) * 0.12 * flap + (1.0 - clampf(speed / 25.0, 0.0, 1.0)) * 0.9)
