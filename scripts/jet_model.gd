extends "res://scripts/parametric_model.gd"
## Code-built jet aircraft from a catalog "shape" (kind "jet"): pointed or
## intake nose, side / chin / nacelle intakes, nozzles with an afterburner
## flame, swept or delta wings (optionally variable-sweep), leading-edge
## extensions, all-moving tailplanes, single or twin fins and tricycle gear.
## Animation: control surfaces, flaps, gear, canopy (hinged at the rear),
## swing wings, afterburner flame and the pilot's head (from the parent).

var _flames: Array[Node3D] = []
var _swing_pivots: Array[Node3D] = []
var _swing_sweep := 0.0
var _tvc: Array[Node3D] = []


func _build_jet(seg: int) -> void:
	_flames.clear()
	_swing_pivots.clear()
	_tvc.clear()
	_mats["flame"] = _flame_mat(Color(1.0, 0.55, 0.2))
	_mats["flame_core"] = _flame_mat(Color(0.55, 0.65, 1.0))
	_mats["nozzle"] = _mat(Color(0.3, 0.29, 0.28), 0.45, 0.8)
	_build_fuselage_jet(seg)
	_build_intakes(seg)
	_build_nozzles(seg)
	_build_wings_p(seg)
	if _shape.has("swing"):
		_make_swing(seg)
	if _shape.has("lex"):
		_build_lex(seg)
	if _shape.has("canards"):
		_build_canards(seg)
	_build_tail_jet(seg)
	_build_cockpit_p(seg)
	_build_retract_gear_p(seg)
	_build_mono_details_p(seg)
	_build_guns_p(seg)
	_build_insignia_p(seg)
	if _shape.has("swing"):
		_adopt_into_swing("Insignia")


func _flame_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(c.r, c.g, c.b, 0.55)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 3.0
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# ---------------------------------------------------------------- fuselage

## [half width, top y, bottom y, centre y, superellipse power] at z.
func _fus(z: float) -> Array:
	if _shape.get("kind", "") != "jet":
		return super._fus(z)
	var f: Dictionary = _shape.fuselage
	var nz: float = f.nose_z
	var tz: float = f.tail_z
	var hw: float = f.width * 0.5
	var hh: float = f.height * 0.5
	var nl: float = f.get("nose_len", 2.5)
	var cz: float = _shape.cockpit_z
	var u := clampf((z - nz) / nl, 0.0, 1.0)
	var k: float
	if f.get("intake", "") == "nose":
		var ir: float = f.intake_r / hw
		k = lerpf(ir, 1.0, smoothstep(0.0, 1.0, u))
	else:
		k = maxf(pow(u, 0.55), 0.02)
	# Behind the nose the body keeps growing gently to full size at the cockpit.
	var grow := lerpf(0.82, 1.0, smoothstep(nz + nl, cz + 0.5, z))
	var w := hw * k * grow
	var top := hh * k * grow
	var bot := -hh * k * grow
	var mid := 0.0
	var pw := 2.2
	# Radar nose droops slightly (Su-27).
	mid -= f.get("droop", 0.0) * (1.0 - smoothstep(nz, cz, z))
	# Flat centre body between the engines (F-14 "pancake", Su-27).
	if f.has("pancake"):
		var e := smoothstep(cz + 0.6, cz + 3.0, z) * (1.0 - smoothstep(tz - 3.5, tz - 1.2, z))
		w = lerpf(w, f.pancake * 0.5, e)
		top = lerpf(top, hh * 0.6, e)
		bot = lerpf(bot, -hh * 0.35, e)
		pw = lerpf(pw, 4.0, e)
	elif f.get("blend", false):
		var e := smoothstep(cz + 0.5, cz + 2.5, z) * (1.0 - smoothstep(tz - 3.0, tz - 1.0, z))
		w = lerpf(w, hw * 1.35, e)
		pw = lerpf(pw, 2.8, e)
	# Rear: taper to the nozzle(s) and up/down to the tail line.
	var nzl: Dictionary = _shape.nozzles
	var nzr: float = nzl.r
	var xs: Array = nzl.x
	var outer := 0.0
	for x in xs:
		outer = maxf(outer, absf(float(x)))
	var r0 := tz - 3.2
	if z > r0:
		var v := clampf((z - r0) / (tz - r0), 0.0, 1.0)
		var ty: float = f.get("tail_y", 0.0)
		var end_w := outer + nzr * 0.9 if not f.has("pancake") else 0.6
		var end_h := nzr * 0.95 if not f.has("pancake") else 0.25
		w = lerpf(w, end_w, smoothstep(0.0, 1.0, v))
		top = lerpf(top, ty + end_h, v)
		bot = lerpf(bot, ty - end_h, v)
	if z < nz:
		w = 0.0
	return [maxf(w, 0.02), top + mid, bot + mid, (top + bot) * 0.5 + mid, pw]


func _build_fuselage_jet(seg: int) -> void:
	var f: Dictionary = _shape.fuselage
	var n := maxi(seg / 2, 12)
	var r := maxi(seg / 6, 3)
	var nz: float = f.nose_z
	var nl: float = f.get("nose_len", 2.5)
	var radome := nz + nl * 0.8
	if f.get("intake", "") == "nose":
		_fus_loft("Body", nz, f.tail_z, r * 10, n, "primary")
		# Intake lip, dark duct and the movable shock cone.
		var ir: float = f.intake_r
		var lip := TorusMesh.new()
		lip.inner_radius = ir * 0.88
		lip.outer_radius = ir * 1.02
		lip.rings = n
		lip.ring_segments = 6
		var li := _add("IntakeLip", lip, null, "metal")
		li.position = Vector3(0, 0, nz)
		li.rotation_degrees = Vector3(90, 0, 0)
		var duct := CylinderMesh.new()
		duct.top_radius = ir * 0.9
		duct.bottom_radius = ir * 0.9
		duct.height = 0.05
		duct.radial_segments = n
		var di := _add("IntakeDuct", duct, null, "dark")
		di.position = Vector3(0, 0, nz + 0.25)
		di.rotation_degrees = Vector3(90, 0, 0)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = ir * 0.62
		cone.height = 0.9
		cone.radial_segments = n
		var ci := _add("ShockCone", cone, null, "dark")
		ci.position = Vector3(0, 0, nz - 0.2)
		ci.rotation_degrees = Vector3(-90, 0, 0)
	else:
		_fus_loft("Radome", nz, radome, r * 3, n, "trim")
		_fus_loft("Body", radome, f.tail_z, r * 10, n, "primary")
		# Pitot probe on the nose.
		_add("Pitot", MB.tube(PackedVector3Array([Vector3(0, float(_fus(nz)[3]), nz + 0.05), Vector3(0, float(_fus(nz)[3]), nz - 0.9)]), 0.025, 5).commit(true), null, "metal")


func _build_intakes(seg: int) -> void:
	var f: Dictionary = _shape.fuselage
	var kind: String = f.get("intake", "")
	var nn := maxi(seg / 3, 8)
	var rings := maxi(seg / 5, 4)
	if kind == "side":
		var z0: float = f.intake_z0
		var z1: float = f.intake_z1
		var iw: float = f.intake_w
		var ih: float = f.intake_h
		for side in [-1.0, 1.0]:
			var mb := MB.new()
			var ids := []
			for k in rings + 1:
				var u := float(k) / rings
				var z := lerpf(z0, z1, u)
				var fs := _fus(z)
				var cy: float = float(fs[3]) - 0.05
				var w := iw * 0.5 * (1.0 - smoothstep(0.7, 1.0, u) * 0.85)
				var h := ih * 0.5 * lerpf(1.0, 0.6, u)
				var cx: float = side * (float(fs[0]) + w - 0.08)
				var ring := MB.section(z, w, cy + h, cy - h, cy, nn, 5.0)
				for i in ring.size():
					ring[i].x += cx
				ids.append(mb.add_ring(ring))
			for k in rings:
				mb.bridge(ids[k], ids[k + 1], nn)
			_add("Intake", mb.commit(false), null, "primary")
			var fs0 := _fus(z0)
			var mouth := BoxMesh.new()
			mouth.size = Vector3(iw * 0.82, ih * 0.86, 0.02)
			var mi := _add("IntakeMouth", mouth, null, "dark")
			mi.position = Vector3(side * (float(fs0[0]) + iw * 0.5 - 0.08), float(fs0[3]) - 0.05, z0 + 0.01)
			# Boundary-layer splitter plate.
			var sp := BoxMesh.new()
			sp.size = Vector3(0.03, ih * 1.05, 0.9)
			var si := _add("Splitter", sp, null, "metal")
			si.position = Vector3(side * (float(fs0[0]) + 0.02), float(fs0[3]) - 0.05, z0 + 0.35)
	elif kind == "chin":
		var z0: float = f.intake_z0
		var z1: float = f.get("intake_z1", z0 + 4.5)
		var iw: float = f.intake_w
		var ih: float = f.intake_h
		var mb := MB.new()
		var ids := []
		for k in rings + 1:
			var u := float(k) / rings
			var z := lerpf(z0, z1, u)
			var fs := _fus(z)
			var h := ih * lerpf(1.0, 0.35, smoothstep(0.5, 1.0, u))
			var top: float = float(fs[2]) + 0.25
			ids.append(mb.add_ring(MB.section(z, iw * 0.5, top, top - h - 0.25, top - (h + 0.25) * 0.5, nn, 2.8)))
		for k in rings:
			mb.bridge(ids[k], ids[k + 1], nn)
		_add("Intake", mb.commit(false), null, "primary")
		var b0: float = float(_fus(z0)[2]) + 0.25
		var mouth := CylinderMesh.new()
		mouth.top_radius = iw * 0.44
		mouth.bottom_radius = iw * 0.44
		mouth.height = 0.02
		mouth.radial_segments = nn
		var mi := _add("IntakeMouth", mouth, null, "dark")
		mi.position = Vector3(0, b0 - (ih + 0.25) * 0.5, z0 - 0.005)
		mi.rotation_degrees = Vector3(90, 0, 0)
		mi.scale = Vector3(1.0, 1.0, (ih + 0.2) / iw)
	if _shape.has("nacelles"):
		var nc: Dictionary = _shape.nacelles
		var x: float = nc.x
		var y: float = nc.y
		var r: float = nc.r
		var z0: float = nc.z0
		var z1: float = nc.z1
		var ih: float = nc.intake_h
		for side in [-1.0, 1.0]:
			var mb := MB.new()
			var ids := []
			var steps := rings * 3
			for k in steps + 1:
				var u := float(k) / steps
				var z := lerpf(z0, z1, u)
				# Box intake at the front turning into a round engine nacelle.
				var boxy := 1.0 - smoothstep(0.0, 0.35, u)
				var hh := lerpf(r, ih * 0.5, boxy)
				var hw := r * lerpf(1.0, 0.85, boxy)
				var rr := lerpf(hw, float(_shape.nozzles.r) * 1.1, smoothstep(0.85, 1.0, u))
				var ring := MB.section(z, rr if u > 0.85 else hw, y + (rr if u > 0.85 else hh), y - (rr if u > 0.85 else hh), y, nn, lerpf(2.0, 5.0, boxy))
				for i in ring.size():
					ring[i].x += side * x
				ids.append(mb.add_ring(ring))
			for k in steps:
				mb.bridge(ids[k], ids[k + 1], nn)
			_add("Nacelle", mb.commit(false), null, "primary")
			var mouth := BoxMesh.new()
			mouth.size = Vector3(r * 1.5, ih * 0.88, 0.02)
			var mi := _add("IntakeMouth", mouth, null, "dark")
			mi.position = Vector3(side * x, y, z0 + 0.005)
			# Ramp: angled plate at the top of the intake.
			var ramp := BoxMesh.new()
			ramp.size = Vector3(r * 1.6, 0.04, 1.2)
			var ri := _add("IntakeRamp", ramp, null, "secondary")
			ri.position = Vector3(side * x, y + ih * 0.5 - 0.02, z0 + 0.6)
			ri.rotation_degrees = Vector3(-8, 0, 0)


func _build_nozzles(seg: int) -> void:
	var nz: Dictionary = _shape.nozzles
	var r: float = nz.r
	var y: float = nz.y
	var z: float = nz.get("z", _shape.fuselage.tail_z)
	var n := maxi(seg / 2, 12)
	var tvc: bool = nz.get("tvc", false)
	for x in nz.x:
		var px := float(x)
		# Thrust-vectoring nozzles sit on a pivot that tilts with the elevator.
		var par: Node3D = null
		var base := Vector3(px, y, z)
		if tvc:
			par = _node("TvcNozzle", base)
			_tvc.append(par)
			base = Vector3.ZERO
		var can := CylinderMesh.new()
		can.top_radius = r
		can.bottom_radius = r * 0.88
		can.height = 0.8
		can.radial_segments = n
		can.cap_top = false
		can.cap_bottom = false
		var ci := _add("Nozzle", can, par, "nozzle")
		ci.position = base + Vector3(0, 0, 0.2)
		ci.rotation_degrees = Vector3(90, 0, 0)
		var inner := CylinderMesh.new()
		inner.top_radius = r * 0.85
		inner.bottom_radius = r * 0.85
		inner.height = 0.02
		inner.radial_segments = n
		var ii := _add("NozzleInner", inner, par, "dark")
		ii.position = base + Vector3(0, 0, 0.1)
		ii.rotation_degrees = Vector3(90, 0, 0)
		# Afterburner flame: outer orange plume and a blue core, scaled by reheat.
		var flame := _node("Afterburner", base + Vector3(0, 0, 0.6))
		if par:
			remove_child(flame)
			par.add_child(flame)
		var plume := CylinderMesh.new()
		plume.top_radius = r * 0.8
		plume.bottom_radius = r * 0.15
		plume.height = r * 7.0
		plume.radial_segments = n
		var pi := _add("Plume", plume, flame, "flame")
		pi.position = Vector3(0, 0, r * 3.5)
		pi.rotation_degrees = Vector3(90, 0, 0)
		var core := CylinderMesh.new()
		core.top_radius = r * 0.6
		core.bottom_radius = 0.0
		core.height = r * 2.6
		core.radial_segments = n
		var co := _add("Core", core, flame, "flame_core")
		co.position = Vector3(0, 0, r * 1.3)
		co.rotation_degrees = Vector3(90, 0, 0)
		flame.visible = false
		_flames.append(flame)


# ---------------------------------------------------------------- wings

func _wing_root_x(w: Dictionary) -> float:
	if _shape.get("kind", "") == "jet" and _shape.has("swing"):
		return float(_shape.swing.pivot_x)
	return super._wing_root_x(w)


## Variable sweep: move the outer wing panels onto pivots and add the fixed glove.
func _make_swing(seg: int) -> void:
	var sw: Dictionary = _shape.swing
	var w0: Dictionary = _shape.wings[0]
	var y := Derive.wing_y(w0, float(sw.pivot_x))
	for side in [-1.0, 1.0]:
		var pv := _node("WingPivot" + ("L" if side < 0.0 else "R"), Vector3(side * float(sw.pivot_x), y, float(sw.pivot_z)))
		_swing_pivots.append(pv)
	_adopt_into_swing("Wing")
	_adopt_into_swing("Flap")
	_adopt_into_swing("Aileron")
	# Glove: fixed inboard wing from the fuselage side to the pivot.
	var gl: Dictionary = _shape.glove
	var nprof := maxi(seg / 5, 5)
	for side in [-1.0, 1.0]:
		var xr: float = float(_fus(-2.0)[0]) * 0.8
		var px: float = sw.pivot_x + 0.5
		var secs := [
			[Vector3(side * xr, y, gl.z0), float(gl.z1) - float(gl.z0), 0.05],
			[Vector3(side * px, y, float(sw.pivot_z) - 0.9), 2.6, 0.06],
		]
		_add("Glove", _airfoil_mesh(secs, 0.0, 1.0, 0.0, nprof, Vector3.UP).commit(true), null, "secondary")


## Move the children whose name starts with prefix (and ends in L/R, or sits
## left/right of the pivots) under the matching swing pivot.
func _adopt_into_swing(prefix: String) -> void:
	if _swing_pivots.is_empty():
		return
	var px: float = absf(_swing_pivots[1].position.x)
	for c in get_children():
		if not (c is Node3D) or c in _swing_pivots or not String(c.name).begins_with(prefix):
			continue
		var n3 := c as Node3D
		var side := 0
		var nm := String(c.name)
		if prefix == "Insignia":
			if absf(n3.position.x) <= px:
				continue
			side = -1 if n3.position.x < 0.0 else 1
		elif nm.ends_with("L"):
			side = -1
		elif nm.ends_with("R"):
			side = 1
		else:
			# Plain meshes: decide by where their vertices are.
			var mi := c as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			side = -1 if mi.mesh.get_aabb().get_center().x < 0.0 else 1
		var pv: Node3D = _swing_pivots[0 if side < 0 else 1]
		remove_child(n3)
		n3.position -= pv.position
		pv.add_child(n3)


## Leading-edge extensions (strakes) blending the wing into the forward body.
func _build_lex(seg: int) -> void:
	var lx: Dictionary = _shape.lex
	var w0: Dictionary = _shape.wings[0]
	var nprof := maxi(seg / 5, 5)
	var z0: float = lx.z0
	var z1: float = lx.z1
	for side in [-1.0, 1.0]:
		var xr: float = float(_fus(lerpf(z0, z1, 0.5))[0]) * 0.85
		var y := Derive.wing_y(w0, xr)
		var xo: float = xr + float(lx.w)
		var secs := [
			[Vector3(side * xr, y, z0), z1 - z0 + 1.0, 0.03],
			[Vector3(side * xo, y, z1 - 0.4), 1.4, 0.04],
		]
		_add("Lex", _airfoil_mesh(secs, 0.0, 1.0, 0.0, nprof, Vector3.UP).commit(true), null, "primary")


## All-moving foreplanes (canards) ahead of the wing, hinged near mid-chord.
func _build_canards(seg: int) -> void:
	var cd: Dictionary = _shape.canards
	var nprof := maxi(seg / 6, 4)
	var steps := maxi(seg / 12, 2)
	var cz: float = cd.z
	var root_x: float = cd.get("root_x", float(_fus(cz + 0.5)[0]) * 0.85)
	var half: float = cd.span * 0.5
	var sweep := tan(deg_to_rad(cd.sweep))
	var dih := tan(deg_to_rad(cd.get("dihedral", 0.0)))
	for side in [-1.0, 1.0]:
		var tag := "L" if side < 0.0 else "R"
		var secs := []
		for k in steps + 1:
			var u := float(k) / steps
			var x := lerpf(root_x, half, u)
			var dx := x - root_x
			var c: float = lerpf(cd.chord, cd.tip_chord, u)
			secs.append([Vector3(side * x, float(cd.y) + dx * dih, cz + dx * sweep), c, 0.04])
		_hinged("Canard" + tag, secs, 0.0, 0.0, nprof, Vector3.UP, "primary", Vector3.RIGHT)


# ---------------------------------------------------------------- tail

func _build_tail_jet(seg: int) -> void:
	var t: Dictionary = _shape.tail
	var nprof := maxi(seg / 6, 4)
	var steps := maxi(seg / 10, 2)
	# All-moving tailplanes, hinged near the leading edge.
	var tz: float = t.z
	var root_x: float = t.get("root_x", float(_fus(tz + 0.6)[0]) * 0.8)
	var half: float = t.span * 0.5
	var sweep := tan(deg_to_rad(t.sweep))
	var dih := tan(deg_to_rad(t.get("dihedral", 0.0)))
	# Tailless deltas (span 0) pitch with elevons on the wing instead.
	for side in ([] if half <= 0.0 else [-1.0, 1.0]):
		var tag := "L" if side < 0.0 else "R"
		var secs := []
		for k in steps + 1:
			var u := float(k) / steps
			var x := lerpf(root_x, half, u)
			var dx := x - root_x
			var c: float = lerpf(t.chord, t.tip_chord, u)
			secs.append([Vector3(side * x, float(t.y) + dx * dih, tz + dx * sweep), c, 0.045])
		_hinged("Elevator" + tag, secs, 0.0, 0.0, nprof, Vector3.UP, "primary", Vector3.RIGHT)
	# Fin(s) with rudder.
	var xs := [0.0]
	if t.has("twin_x"):
		xs = [-float(t.twin_x), float(t.twin_x)]
	var fsweep := tan(deg_to_rad(t.fin_sweep))
	var rf: float = t.get("rudder_frac", 0.72)
	for i in xs.size():
		var x0: float = xs[i]
		var cant := deg_to_rad(t.get("cant", 0.0)) * signf(x0)
		var fz: float = t.fin_z
		var base_y: float
		if absf(x0) < 0.01:
			base_y = float(_fus(fz + 1.0)[1]) - 0.05
		elif _shape.has("nacelles"):
			base_y = float(_shape.nacelles.y) + float(_shape.nacelles.r) * 0.8
		else:
			base_y = float(_fus(fz + 1.0)[1]) - 0.05
		var fh: float = t.fin_h
		var secs := []
		for k in steps + 1:
			var u := float(k) / steps
			var h := fh * u
			var c: float = lerpf(t.fin_chord, t.fin_tip_chord, u)
			secs.append([Vector3(x0 + sin(cant) * h, base_y + h * cos(cant), fz + h * fsweep), c, 0.05])
		var axis := Vector3(cos(cant), -sin(cant), 0.0)
		_add("Fin", _airfoil_mesh(secs, 0.0, rf, 0.0, nprof, axis).commit(true), null, "primary")
		var rname := "Rudder" if i == 0 else "Rudder2"
		_hinged(rname, secs, rf, 0.0, nprof, axis, "primary", Vector3.UP)


# ---------------------------------------------------------------- gear

func _build_retract_gear_p(seg: int) -> void:
	if _shape.get("kind", "") != "jet":
		super._build_retract_gear_p(seg)
		return
	var wheels: Array = spec.wheels
	var w0: Dictionary = _shape.wings[0]
	var fr := maxi(seg / 6, 6)
	var fold: String = _shape.gear.get("fold", "inward")
	for i in wheels.size():
		var w: Dictionary = wheels[i]
		var p: Vector3 = w.pos
		var radius: float = w.radius
		var is_nose: bool = w.name == "Nose"
		var fs := _fus(p.z)
		var top_y: float
		if is_nose or absf(p.x) < float(fs[0]) + 0.35:
			top_y = float(fs[2]) + 0.1
		elif _shape.has("nacelles") and absf(absf(p.x) - float(_shape.nacelles.x)) < float(_shape.nacelles.r) + 0.4:
			top_y = float(_shape.nacelles.y) - float(_shape.nacelles.r) * 0.6
		else:
			top_y = Derive.wing_y(w0, absf(p.x)) - 0.08
		var length := top_y - p.y
		var pivot := _node(String(w.name) + "Gear", Vector3(p.x, top_y, p.z))
		var axis := Vector3.RIGHT
		var ang := -PI / 2.0
		if not is_nose and fold != "back":
			axis = Vector3.BACK
			var inward := PI / 2.0 if p.x < 0.0 else -PI / 2.0
			ang = inward if fold == "inward" else -inward
		var leg_r := 0.06 if is_nose else 0.09
		_add("Oleo", MB.tube(PackedVector3Array([Vector3(0, 0.05, 0), Vector3(0, -length * 0.55, 0)]), leg_r, fr).commit(true), pivot, "metal")
		var door := BoxMesh.new()
		door.size = Vector3(0.025, length * 0.75, radius * 1.6)
		var d := _add("Door", door, pivot, "secondary")
		d.position = Vector3(0.18 * (1.0 if p.x <= 0.0 else -1.0), -length * 0.38, 0)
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
		ty.scale = Vector3(1.0, 1.4, 1.0)
		var hub := CylinderMesh.new()
		hub.top_radius = radius * 0.58
		hub.bottom_radius = radius * 0.58
		hub.height = radius * 0.5
		hub.radial_segments = maxi(seg / 2, 8)
		var hb := _add("Hub", hub, wheel, "metal")
		hb.rotation_degrees = Vector3(0, 0, 90)
		_gear.append({"pivot": pivot, "slider": slider, "wheel": wheel, "axis": axis, "angle": ang, "nose": is_nose})


# ---------------------------------------------------------------- animation

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if _shape.get("kind", "") != "jet":
		return
	var ab := 0.0
	var mach := 0.0
	var gear_down := 1.0
	var canopy := 0.0
	if plane:
		ab = plane.afterburner
		mach = plane.mach
		gear_down = plane.gear
		canopy = plane.canopy
	# Afterburner flame flickers and grows with reheat.
	for f in _flames:
		f.visible = ab > 0.02
		if f.visible:
			var flick := 1.0 + 0.08 * sin(_time * 53.0) + 0.05 * sin(_time * 31.0 + 1.3)
			f.scale = Vector3(1.0, 1.0, maxf(ab, 0.05) * flick)
	var si: Vector3 = plane.surface_inputs() if plane else Vector3.ZERO
	# Canards: leading edge up to pitch up (opposite of a tailplane).
	if _surfaces.has("CanardL"):
		_set_surface("CanardL", si.y * deg_to_rad(20.0))
		_set_surface("CanardR", si.y * deg_to_rad(20.0))
	# Tailless deltas: ailerons work as elevons (roll plus pitch).
	if float(_shape.tail.span) <= 0.0:
		var a_max := deg_to_rad(18.0)
		var e_max := deg_to_rad(15.0)
		_set_surface("AileronL", si.x * a_max - si.y * e_max)
		_set_surface("AileronR", -si.x * a_max - si.y * e_max)
	# Thrust-vectoring nozzles tilt with the pitch command.
	for n in _tvc:
		n.basis = Basis(Vector3.RIGHT, si.y * deg_to_rad(20.0))
	# Second rudder of twin-fin jets.
	if _surfaces.has("Rudder2") and plane:
		_set_surface("Rudder2", plane.surface_inputs().z * deg_to_rad(25.0))
	# Swing wings: spread for take-off and landing, sweep back with Mach.
	if not _swing_pivots.is_empty():
		var sw: Dictionary = _shape.swing
		var want: float = lerpf(sw.min, sw.max, smoothstep(0.45, 0.95, mach))
		if gear_down > 0.5:
			want = sw.min
		_swing_sweep = move_toward(_swing_sweep, want - float(sw.min), delta * 7.0)
		var a := deg_to_rad(_swing_sweep)
		_swing_pivots[0].basis = Basis(Vector3.UP, a)
		_swing_pivots[1].basis = Basis(Vector3.UP, -a)
	# Jet canopies hinge up at the back instead of sliding.
	if _canopy_slide:
		var c: Dictionary = _shape.canopy
		var e := smoothstep(0.0, 1.0, canopy)
		var p := Vector3(0, float(_fus(c.z1)[1]), c.z1)
		var b := Basis(Vector3.RIGHT, deg_to_rad(40.0) * e)
		_canopy_slide.basis = b
		_canopy_slide.position = p - b * p
