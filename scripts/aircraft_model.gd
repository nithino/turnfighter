extends Node3D
## Detailed placeholder aircraft ("Kestrel T-1"), built in code until the Blender
## models arrive. It has the same moving parts a final model needs:
## shaped fuselage, airfoil wings with flaps and ailerons, tail with elevators
## and rudder, sliding bubble canopy, pilot, retracting tricycle gear with
## suspension and spinning wheels, propeller with blur disc, and nav lights.
##
## Paint: three channels (primary = body, secondary = wings/tail, trim = bands,
## spinner, tips). set_paint() keeps working when a .glb replaces this, as long
## as the .glb uses materials named primary/secondary/trim.
##
## Animation: if `plane` (aircraft.gd) is set, every frame it reads controls,
## flaps, gear, canopy, rpm and wheel compression from it.

const MB := preload("res://scripts/mesh_builder.gd")
const StaticMerge := preload("res://scripts/static_merge.gd")

@export var primary := Color(0.85, 0.12, 0.1)
@export var secondary := Color(0.93, 0.93, 0.9)
@export var trim := Color(0.1, 0.2, 0.55)
@export var segments := 40   ## radial resolution; drives the triangle count

var plane  ## aircraft.gd, optional
var idle_gear := 1.0         ## gear position used when there is no flight model (traffic)

var _mats := {}
var _prop: Node3D
var _prop_blades: Node3D
var _prop_disc: MeshInstance3D
var _surfaces := {}          ## name -> [pivot Node3D, axis Vector3]
var _canopy_slide: Node3D
var _pilot: Node3D
var _hook: Node3D
var _gear := []              ## per wheel: {pivot, slider, wheel, axis, travel}
var _beacon: MeshInstance3D
var _strobes: Array[MeshInstance3D] = []
var _time := 0.0

# Shape constants (metres). Model faces -Z.
const WING_ROOT_X := 0.45
const WING_TIP_X := 5.6
const WING_Y := -0.38
const DIHEDRAL := 5.0
const HINGE := 0.74          ## wing control-surface hinge, fraction of chord

## Fuselage stations: z, half width, top y, bottom y, widest-line y
const FUS := [
	[-4.66, 0.40, 0.40, -0.44, -0.02],
	[-4.45, 0.55, 0.55, -0.60, -0.02],
	[-3.9, 0.64, 0.65, -0.72, -0.02],
	[-2.8, 0.69, 0.71, -0.79, -0.02],
	[-1.4, 0.71, 0.73, -0.84, 0.0],
	[-0.4, 0.71, 0.66, -0.84, 0.0],
	[0.2, 0.70, 0.57, -0.82, 0.0],
	[1.2, 0.66, 0.57, -0.76, 0.02],
	[1.95, 0.60, 0.76, -0.68, 0.05],
	[2.7, 0.50, 0.74, -0.55, 0.08],
	[3.6, 0.37, 0.64, -0.36, 0.14],
	[4.5, 0.22, 0.54, -0.12, 0.22],
	[5.2, 0.10, 0.46, 0.10, 0.30],
	[5.48, 0.02, 0.40, 0.26, 0.34],
]


func _ready() -> void:
	rebuild()


func _make_mats() -> void:
	_mats = {
		"primary": _mat(primary, 0.32, 0.25, true),
		"secondary": _mat(secondary, 0.38, 0.15, true),
		"trim": _mat(trim, 0.32, 0.25, true),
		"glass": _glass(),
		"tyre": _mat(Color(0.06, 0.06, 0.06), 0.85, 0.0),
		"metal": _mat(Color(0.55, 0.56, 0.58), 0.35, 0.85),
		"chrome": _mat(Color(0.85, 0.86, 0.9), 0.12, 1.0),
		"dark": _mat(Color(0.12, 0.12, 0.13), 0.7, 0.1),
		"interior": _mat(Color(0.18, 0.2, 0.2), 0.8, 0.0),
		"exhaust": _mat(Color(0.25, 0.18, 0.14), 0.6, 0.7),
		"prop": _mat(Color(0.08, 0.08, 0.08), 0.6, 0.1),
		"prop_tip": _mat(Color(0.95, 0.8, 0.1), 0.5, 0.0),
		"suit": _mat(Color(0.33, 0.37, 0.25), 0.9, 0.0),
		"helmet": _mat(Color(0.92, 0.92, 0.9), 0.3, 0.0),
		"visor": _mat(Color(0.05, 0.05, 0.08), 0.05, 0.6),
		"strap": _mat(Color(0.6, 0.5, 0.3), 0.9, 0.0),
		"skin": _mat(Color(0.8, 0.6, 0.48), 0.7, 0.0),
		"light_red": _emissive(Color(1.0, 0.1, 0.1)),
		"light_green": _emissive(Color(0.1, 1.0, 0.2)),
		"light_white": _emissive(Color(1.0, 1.0, 0.95)),
		"blur": _blur(),
	}


func _mat(c: Color, rough: float, metal: float, clearcoat := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if clearcoat:
		m.clearcoat_enabled = true
		m.clearcoat = 0.6
		m.clearcoat_roughness = 0.2
	return m


func _glass() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.7, 0.8, 0.22)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.03
	m.metallic = 0.4
	m.metallic_specular = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _emissive(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 3.0
	return m


func _blur() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 0.5, 0.5, 0.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func set_paint(p: Color, s: Color, t: Color) -> void:
	primary = p
	secondary = s
	trim = t
	if _mats.has("primary"):
		_mats["primary"].albedo_color = p
		_mats["secondary"].albedo_color = s
		_mats["trim"].albedo_color = t


func set_pilot_visible(v: bool) -> void:
	if _pilot:
		_pilot.visible = v


# ---------------------------------------------------------------- build

func rebuild() -> void:
	for c in get_children():
		c.free()
	_surfaces.clear()
	_gear.clear()
	_strobes.clear()
	_make_mats()
	var seg := maxi(segments, 8)
	_build_fuselage(seg)
	_build_wings(seg)
	_build_tail(seg)
	_build_canopy_and_cockpit(seg)
	_build_propeller(seg)
	_build_gear(seg)
	_build_details(seg)
	_build_hook(seg)
	# Everything that never moves (body, wings, tail, exhausts...) becomes a few
	# meshes, one per material. Moving parts stay separate nodes.
	var keep: Array = [_canopy_slide, _pilot, _prop, _beacon, _hook]
	keep.append_array(_strobes)
	for k in _surfaces:
		keep.append(_surfaces[k][0])
	for g in _gear:
		keep.append(g.pivot)
	StaticMerge.merge(self, keep, true, false)
	# Inside each moving part, merge what moves together.
	for part in [_canopy_slide, _pilot, _prop_blades, _hook]:
		if part:
			StaticMerge.merge(part, [], true, false)
	for g in _gear:
		StaticMerge.merge(g.wheel, [], true, false)
		StaticMerge.merge(g.slider, [g.wheel], true, false)
		StaticMerge.merge(g.pivot, [g.slider], true, false)


func _add(n: String, mesh: Mesh, parent: Node3D = null, mat_key := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	if mat_key != "":
		mi.material_override = _mats[mat_key]
	(parent if parent else self).add_child(mi)
	return mi


func _node(n: String, pos: Vector3, parent: Node3D = null) -> Node3D:
	var nd := Node3D.new()
	nd.name = n
	nd.position = pos
	(parent if parent else self).add_child(nd)
	return nd


# ---- fuselage

func _fus_at(z: float) -> Array:
	# Catmull-Rom between stations for a smooth body.
	var n := FUS.size()
	var i := 0
	while i < n - 2 and z > FUS[i + 1][0]:
		i += 1
	var p0: Array = FUS[maxi(i - 1, 0)]
	var p1: Array = FUS[i]
	var p2: Array = FUS[i + 1]
	var p3: Array = FUS[mini(i + 2, n - 1)]
	var t := clampf((z - p1[0]) / (p2[0] - p1[0]), 0.0, 1.0)
	var out := [z]
	for k in range(1, 5):
		var a: float = p0[k]
		var b: float = p1[k]
		var c: float = p2[k]
		var d: float = p3[k]
		out.append(0.5 * ((2.0 * b) + (-a + c) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (-a + 3.0 * b - 3.0 * c + d) * t * t * t))
	return out


func _fus_section(z: float, seg: int) -> PackedVector3Array:
	var s := _fus_at(z)
	return MB.section(z, s[1], s[2], s[3], s[4], seg)


func _fus_zone(n: String, z0: float, z1: float, rings: int, seg: int, mat_key: String, cap0 := false, cap1 := false) -> void:
	var mb := MB.new()
	var ids := []
	for k in rings + 1:
		var z := lerpf(z0, z1, float(k) / rings)
		ids.append(mb.add_ring(_fus_section(z, seg)))
	for k in rings:
		mb.bridge(ids[k], ids[k + 1], seg)
	if cap0:
		var s := _fus_at(z0)
		mb.cap(ids[0], seg, Vector3(0, s[4], z0), true)
	if cap1:
		var s := _fus_at(z1)
		mb.cap(ids[rings], seg, Vector3(0, s[4], z1), false)
	_add(n, mb.commit(false), null, mat_key)


func _build_fuselage(seg: int) -> void:
	var r := maxi(seg / 4, 3)
	_fus_zone("CowlLip", -4.66, -4.4, 2, seg, "trim", true)
	_fus_zone("Cowling", -4.4, -2.6, r, seg, "primary")
	_fus_zone("Body", -2.6, 2.9, r * 3, seg, "primary")
	_fus_zone("TailBand", 2.9, 3.3, 2, seg, "trim")
	_fus_zone("TailCone", 3.3, 5.48, r * 2, seg, "primary", false, true)
	# Belly radiator scoop (closed loft under the fuselage).
	var mb := MB.new()
	var ids := []
	var n := maxi(seg / 2, 8)
	var zs := [-0.6, -0.2, 0.6, 1.6, 2.4]
	var ws := [0.0, 0.28, 0.34, 0.3, 0.0]
	var hs := [0.0, 0.2, 0.26, 0.22, 0.0]
	for k in zs.size():
		var z: float = zs[k]
		var base: float = _fus_at(z)[3] + 0.06
		var w: float = maxf(ws[k], 0.02)
		var h: float = maxf(hs[k], 0.02)
		ids.append(mb.add_ring(MB.section(z, w, base, base - h, base - h * 0.4, n)))
	for k in zs.size() - 1:
		mb.bridge(ids[k], ids[k + 1], n)
	mb.cap(ids[0], n, Vector3(0, _fus_at(-0.6)[3], -0.6), true)
	mb.cap(ids[zs.size() - 1], n, Vector3(0, _fus_at(2.4)[3], 2.4), false)
	_add("BellyScoop", mb.commit(true), null, "primary")
	# Dark radiator intake mouth
	var mouth := CylinderMesh.new()
	mouth.top_radius = 0.24
	mouth.bottom_radius = 0.24
	mouth.height = 0.02
	mouth.radial_segments = n
	var mi := _add("ScoopIntake", mouth, null, "dark")
	mi.position = Vector3(0, _fus_at(-0.2)[3] - 0.08, -0.21)
	mi.rotation_degrees = Vector3(90, 0, 0)
	mi.scale = Vector3(1.0, 1.0, 0.65)


# ---- airfoil surfaces

## One airfoil loft. sections: Array of [le: Vector3, chord: float, thickness: float].
## Chord runs along +Z, thickness along `thick_axis`.
func _airfoil_mesh(sections: Array, c0: float, c1: float, camber: float, n: int, thick_axis: Vector3, offset := Vector3.ZERO) -> RefCounted:
	var mb := MB.new()
	var ids := []
	var count := 0
	var centres := []
	for s in sections:
		var le: Vector3 = s[0]
		var chord: float = s[1]
		var t: float = s[2]
		var prof := MB.airfoil_ring(c0, c1, t, camber, n)
		count = prof.size()
		var ring := PackedVector3Array()
		var centre := Vector3.ZERO
		for p in prof:
			var v := le + Vector3(0, 0, p.x * chord) + thick_axis * (p.y * chord) - offset
			ring.append(v)
			centre += v
		centres.append(centre / prof.size())
		ids.append(mb.add_ring(ring))
	for k in ids.size() - 1:
		mb.bridge(ids[k], ids[k + 1], count)
	mb.cap(ids[0], count, centres[0], true)
	mb.cap(ids[ids.size() - 1], count, centres[centres.size() - 1], false)
	return mb


## Point on the camber line (hinge line) of a section at chord fraction c.
func _hinge_point(sec: Array, c: float, camber: float, thick_axis: Vector3) -> Vector3:
	var le: Vector3 = sec[0]
	var chord: float = sec[1]
	var t: float = sec[2]
	var a := MB.airfoil(c, t, camber)
	return le + Vector3(0, 0, c * chord) + thick_axis * ((a.x + a.y) * 0.5 * chord)


func _hinged(n: String, sections: Array, c0: float, camber: float, nprof: int, thick_axis: Vector3, mat_key: String, axis_hint: Vector3) -> void:
	var h0 := _hinge_point(sections[0], c0, camber, thick_axis)
	var h1 := _hinge_point(sections[sections.size() - 1], c0, camber, thick_axis)
	var axis := (h1 - h0).normalized()
	if axis.dot(axis_hint) < 0.0:
		axis = -axis
	var pivot := _node(n, h0)
	var mb = _airfoil_mesh(sections, c0, 1.0, camber, nprof, thick_axis, h0)
	_add(n + "Mesh", mb.commit(true), pivot, mat_key)
	_surfaces[n] = [pivot, axis]


func _wing_section(s: float, side: float) -> Array:
	var x := lerpf(WING_ROOT_X, WING_TIP_X, s)
	var le_z := lerpf(-0.78, -0.22, s)
	var chord := lerpf(2.5, 1.15, s)
	var t := lerpf(0.15, 0.1, s)
	var y := WING_Y + (x - WING_ROOT_X) * tan(deg_to_rad(DIHEDRAL))
	return [Vector3(x * side, y, le_z), chord, t]


func _wing_span(a: float, b: float, side: float, steps: int) -> Array:
	var out := []
	for k in steps + 1:
		out.append(_wing_section(lerpf(a, b, float(k) / steps), side))
	return out


func _build_wings(seg: int) -> void:
	var nprof := maxi(seg / 4, 5)
	var span_steps := maxi(seg / 8, 2)
	var camber := 0.02
	for side in [-1.0, 1.0]:
		var tag := "L" if side < 0.0 else "R"
		# Main wing box (front 74% of the chord), full span.
		var mb = _airfoil_mesh(_wing_span(0.0, 1.0, side, span_steps * 3), 0.0, HINGE, camber, nprof, Vector3.UP)
		_add("Wing" + tag, mb.commit(true), null, "secondary")
		# Fixed trailing pieces between the moving surfaces.
		mb = _airfoil_mesh(_wing_span(0.47, 0.52, side, 1), HINGE, 1.0, camber, nprof, Vector3.UP)
		_add("WingTE" + tag, mb.commit(true), null, "secondary")
		mb = _airfoil_mesh(_wing_span(0.93, 1.0, side, 1), HINGE, 1.0, camber, nprof, Vector3.UP)
		_add("WingTETip" + tag, mb.commit(true), null, "secondary")
		# Flap (inner) and aileron (outer), each on a hinge pivot.
		_hinged("Flap" + tag, _wing_span(0.0, 0.47, side, span_steps), HINGE, camber, nprof, Vector3.UP, "secondary", Vector3.RIGHT)
		_hinged("Aileron" + tag, _wing_span(0.52, 0.93, side, span_steps), HINGE, camber, nprof, Vector3.UP, "trim", Vector3.RIGHT)
		# Rounded wingtip in trim colour.
		var tip_secs := []
		var base: Array = _wing_section(1.0, side)
		var base_le: Vector3 = base[0]
		var base_c: float = base[1]
		var base_t: float = base[2]
		for k in 4:
			var u := float(k) / 3.0
			var shrink := cos(u * PI * 0.5 * 0.92)
			var c := base_c * maxf(shrink, 0.15)
			var le := base_le + Vector3(side * u * 0.3, u * 0.03, (base_c - c) * 0.35)
			tip_secs.append([le, c, base_t * maxf(shrink, 0.35)])
		mb = _airfoil_mesh(tip_secs, 0.0, 1.0, camber, nprof, Vector3.UP)
		_add("WingTip" + tag, mb.commit(true), null, "trim")
		# Wheel well (dark recess under the wing, seen with the gear down).
		var well := CylinderMesh.new()
		well.top_radius = 0.36
		well.bottom_radius = 0.36
		well.height = 0.02
		well.radial_segments = maxi(seg / 2, 8)
		var w := _add("WheelWell" + tag, well, null, "dark")
		w.position = Vector3(side * 1.1, WING_Y - 0.08 + 0.05, 0.35)
		w.scale = Vector3(2.0, 1.0, 1.0)


func _build_tail(seg: int) -> void:
	var nprof := maxi(seg / 5, 4)
	var steps := maxi(seg / 10, 2)
	# Horizontal tail, both sides.
	for side in [-1.0, 1.0]:
		var tag := "L" if side < 0.0 else "R"
		var secs := []
		for k in steps + 1:
			var s := float(k) / steps
			secs.append([Vector3(side * lerpf(0.0, 2.05, s), 0.36, lerpf(3.95, 4.45, s)), lerpf(1.35, 0.72, s), lerpf(0.11, 0.09, s)])
		var mb = _airfoil_mesh(secs, 0.0, 0.66, 0.0, nprof, Vector3.UP)
		_add("Stab" + tag, mb.commit(true), null, "secondary")
		_hinged("Elevator" + tag, secs, 0.66, 0.0, nprof, Vector3.UP, "secondary", Vector3.RIGHT)
	# Vertical fin + rudder (span runs up, thickness sideways).
	var fsecs := []
	for k in steps + 1:
		var s := float(k) / steps
		fsecs.append([Vector3(0, lerpf(0.42, 2.05, s), lerpf(3.55, 4.6, s)), lerpf(1.75, 0.7, s), lerpf(0.11, 0.09, s)])
	var fmb = _airfoil_mesh(fsecs, 0.0, 0.64, 0.0, nprof, Vector3.RIGHT)
	_add("Fin", fmb.commit(true), null, "secondary")
	_hinged("Rudder", fsecs, 0.64, 0.0, nprof, Vector3.RIGHT, "trim", Vector3.UP)
	# Dorsal fillet blending the fin into the spine.
	var dsecs := []
	for k in 3:
		var s := float(k) / 2.0
		dsecs.append([Vector3(0, lerpf(0.55, 0.75, s), lerpf(2.6, 3.5, s)), lerpf(1.2, 0.5, s), 0.12])
	var dmb = _airfoil_mesh(dsecs, 0.0, 1.0, 0.0, nprof, Vector3.RIGHT)
	_add("DorsalFillet", dmb.commit(true), null, "primary")


# ---- canopy, cockpit, pilot

func _canopy_arch(z: float, w: float, top: float, sill: float, n: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for i in n + 1:
		var a := float(i) / n * PI
		var c := cos(a)
		var s := sin(a)
		pts.append(Vector3(w * c, sill + (top - sill) * pow(s, 0.7), z))
	return pts


func _canopy_shape(z: float) -> Vector2:
	# Returns (half width, top y) of the glass along z.
	var u := clampf((z - 0.05) / 2.0, 0.0, 1.0)
	# Steep windscreen, tall bubble over the pilot, then down to the spine.
	var rise := smoothstep(0.0, 0.32, u)
	var fall := 1.0 - smoothstep(0.55, 1.0, u)
	var top := 0.58 + 0.74 * rise * (0.25 + 0.75 * fall)
	top = maxf(top, 0.58 + 0.2 * smoothstep(0.8, 1.0, u))
	var w := 0.5 - 0.1 * (1.0 - smoothstep(0.0, 0.3, u)) - 0.12 * smoothstep(0.7, 1.0, u)
	return Vector2(w, top)


func _canopy_loft(z0: float, z1: float, rings: int, n: int, grow: float) -> MB:
	var mb := MB.new()
	var ids := []
	for k in rings + 1:
		var z := lerpf(z0, z1, float(k) / rings)
		var sh := _canopy_shape(z)
		ids.append(mb.add_ring(_canopy_arch(z, sh.x * grow, 0.56 + (sh.y - 0.56) * grow, 0.56, n)))
	for k in rings:
		mb.bridge(ids[k], ids[k + 1], n + 1, false)
	return mb


func _build_canopy_and_cockpit(seg: int) -> void:
	var n := maxi(seg / 2, 8)
	var rings := maxi(seg / 4, 4)
	# Fixed windscreen.
	_add("Windscreen", _canopy_loft(0.05, 0.6, maxi(rings / 2, 2), n, 1.0).commit(false), null, "glass")
	# Sliding hood (slightly bigger so it slides over the spine).
	_canopy_slide = _node("CanopySlide", Vector3.ZERO)
	_add("Hood", _canopy_loft(0.6, 2.05, rings, n, 1.03).commit(false), _canopy_slide, "glass")
	# Frames: windscreen bow, hood front and rear bows, rails.
	var fr := maxi(seg / 6, 4)
	for z in [0.6]:
		var sh := _canopy_shape(z)
		_add("WindscreenFrame", MB.tube(_canopy_arch(z, sh.x + 0.01, sh.y + 0.01, 0.56, n), 0.025, fr).commit(true), null, "dark")
	for z in [0.63, 2.0]:
		var sh := _canopy_shape(z)
		var arch := _canopy_arch(z, sh.x * 1.03 + 0.01, 0.56 + (sh.y - 0.56) * 1.03 + 0.01, 0.56, n)
		_add("HoodFrame", MB.tube(arch, 0.022, fr).commit(true), _canopy_slide, "trim")
	for side in [-1.0, 1.0]:
		var rail := PackedVector3Array([Vector3(side * 0.52, 0.57, 0.63), Vector3(side * 0.5, 0.57, 2.0)])
		_add("HoodRail", MB.tube(rail, 0.02, fr).commit(true), _canopy_slide, "trim")

	# Cockpit tub: dark opening under the glass.
	var tub := CylinderMesh.new()
	tub.top_radius = 0.46
	tub.bottom_radius = 0.46
	tub.height = 0.02
	tub.radial_segments = n
	var t := _add("CockpitTub", tub, null, "interior")
	t.position = Vector3(0, 0.575, 1.0)
	t.scale = Vector3(1.0, 1.0, 1.75)
	# Glare shield over the instrument panel.
	var gs := BoxMesh.new()
	gs.size = Vector3(0.6, 0.08, 0.22)
	var g := _add("GlareShield", gs, null, "interior")
	g.position = Vector3(0, 0.63, 0.4)
	# Gunsight
	var sight := BoxMesh.new()
	sight.size = Vector3(0.1, 0.12, 0.02)
	var si := _add("Gunsight", sight, null, "glass")
	si.position = Vector3(0, 0.74, 0.42)
	si.rotation_degrees = Vector3(-30, 0, 0)

	_build_pilot(seg)


func _sphere(r: float, seg: int) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = maxi(seg / 2, 8)
	s.rings = maxi(seg / 4, 4)
	return s


func _build_pilot(seg: int) -> void:
	_pilot = _node("Pilot", Vector3.ZERO)
	var fr := maxi(seg / 6, 5)
	# Seat back and headrest
	var seat := BoxMesh.new()
	seat.size = Vector3(0.5, 0.8, 0.08)
	var s := _add("Seat", seat, _pilot, "interior")
	s.position = Vector3(0, 0.55, 1.12)
	s.rotation_degrees = Vector3(12, 0, 0)
	var rest := BoxMesh.new()
	rest.size = Vector3(0.26, 0.2, 0.1)
	var hr := _add("Headrest", rest, _pilot, "interior")
	hr.position = Vector3(0, 1.0, 1.0)
	# Torso (slightly reclined)
	var torso := CapsuleMesh.new()
	torso.radius = 0.19
	torso.height = 0.66
	torso.radial_segments = maxi(seg / 2, 8)
	torso.rings = maxi(seg / 8, 2)
	var to := _add("Torso", torso, _pilot, "suit")
	to.position = Vector3(0, 0.6, 0.9)
	to.rotation_degrees = Vector3(12, 0, 0)
	to.scale = Vector3(1.3, 1.0, 0.9)
	# Neck + head + helmet
	var neck := _add("Neck", _sphere(0.06, seg), _pilot, "skin")
	neck.position = Vector3(0, 0.9, 0.84)
	var helmet := _add("Helmet", _sphere(0.135, seg), _pilot, "helmet")
	helmet.position = Vector3(0, 1.02, 0.8)
	helmet.scale = Vector3(1.0, 1.05, 1.1)
	var visor := _add("Visor", _sphere(0.12, seg), _pilot, "visor")
	visor.position = Vector3(0, 1.03, 0.72)
	visor.scale = Vector3(0.95, 0.55, 0.6)
	var mask := CapsuleMesh.new()
	mask.radius = 0.045
	mask.height = 0.12
	var mk := _add("OxygenMask", mask, _pilot, "suit")
	mk.position = Vector3(0, 0.95, 0.69)
	mk.rotation_degrees = Vector3(70, 0, 0)
	var hose := PackedVector3Array([Vector3(0, 0.92, 0.66), Vector3(0.05, 0.8, 0.65), Vector3(0.12, 0.68, 0.72)])
	_add("Hose", MB.tube(hose, 0.018, fr).commit(true), _pilot, "dark")
	# Arms to the stick and throttle
	for side in [-1.0, 1.0]:
		var hand := Vector3(0.0, 0.5, 0.46) if side > 0.0 else Vector3(-0.36, 0.55, 0.62)
		var arm := PackedVector3Array([Vector3(side * 0.24, 0.8, 0.88), Vector3(side * 0.28, 0.6, 0.78), hand])
		_add("Arm", MB.tube(arm, 0.055, fr).commit(true), _pilot, "suit")
		var glove := _add("Glove", _sphere(0.05, seg), _pilot, "dark")
		glove.position = hand
		# Harness strap over the shoulder
		var strap := PackedVector3Array([Vector3(side * 0.12, 0.84, 0.95), Vector3(side * 0.13, 0.82, 0.76), Vector3(side * 0.08, 0.5, 0.72)])
		_add("Strap", MB.tube(strap, 0.02, 4).commit(true), _pilot, "strap")
	# Control stick
	var stick := PackedVector3Array([Vector3(0, 0.3, 0.5), Vector3(0, 0.5, 0.45)])
	_add("Stick", MB.tube(stick, 0.018, fr).commit(true), _pilot, "dark")


# ---- propeller

func _build_propeller(seg: int) -> void:
	_prop = _node("Propeller", Vector3(0, -0.02, -4.75))
	# Spinner (ogive)
	var mb := MB.new()
	var n := maxi(seg / 2, 8)
	var ids := []
	var steps := maxi(seg / 6, 4)
	for k in steps + 1:
		var u := float(k) / steps
		var z := lerpf(0.12, -0.75, u)
		var r := 0.39 * sqrt(maxf(1.0 - u, 0.0)) * (1.0 + 0.3 * u)
		ids.append(mb.add_ring(MB.section(z, maxf(r, 0.005), maxf(r, 0.005), -maxf(r, 0.005), 0.0, n, 2.0)))
	for k in steps:
		mb.bridge(ids[k + 1], ids[k], n)  # front to back
	mb.cap(ids[0], n, Vector3(0, 0, 0.12), false)
	_add("Spinner", mb.commit(true), _prop, "trim")
	# Blades
	_prop_blades = _node("Blades", Vector3.ZERO, _prop)
	var bn := maxi(seg / 8, 3)
	for b in 3:
		var holder := _node("Blade%d" % b, Vector3.ZERO, _prop_blades)
		holder.rotation = Vector3(0, 0, TAU * b / 3.0)
		var secs := []
		var tip_secs := []
		var bsteps := maxi(seg / 8, 3)
		for k in bsteps + 1:
			var u := float(k) / bsteps
			var rr := lerpf(0.3, 1.18, u)
			var chord := lerpf(0.26, 0.2, u) * (1.0 - 0.3 * u * u)
			secs.append([rr, chord, lerpf(0.14, 0.06, u), lerpf(55.0, 20.0, u)])
		for k in 3:
			var u := float(k) / 2.0
			tip_secs.append([lerpf(1.18, 1.3, u), lerpf(0.14, 0.06, u), 0.06, 18.0])
		_add("Blade", _blade_mesh(secs, bn).commit(true), holder, "prop")
		_add("BladeTip", _blade_mesh(tip_secs, bn).commit(true), holder, "prop_tip")
	# Blur disc, faded in with rpm
	var disc := CylinderMesh.new()
	disc.top_radius = 1.3
	disc.bottom_radius = 1.3
	disc.height = 0.005
	disc.radial_segments = maxi(seg, 16)
	disc.rings = 1
	_prop_disc = _add("PropBlur", disc, _prop, "blur")
	_prop_disc.rotation_degrees = Vector3(90, 0, 0)
	_prop_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Blade sections: [radius, chord, thickness ratio, pitch angle deg]; blade runs along +Y.
func _blade_mesh(secs: Array, n: int) -> MB:
	var mb := MB.new()
	var ids := []
	var count := 0
	var centres := []
	for s in secs:
		var r: float = s[0]
		var chord: float = s[1]
		var t: float = s[2]
		var pitch := deg_to_rad(s[3])
		var prof := MB.airfoil_ring(0.0, 1.0, t, 0.03, n)
		count = prof.size()
		var ring := PackedVector3Array()
		var c := Vector3.ZERO
		for p in prof:
			# chord along X (direction of rotation), thickness along Z (forward is -Z)
			var local := Vector2((p.x - 0.35) * chord, -p.y * chord)
			var rot := local.rotated(pitch)
			var v := Vector3(rot.x, r, rot.y)
			ring.append(v)
			c += v
		centres.append(c / prof.size())
		ids.append(mb.add_ring(ring))
	for k in ids.size() - 1:
		mb.bridge(ids[k], ids[k + 1], count)
	mb.cap(ids[0], count, centres[0], true)
	mb.cap(ids[ids.size() - 1], count, centres[centres.size() - 1], false)
	return mb


# ---- landing gear

func _build_gear(seg: int) -> void:
	var data := load("res://scripts/aircraft_data.gd")
	var spec: Dictionary = data.get_plane("kestrel")
	var fr := maxi(seg / 4, 6)
	for i in spec.wheels.size():
		var w: Dictionary = spec.wheels[i]
		var wpos: Vector3 = w.pos
		var radius: float = w.radius
		var nose: bool = w.steer
		var pivot_y := -0.62 if nose else WING_Y - 0.02 + (absf(wpos.x) - WING_ROOT_X) * tan(deg_to_rad(DIHEDRAL)) - 0.06
		var pivot := _node(String(w.name) + "Gear", Vector3(wpos.x, pivot_y, wpos.z))
		var length := pivot_y - wpos.y
		var axis: Vector3
		var ang: float
		if nose:
			axis = Vector3.RIGHT
			ang = -PI / 2.0  # folds backwards into the fuselage
		else:
			axis = Vector3.BACK
			ang = PI / 2.0 if wpos.x < 0.0 else -PI / 2.0  # folds inwards into the wing root
		# Upper oleo cylinder (fixed to the pivot)
		var upper := PackedVector3Array([Vector3(0, 0.05, 0), Vector3(0, -length * 0.55, 0)])
		_add("Oleo", MB.tube(upper, 0.075 if not nose else 0.06, fr).commit(true), pivot, "metal")
		# Gear door / fairing on the leg
		var door := BoxMesh.new()
		door.size = Vector3(0.025, length * 0.55, radius * 1.3) if not nose else Vector3(radius * 1.3, length * 0.45, 0.025)
		var d := _add("Door", door, pivot, "secondary")
		d.position = Vector3(signf(wpos.x) * 0.12, -length * 0.3, 0) if not nose else Vector3(0, -length * 0.3, -0.1)
		# Slider: piston + wheel, moves up with suspension compression
		var slider := _node("Slider", Vector3.ZERO, pivot)
		var piston := PackedVector3Array([Vector3(0, -length * 0.5, 0), Vector3(0, -length, 0)])
		_add("Piston", MB.tube(piston, 0.05 if not nose else 0.04, fr).commit(true), slider, "chrome")
		# Torque link
		var link := BoxMesh.new()
		link.size = Vector3(0.03, length * 0.3, 0.08)
		var lk := _add("TorqueLink", link, slider, "metal")
		lk.position = Vector3(0, -length * 0.62, 0.08 if not nose else -0.07)
		# Fork
		for fx in [-1.0, 1.0]:
			var fork := BoxMesh.new()
			fork.size = Vector3(0.025, radius * 1.2, 0.08)
			var f := _add("Fork", fork, slider, "metal")
			f.position = Vector3(fx * (radius * 0.45 + 0.03), -length + radius * 0.5, 0)
		# Wheel
		var wheel := _node("Wheel", Vector3(0, -length, 0), slider)
		var tyre := TorusMesh.new()
		tyre.inner_radius = radius * 0.5
		tyre.outer_radius = radius
		tyre.rings = maxi(seg / 2, 10)
		tyre.ring_segments = maxi(seg / 5, 6)
		var ty := _add("Tyre", tyre, wheel, "tyre")
		ty.rotation_degrees = Vector3(0, 0, 90)
		ty.scale = Vector3(1.0, 1.6, 1.0)
		var hub := CylinderMesh.new()
		hub.top_radius = radius * 0.55
		hub.bottom_radius = radius * 0.55
		hub.height = radius * 0.5
		hub.radial_segments = maxi(seg / 2, 8)
		var hb := _add("Hub", hub, wheel, "metal")
		hb.rotation_degrees = Vector3(0, 0, 90)
		# Spoke marks so the spin is visible
		var spoke := BoxMesh.new()
		spoke.size = Vector3(radius * 0.52, radius * 0.9, 0.03)
		_add("HubMark", spoke, wheel, "dark")
		_gear.append({"pivot": pivot, "slider": slider, "wheel": wheel, "axis": axis, "angle": ang, "nose": nose})


# ---- small details

func _build_details(seg: int) -> void:
	var fr := maxi(seg / 6, 4)
	# Exhaust stacks, 6 per side
	for side in [-1.0, 1.0]:
		for k in 6:
			var z := -3.95 + k * 0.24
			var s := _fus_at(z)
			var x: float = side * (float(s[1]) - 0.02)
			var stack := PackedVector3Array([Vector3(x, 0.22, z), Vector3(x + side * 0.1, 0.2, z + 0.06)])
			_add("Exhaust", MB.tube(stack, 0.045, fr).commit(true), null, "exhaust")
	# Antenna mast and wire
	var mast := PackedVector3Array([Vector3(0, 0.72, 2.55), Vector3(0, 1.05, 2.75)])
	_add("Antenna", MB.tube(mast, 0.015, 4).commit(true), null, "dark")
	var wire := PackedVector3Array([Vector3(0, 1.04, 2.76), Vector3(0, 1.75, 4.4)])
	_add("AntennaWire", MB.tube(wire, 0.004, 3).commit(true), null, "dark")
	# Pitot tube under the right wing
	var pitot := PackedVector3Array([Vector3(4.6, -0.12, -0.1), Vector3(4.6, -0.25, -0.35), Vector3(4.6, -0.25, -0.75)])
	_add("Pitot", MB.tube(pitot, 0.015, 4).commit(true), null, "chrome")
	# Nav lights: red left, green right, white tail; strobes on the tips; red beacon on the spine
	var red := _add("NavLeft", _sphere(0.05, 12), null, "light_red")
	red.position = Vector3(-WING_TIP_X - 0.28, -0.38 + (WING_TIP_X - WING_ROOT_X) * tan(deg_to_rad(DIHEDRAL)) + 0.03, 0.05)
	var green := _add("NavRight", _sphere(0.05, 12), null, "light_green")
	green.position = Vector3(WING_TIP_X + 0.28, red.position.y, 0.05)
	var tail := _add("NavTail", _sphere(0.04, 12), null, "light_white")
	tail.position = Vector3(0, 0.4, 5.5)
	for p in [red.position + Vector3(0, 0, 0.2), green.position + Vector3(0, 0, 0.2)]:
		var st := _add("Strobe", _sphere(0.035, 12), null, "light_white")
		st.position = p
		_strobes.append(st)
	_beacon = _add("Beacon", _sphere(0.05, 12), null, "light_red")
	_beacon.position = Vector3(0, -0.88, 0.3)


func _build_hook(seg: int) -> void:
	# Tailhook: a rod hinged under the rear fuselage with a hook shoe at the end.
	# Geometry matches aircraft.gd HOOK_PIVOT / HOOK_LEN.
	var fr := maxi(seg / 5, 5)
	_hook = _node("Tailhook", Vector3(0.0, -0.38, 3.6))
	_add("HookRod", MB.tube(PackedVector3Array([Vector3(0, 0, -0.05), Vector3(0, 0, 1.9)]), 0.035, fr).commit(true), _hook, "dark")
	_add("HookShoe", MB.tube(PackedVector3Array([Vector3(0, 0.02, 1.82), Vector3(0, -0.07, 2.0), Vector3(0, 0.0, 2.1)]), 0.05, fr).commit(true), _hook, "yellow" if _mats.has("yellow") else "trim")
	_add("HookHinge", _sphere(0.06, fr * 2), _hook, "dark")
	_hook.basis = Basis(Vector3.RIGHT, deg_to_rad(-8.0))


# ---------------------------------------------------------------- animation

func _physics_process(delta: float) -> void:
	# Runs on physics ticks so moving parts stay in step with physics interpolation.
	_time += delta
	var rpm := 2000.0
	var ail := 0.0
	var elev := 0.0
	var rud := 0.0
	var flaps := 0.0
	var gear := idle_gear
	var canopy := 0.0
	var steer := 0.0
	if plane:
		var c: Vector3 = plane.surface_inputs()
		ail = c.x
		elev = c.y
		rud = c.z
		flaps = plane.flaps
		gear = plane.gear
		canopy = plane.canopy
		rpm = plane.rpm
		steer = plane.in_yaw if plane.on_ground else 0.0
	# Propeller: visible blades at low rpm, blur disc at high rpm (avoids strobing).
	if _prop:
		var rev_s := rpm / 60.0
		var shown := minf(rev_s, 9.0) + maxf(rev_s - 9.0, 0.0) * 0.07
		_prop.rotate_object_local(Vector3.FORWARD, -shown * TAU * delta)
		var blur := clampf((rpm - 500.0) / 900.0, 0.0, 1.0)
		var bm: StandardMaterial3D = _mats["blur"]
		bm.albedo_color = Color(0.5, 0.5, 0.5, 0.16 * blur)
		_prop_blades.visible = rpm < 1800.0 or not plane
	# Control surfaces
	var a_max := deg_to_rad(18.0)
	_set_surface("AileronR", -ail * a_max)
	_set_surface("AileronL", ail * a_max)
	_set_surface("ElevatorL", -elev * deg_to_rad(22.0))
	_set_surface("ElevatorR", -elev * deg_to_rad(22.0))
	_set_surface("Rudder", rud * deg_to_rad(25.0))
	_set_surface("FlapL", flaps * deg_to_rad(35.0))
	_set_surface("FlapR", flaps * deg_to_rad(35.0))
	# Canopy slides back
	if _canopy_slide:
		var e := smoothstep(0.0, 1.0, canopy)
		_canopy_slide.position = Vector3(0, 0.04 * minf(e * 4.0, 1.0), 0.95 * e)
	# Gear: fold, suspension, wheel spin, nose steering
	for i in _gear.size():
		var g: Dictionary = _gear[i]
		var fold := 1.0 - smoothstep(0.0, 1.0, gear)
		var ax: Vector3 = g.axis
		var ga: float = g.angle
		(g.pivot as Node3D).basis = Basis(ax, ga * fold)
		var comp := 0.0
		var spin := 0.0
		if plane:
			comp = plane.wheel_compression[i] * plane.spec.suspension_travel
			spin = plane.wheel_spin[i]
		var slider: Node3D = g.slider
		slider.position = Vector3(0, comp, 0)
		if g.nose:
			slider.basis = Basis(Vector3.UP, -steer * deg_to_rad(35.0))
		(g.wheel as Node3D).basis = Basis(Vector3.RIGHT, -spin)
	# Tailhook
	if _hook:
		var h: float = plane.hook if plane else 0.0
		_hook.basis = Basis(Vector3.RIGHT, deg_to_rad(lerpf(-8.0, 53.0, smoothstep(0.0, 1.0, h))))
	# Lights
	if _beacon:
		_beacon.visible = fmod(_time, 1.2) < 0.15
	for s in _strobes:
		s.visible = fmod(_time + 0.6, 1.5) < 0.06


func _set_surface(n: String, angle: float) -> void:
	if _surfaces.has(n):
		var s: Array = _surfaces[n]
		(s[0] as Node3D).basis = Basis(s[1] as Vector3, angle)


## Total triangles of this aircraft (for the performance overlay).
func triangle_count() -> int:
	var total := 0
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m: Mesh = (mi as MeshInstance3D).mesh
		for s in m.get_surface_count():
			var arrays := m.surface_get_arrays(s)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if idx.size() > 0:
				total += idx.size() / 3
			else:
				total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total
