extends "res://scripts/aircraft_model.gd"
## Code-built aircraft model generated from a plane's "shape" data
## (scripts/planes/*.gd), so any plane in the catalog can be shown before a
## hand-made Blender model exists.
##
## This first version builds early piston planes: fabric biplanes and
## triplanes with rotary or water-cooled engines, struts and bracing wires,
## open cockpit with a pilot in a leather helmet, fixed tail-skid
## undercarriage, national markings and guns.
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
	_build_fuselage_p(seg)
	_build_wings_p(seg)
	_build_struts_p(seg)
	_build_tail_p(seg)
	_build_cockpit_p(seg)
	_build_prop_p(seg)
	_build_gear_p(seg)
	_build_guns_p(seg)
	_build_insignia_p(seg)


static func AircraftData_get(id: String) -> Dictionary:
	return load("res://scripts/aircraft_data.gd").get_plane(id)


var _painted := false


func set_paint(p: Color, s: Color, t: Color) -> void:
	_painted = true
	super.set_paint(p, s, t)


# ---------------------------------------------------------------- fuselage

## [half width, top y, bottom y, centre y, superellipse power] at z.
func _fus(z: float) -> Array:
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


# ---------------------------------------------------------------- wings

## Wing centre-line point (le) and chord at x for wing w.
func _wing_sec(w: Dictionary, x: float, side: float) -> Array:
	var half: float = w.span * 0.5
	var u := clampf(absf(x) / half, 0.0, 1.0)
	var chord: float = w.chord
	var le_z: float = w.le_z + absf(x) * tan(deg_to_rad(w.get("sweep", 0.0)))
	# Rounded tip over the last 8% of the span.
	var tip := smoothstep(0.9, 1.0, u)
	var c := chord * lerpf(1.0, 0.45, tip * tip)
	le_z += (chord - c) * 0.35
	var y: float = w.y + absf(x) * tan(deg_to_rad(w.get("dihedral", 0.0)))
	return [Vector3(x * side if side != 0.0 else x, y, le_z), c, w.get("thick", 0.065)]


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
	return _fus(w.le_z + w.chord * 0.5)[0] * 0.92


func _build_wings_p(seg: int) -> void:
	var nprof := maxi(seg / 5, 5)
	var steps := maxi(seg / 10, 2)
	var camber := 0.05
	var ail_pairs := 0
	for wi in _shape.wings.size():
		var w: Dictionary = _shape.wings[wi]
		var half: float = w.span * 0.5
		var x0 := _wing_root_x(w)
		var mat := "secondary"
		for side in [-1.0, 1.0]:
			var tag := "L" if side < 0.0 else "R"
			if w.get("ailerons", false):
				var a0 := half * 0.55
				var a1 := half * 0.96
				_add("Wing%d%s" % [wi, tag], _airfoil_mesh(_wing_secs(w, x0, a0, side, steps), 0.0, 1.0, camber, nprof, Vector3.UP).commit(true), null, mat)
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
	_prop_blades = _node("Blades", Vector3.ZERO, _prop)
	var nb: int = _shape.get("blades", 2)
	var bn := maxi(seg / 8, 3)
	for b in nb:
		var holder := _node("Blade%d" % b, Vector3.ZERO, _prop_blades)
		holder.rotation = Vector3(0, 0, TAU * b / nb)
		var secs := []
		var steps := maxi(seg / 8, 3)
		for k in steps + 1:
			var u := float(k) / steps
			var chord := 0.19 * sin(lerpf(0.25, 0.92, u) * PI) + 0.03
			secs.append([lerpf(0.08, r, u), chord, lerpf(0.2, 0.08, u), lerpf(40.0, 16.0, u)])
		_add("Blade", _blade_mesh(secs, bn).commit(true), holder, "prop")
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


# ---------------------------------------------------------------- guns and markings

func _build_guns_p(seg: int) -> void:
	for g in spec.get("guns", []):
		var p: Vector3 = g.pos
		var body := PackedVector3Array([p + Vector3(0, 0, 0.75), p])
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
