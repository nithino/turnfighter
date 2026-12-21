extends Node3D
## High-detail aircraft ("Kestrel T-1"), built entirely in code (no art files).
## Exterior: shaped fuselage with an open cockpit under a sliding bubble canopy,
## airfoil wings with root fillets, flaps, ailerons, trim tabs and static wicks,
## tail with elevators, rudder and trim tabs, 3-blade propeller with cuffs and
## blur disc, fishtail exhausts that glow with power, cowl flaps, carb scoop,
## retracting tricycle gear (treaded tyres, brake discs and callipers, oleos,
## torque links, drag braces, doors, wheel wells) with suspension and spin,
## landing light, nav/strobe/beacon lights, antennas, fuel caps, step, tailhook,
## registration and national markings.
## Surface detail (panel lines, rivets, grime, exhaust soot, walkways, chipped
## leading edges) comes from shaders/aircraft_paint.gdshader.
## Interior and pilot: see aircraft_cockpit.gd.
##
## Paint: three channels (primary = body, secondary = wings/tail, trim = bands,
## spinner, tips). set_paint() keeps working when a .glb replaces this, as long
## as the .glb uses materials named primary/secondary/trim.
##
## Animation: if `plane` (aircraft.gd) is set, every frame it reads controls,
## flaps, gear, canopy, rpm and wheel compression from it.

const MB := preload("res://scripts/mesh_builder.gd")
const Cockpit := preload("res://scripts/aircraft_cockpit.gd")
const PaintShader := preload("res://shaders/aircraft_paint.gdshader")

@export var primary := Color(0.85, 0.12, 0.1)
@export var secondary := Color(0.93, 0.93, 0.9)
@export var trim := Color(0.1, 0.2, 0.55)
@export var segments := 40   ## radial resolution; drives the triangle count
@export var registration := "TF-K1"
@export var lods := true      ## let Godot build automatic LODs for the big parts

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
var _beacon_low: MeshInstance3D
var _landing_light: SpotLight3D
var _landing_bulb: MeshInstance3D
var _cowl_flaps := []
var _trim_tabs := []         ## elevator trim tab pivots
var _gear_doors := []        ## {pivot, axis, angle}
var _cockpit
var micro := true            ## tiny parts (screws, bolts, fasteners): off at Low detail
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
		"primary": _paint(primary, 0.32, 0.15, {"soot_amount": 0.8}),
		"secondary": _paint(secondary, 0.36, 0.1, {"walkway": 1.0}),
		"trim": _paint(trim, 0.32, 0.15, {}),
		"primary_flat": _mat(primary, 0.35, 0.15, true),
		"secondary_flat": _mat(secondary, 0.38, 0.1, true),
		"trim_flat": _mat(trim, 0.35, 0.15, true),
		"glass": _glass(),
		"gauge_glass": _gauge_glass(),
		"tyre": _mat(Color(0.05, 0.05, 0.05), 0.88, 0.0),
		"metal": _mat(Color(0.55, 0.56, 0.58), 0.35, 0.85),
		"chrome": _mat(Color(0.85, 0.86, 0.9), 0.08, 1.0),
		"cap": _mat(Color(0.62, 0.62, 0.64), 0.4, 0.3),
		"brake": _mat(Color(0.42, 0.4, 0.38), 0.45, 0.9),
		"dark": _mat(Color(0.12, 0.12, 0.13), 0.7, 0.1),
		"interior": _mat(Color(0.22, 0.25, 0.24), 0.8, 0.0, false, true),
		"interior_dark": _mat(Color(0.07, 0.075, 0.08), 0.75, 0.0, false, true),
		"leather": _mat(Color(0.16, 0.11, 0.08), 0.65, 0.0, false, true),
		"leather_2s": _mat(Color(0.16, 0.11, 0.08), 0.65, 0.0, false, true),
		"seat": _mat(Color(0.3, 0.32, 0.3), 0.5, 0.6, false, true),
		"seat_2s": _mat(Color(0.3, 0.32, 0.3), 0.5, 0.6, false, true),
		"bezel": _mat(Color(0.05, 0.05, 0.055), 0.4, 0.3),
		"rubber": _mat(Color(0.04, 0.04, 0.04), 0.9, 0.0),
		"exhaust": _mat(Color(0.22, 0.16, 0.12), 0.75, 0.6),
		"exhaust_glow": _glow(Color(1.0, 0.35, 0.08)),
		"prop": _mat(Color(0.07, 0.07, 0.07), 0.55, 0.15),
		"prop_tip": _mat(Color(0.95, 0.8, 0.1), 0.5, 0.0),
		"yellow": _mat(Color(0.95, 0.75, 0.1), 0.5, 0.0),
		"suit": _mat(Color(0.33, 0.37, 0.25), 0.92, 0.0),
		"vest": _mat(Color(0.25, 0.27, 0.18), 0.85, 0.0),
		"glove": _mat(Color(0.1, 0.08, 0.06), 0.7, 0.0),
		"boot": _mat(Color(0.05, 0.05, 0.05), 0.5, 0.0),
		"paper": _mat(Color(0.9, 0.9, 0.85), 0.9, 0.0),
		"helmet": _mat(Color(0.92, 0.92, 0.9), 0.25, 0.0, true),
		"visor": _visor(),
		"strap": _mat(Color(0.45, 0.4, 0.25), 0.9, 0.0),
		"skin": _mat(Color(0.8, 0.6, 0.48), 0.7, 0.0),
		"lens": _lens(),
		"light_red": _emissive(Color(1.0, 0.1, 0.1)),
		"light_green": _emissive(Color(0.1, 1.0, 0.2)),
		"light_white": _emissive(Color(1.0, 1.0, 0.95)),
		"light_red_dim": _emissive(Color(0.8, 0.05, 0.05), 0.4),
		"light_green_dim": _emissive(Color(0.2, 0.9, 0.3), 0.8),
		"blur": _blur(),
	}


func _paint(c: Color, rough: float, metal: float, extra: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = PaintShader
	m.set_shader_parameter("paint", c)
	m.set_shader_parameter("roughness_base", rough)
	m.set_shader_parameter("metallic_base", metal)
	# Fine surface detail costs nothing extra but only reads at higher detail.
	m.set_shader_parameter("detail_strength", 1.0 if segments >= 24 else 0.6)
	for k in extra:
		m.set_shader_parameter(k, extra[k])
	return m


func _glow(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.06, 0.05)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 0.0
	return m


func _gauge_glass() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.8, 0.85, 0.9, 0.08)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.02
	m.metallic_specular = 1.0
	return m


func _visor() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.12, 0.08, 0.02, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.03
	m.metallic = 0.9
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _lens() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.9, 0.95, 1.0, 0.25)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.02
	m.metallic_specular = 1.0
	return m


func _mat(c: Color, rough: float, metal: float, clearcoat := false, two_sided := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if two_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if clearcoat:
		m.clearcoat_enabled = true
		m.clearcoat = 0.6
		m.clearcoat_roughness = 0.2
	return m


func _glass() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	# Slightly tinted acrylic: almost clear, strong reflections at grazing angles.
	m.albedo_color = Color(0.6, 0.72, 0.8, 0.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.02
	m.metallic = 0.25
	m.metallic_specular = 1.0
	m.rim_enabled = true
	m.rim = 0.35
	m.rim_tint = 0.8
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _emissive(c: Color, energy := 3.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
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
		_mats["primary"].set_shader_parameter("paint", p)
		_mats["secondary"].set_shader_parameter("paint", s)
		_mats["trim"].set_shader_parameter("paint", t)
		_mats["primary_flat"].albedo_color = p
		_mats["secondary_flat"].albedo_color = s
		_mats["trim_flat"].albedo_color = t


## Cockpit view hides only the pilot's head (the camera sits there); body,
## arms and legs stay visible.
func set_pilot_visible(v: bool) -> void:
	if _cockpit and _cockpit.head:
		_cockpit.head.visible = v


# ---------------------------------------------------------------- build

func rebuild() -> void:
	for c in get_children():
		c.free()
	_surfaces.clear()
	_gear.clear()
	_strobes.clear()
	_cowl_flaps.clear()
	_cowl_base.clear()
	_trim_tabs.clear()
	_gear_doors.clear()
	_make_mats()
	var seg := maxi(segments, 8)
	micro = seg >= 32
	_build_fuselage(seg)
	_build_wings(seg)
	_build_tail(seg)
	_build_canopy(seg)
	_cockpit = Cockpit.new(self)
	_cockpit.live = plane != null
	_cockpit.build(seg)
	_pilot = _cockpit.pilot
	_build_propeller(seg)
	_build_gear(seg)
	_build_details(seg)
	_build_engine_details(seg)
	_build_markings()
	_build_hook(seg)
	for keep in [_prop_disc, _beacon, _beacon_low, _landing_bulb] + _strobes:
		(keep as Node).set_meta("keep", true)
	_tidy(seg)
	_merge_static()


## Joins parts that share a parent node and a material into one mesh, so the
## whole aircraft is drawn with far fewer draw calls (this matters more than
## triangles on tablets). Moving parts have their own parent nodes, so they
## keep moving. Big merged meshes then get automatic LODs.
func _merge_static() -> void:
	var groups := {}
	var order := []
	for node in find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.has_meta("keep") or mi.mesh == null or mi.material_override == null:
			continue
		var key := "%d|%d|%d|%d" % [mi.get_parent().get_instance_id(), mi.material_override.get_instance_id(), int(mi.visibility_range_end), mi.cast_shadow]
		if not groups.has(key):
			groups[key] = []
			order.append(key)
		groups[key].append(mi)
	for key in order:
		var list: Array = groups[key]
		var first: MeshInstance3D = list[0]
		if list.size() == 1:
			if lods and first.mesh is ArrayMesh:
				first.mesh = MB.with_lods(first.mesh, 400)
			continue
		var v := PackedVector3Array()
		var nrm := PackedVector3Array()
		var uv := PackedVector2Array()
		var uv2 := PackedVector2Array()
		var idx := PackedInt32Array()
		for item in list:
			var mi: MeshInstance3D = item
			var xf := mi.transform
			var nb := xf.basis.inverse().transposed()
			for si in mi.mesh.get_surface_count():
				var a := mi.mesh.surface_get_arrays(si)
				var sv: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
				var sn = a[Mesh.ARRAY_NORMAL]
				var su = a[Mesh.ARRAY_TEX_UV]
				var su2 = a[Mesh.ARRAY_TEX_UV2]
				var si_idx = a[Mesh.ARRAY_INDEX]
				var base := v.size()
				for k in sv.size():
					v.append(xf * sv[k])
					nrm.append((nb * (sn[k] as Vector3)).normalized() if sn != null and sn.size() > k else Vector3.UP)
					uv.append(su[k] if su != null and su.size() > k else Vector2.ZERO)
					uv2.append(su2[k] if su2 != null and su2.size() > k else Vector2.ZERO)
				if si_idx != null and si_idx.size() > 0:
					for k in si_idx.size():
						idx.append(base + si_idx[k])
				else:
					for k in sv.size():
						idx.append(base + k)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if lods:
			mesh = MB.with_lods(mesh, 400)
		var merged := MeshInstance3D.new()
		merged.name = String(first.name) + "_merged"
		merged.mesh = mesh
		merged.material_override = first.material_override
		merged.visibility_range_end = first.visibility_range_end
		merged.cast_shadow = first.cast_shadow
		first.get_parent().add_child(merged)
		for item in list:
			(item as Node).free()


## Small parts: no shadows (saves draw calls) and hidden when far away.
func _tidy(_seg: int) -> void:
	for mi in find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		if g.visibility_range_end > 0.0 or g.mesh == null:
			continue
		var size := g.mesh.get_aabb().size * g.scale
		var biggest := maxf(size.x, maxf(size.y, size.z))
		if biggest < 0.12:
			g.visibility_range_end = 60.0
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif biggest < 0.4:
			g.visibility_range_end = 220.0


func _add(n: String, mesh: Mesh, parent: Node3D = null, mat_key := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	if mat_key != "":
		# Godot's primitive meshes have their own UVs, so they use the plain paint.
		if mesh is PrimitiveMesh and _mats.has(mat_key + "_flat"):
			mat_key += "_flat"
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


## Height of the fuselage surface at (x, z), upper or lower half.
func fus_y(x: float, z: float, upper: bool) -> float:
	var s := _fus_at(z)
	var w: float = s[1]
	var u := clampf(absf(x) / w, 0.0, 1.0)
	var e := pow(maxf(1.0 - pow(u, 2.4), 0.0), 1.0 / 2.4)
	return s[4] + (s[2] - s[4]) * e if upper else s[4] - (s[4] - s[3]) * e


func _fus_zone(n: String, z0: float, z1: float, rings: int, seg: int, mat_key: String, cap0 := false, cap1 := false, cut := false) -> void:
	var mb := MB.new()
	var ids := []
	var zs := []
	for k in rings + 1:
		zs.append(lerpf(z0, z1, float(k) / rings))
	if cut:
		# Exact rings at the cockpit opening edges, so the cut is clean.
		for zc in [Cockpit.OPEN_Z0, Cockpit.OPEN_Z1]:
			if zc > z0 and zc < z1:
				zs.append(zc - 0.001)
				zs.append(zc + 0.001)
		zs.sort()
	for z in zs:
		ids.append(mb.add_ring(_fus_section(z, seg)))
	rings = zs.size() - 1
	for k in rings:
		if not cut:
			mb.bridge(ids[k], ids[k + 1], seg)
			continue
		for i in seg:
			var j := (i + 1) % seg
			var a: int = ids[k] + i
			var b: int = ids[k] + j
			var c: int = ids[k + 1] + j
			var d: int = ids[k + 1] + i
			if Cockpit.in_opening(mb.verts[a]) or Cockpit.in_opening(mb.verts[b]) or Cockpit.in_opening(mb.verts[c]) or Cockpit.in_opening(mb.verts[d]):
				continue
			mb.quad(a, b, c, d)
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
	_fus_zone("Body", -2.6, 2.9, r * 3, seg, "primary", false, false, true)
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
	mb.uv_offset = h0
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
		# Wing root fillet blending the wing into the fuselage.
		var fil := []
		for k in 4:
			var u := float(k) / 3.0
			var x := lerpf(0.5, 1.05, u)
			var sec: Array = _wing_section((x - WING_ROOT_X) / (WING_TIP_X - WING_ROOT_X), side)
			var grow := (1.0 - u) * (1.0 - u)
			var le: Vector3 = sec[0]
			fil.append([le + Vector3(0, 0.02 * grow, -0.3 * grow), float(sec[1]) * (1.0 + 0.32 * grow) + 0.02, float(sec[2]) * (1.0 + 0.5 * grow) + 0.004])
		mb = _airfoil_mesh(fil, 0.0, 1.0, camber, nprof, Vector3.UP)
		_add("WingFillet" + tag, mb.commit(true), null, "primary")
		# Main gear well: a dark recess on the lower skin along the leg's path.
		_add("WheelWell" + tag, _wing_strip(side, 0.72, 1.82, 0.3, 0.6, maxi(seg / 4, 6)), null, "interior_dark")
		# Static wicks on the aileron trailing edge.
		var ail: Array = _surfaces["Aileron" + tag]
		var ail_pivot: Node3D = ail[0]
		for k in 3:
			var ss := lerpf(0.6, 0.9, float(k) / 2.0)
			var sec: Array = _wing_section(ss, side)
			var te: Vector3 = sec[0] + Vector3(0, 0, sec[1]) - ail_pivot.position
			_add("StaticWick", MB.tube(PackedVector3Array([te - Vector3(0, 0, 0.02), te + Vector3(0, -0.01, 0.12)]), 0.004, 4).commit(true), ail_pivot, "dark")
		# Fuel filler cap on top of each wing.
		var cap_sec: Array = _wing_section(0.3, side)
		var cap_pos := _wing_surface(cap_sec, 0.3, camber, true)
		var cap := CylinderMesh.new()
		cap.top_radius = 0.055
		cap.bottom_radius = 0.06
		cap.height = 0.012
		cap.radial_segments = 16
		var cp := _add("FuelCap" + tag, cap, null, "cap")
		cp.position = cap_pos + Vector3(0, 0.002, 0)
		# Formation light strip on the wingtip top.
		var tip_sec: Array = _wing_section(0.96, side)
		var fpos := _wing_surface(tip_sec, 0.45, camber, true)
		var form := BoxMesh.new()
		form.size = Vector3(0.18, 0.01, 0.04)
		var fl := _add("FormationLight", form, null, "light_green_dim")
		fl.position = fpos + Vector3(0, 0.004, 0)
	# Landing light in the left wing leading edge, on with the gear down.
	var ll_sec: Array = _wing_section(0.38, -1.0)
	var ll_pos: Vector3 = ll_sec[0] + Vector3(0, -0.01, 0.06)
	var lens := _add("LandingLightLens", _sphere(0.1, seg), null, "lens")
	lens.position = ll_pos
	lens.scale = Vector3(1.4, 0.6, 0.7)
	_landing_bulb = _add("LandingLightBulb", _sphere(0.045, seg), null, "light_white")
	_landing_bulb.position = ll_pos + Vector3(0, 0, 0.04)
	_landing_light = SpotLight3D.new()
	_landing_light.name = "LandingLight"
	_landing_light.position = ll_pos + Vector3(0, 0, -0.1)
	_landing_light.rotation_degrees = Vector3(-4, 0, 0)
	_landing_light.spot_range = 160.0
	_landing_light.spot_angle = 14.0
	_landing_light.light_energy = 6.0
	_landing_light.shadow_enabled = false
	add_child(_landing_light)
	# Boarding step under the left wing trailing edge root.
	var step := PackedVector3Array([Vector3(-0.66, -0.55, 1.45), Vector3(-0.68, -0.85, 1.5), Vector3(-0.9, -0.85, 1.5)])
	_add("Step", MB.tube(step, 0.015, 6).commit(true), null, "chrome")


## Point on the wing surface of a section at chord fraction c.
func _wing_surface(sec: Array, c: float, camber: float, upper: bool) -> Vector3:
	var le: Vector3 = sec[0]
	var chord: float = sec[1]
	var a := MB.airfoil(c, sec[2], camber)
	return le + Vector3(0, (a.x if upper else a.y) * chord, c * chord)


## A thin strip that hugs the wing's lower skin between |x| = x0..x1 and chord
## fractions c0..c1 (wheel wells).
func _wing_strip(side: float, x0: float, x1: float, c0: float, c1: float, steps: int) -> ArrayMesh:
	var mb := MB.new()
	var cols := 6
	var ids := []
	for k in steps + 1:
		var x := lerpf(x0, x1, float(k) / steps)
		var sec: Array = _wing_section((x - WING_ROOT_X) / (WING_TIP_X - WING_ROOT_X), side)
		var ring := PackedVector3Array()
		for c in cols + 1:
			var cf := lerpf(c0, c1, float(c) / cols)
			# rounded ends: narrow the strip near x0 and x1
			var u := float(k) / steps
			var pinch := sqrt(maxf(1.0 - pow(2.0 * u - 1.0, 8.0), 0.0))
			cf = lerpf((c0 + c1) * 0.5, cf, pinch)
			ring.append(_wing_surface(sec, cf, 0.02, false) + Vector3(0, -0.004, 0))
		ids.append(mb.add_ring(ring))
	for k in steps:
		for c in cols:
			if side > 0.0:
				mb.quad(ids[k] + c, ids[k + 1] + c, ids[k + 1] + c + 1, ids[k] + c + 1)
			else:
				mb.quad(ids[k] + c, ids[k] + c + 1, ids[k + 1] + c + 1, ids[k + 1] + c)
	var m := mb.commit(false)
	return m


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
		# Trim tab on the inner trailing edge of each elevator, moved by the trim wheel.
		var ev: Array = _surfaces["Elevator" + tag]
		var epivot: Node3D = ev[0]
		var s0: Array = secs[0]
		var te0: Vector3 = s0[0] + Vector3(side * 0.25, 0, s0[1] * 0.98) - epivot.position
		var tab_pivot := _node("TrimTab" + tag, te0 - Vector3(0, 0, 0.12), epivot)
		var tab := BoxMesh.new()
		tab.size = Vector3(0.55, 0.012, 0.13)
		var tb := _add("TabMesh", tab, tab_pivot, "secondary")
		tb.position = Vector3(side * 0.22, 0, 0.065)
		_trim_tabs.append(tab_pivot)
		var s1: Array = secs[secs.size() - 1]
		var te1: Vector3 = s1[0] + Vector3(0, 0, s1[1]) - epivot.position
		_add("StaticWick", MB.tube(PackedVector3Array([te1 - Vector3(side * 0.15, 0, 0.02), te1 + Vector3(-side * 0.15, 0, 0.1)]), 0.004, 4).commit(true), epivot, "dark")
	# Vertical fin + rudder (span runs up, thickness sideways).
	var fsecs := []
	for k in steps + 1:
		var s := float(k) / steps
		fsecs.append([Vector3(0, lerpf(0.42, 2.05, s), lerpf(3.55, 4.6, s)), lerpf(1.75, 0.7, s), lerpf(0.11, 0.09, s)])
	var fmb = _airfoil_mesh(fsecs, 0.0, 0.64, 0.0, nprof, Vector3.RIGHT)
	_add("Fin", fmb.commit(true), null, "secondary")
	_hinged("Rudder", fsecs, 0.64, 0.0, nprof, Vector3.RIGHT, "trim", Vector3.UP)
	var rp: Node3D = _surfaces["Rudder"][0]
	var rtop: Array = fsecs[fsecs.size() - 1]
	var rte: Vector3 = rtop[0] + Vector3(0, -0.1, rtop[1]) - rp.position
	_add("StaticWick", MB.tube(PackedVector3Array([rte - Vector3(0, 0, 0.02), rte + Vector3(0, 0, 0.12)]), 0.004, 4).commit(true), rp, "dark")
	# Fixed rudder trim tab (bent on the ground in real life)
	var rtab := BoxMesh.new()
	rtab.size = Vector3(0.012, 0.3, 0.1)
	var rt := _add("RudderTab", rtab, rp, "trim")
	var rbot: Array = fsecs[0]
	rt.position = rbot[0] + Vector3(0, 0.35, rbot[1] * 0.98 - 0.05) - rp.position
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


func _build_canopy(seg: int) -> void:
	var n := maxi(seg / 2, 8)
	var rings := maxi(seg / 4, 4)
	# Fixed windscreen.
	_add("Windscreen", _canopy_loft(0.05, 0.6, maxi(rings / 2, 2), n, 1.0).commit(false), null, "glass")
	# Sliding hood (slightly bigger so it slides over the spine).
	_canopy_slide = _node("CanopySlide", Vector3.ZERO)
	_add("Hood", _canopy_loft(0.6, 2.05, rings, n, 1.03).commit(false), _canopy_slide, "glass")
	var fr := maxi(seg / 6, 4)
	# Windscreen: centre bow, A-pillars and the base frame.
	var sh := _canopy_shape(0.6)
	_add("WindscreenFrame", MB.tube(_canopy_arch(0.6, sh.x + 0.01, sh.y + 0.01, 0.56, n), 0.026, fr).commit(true), null, "dark")
	for side in [-1.0, 1.0]:
		var pillar := PackedVector3Array()
		for k in 6:
			var z := lerpf(0.08, 0.6, float(k) / 5.0)
			var cs := _canopy_shape(z)
			var arch := _canopy_arch(z, cs.x + 0.008, cs.y + 0.008, 0.56, 12)
			pillar.append(arch[2] if side > 0.0 else arch[10])
		_add("APillar", MB.tube(pillar, 0.017, fr).commit(true), null, "dark")
	# Rear-view mirror on top of the windscreen bow.
	var mirror := BoxMesh.new()
	mirror.size = Vector3(0.16, 0.05, 0.01)
	var mi := _add("Mirror", mirror, null, "chrome")
	mi.position = Vector3(0, sh.y - 0.04, 0.63)
	# Hood frames: front, middle and rear bows, sills and a handle.
	for z in [0.63, 1.35, 2.0]:
		var hs := _canopy_shape(z)
		var arch := _canopy_arch(z, hs.x * 1.03 + 0.01, 0.56 + (hs.y - 0.56) * 1.03 + 0.01, 0.56, n)
		_add("HoodFrame", MB.tube(arch, 0.018 if z != 1.35 else 0.012, fr).commit(true), _canopy_slide, "dark")
	for side in [-1.0, 1.0]:
		var rail := PackedVector3Array([Vector3(side * 0.52, 0.57, 0.63), Vector3(side * 0.5, 0.57, 2.0)])
		_add("HoodRail", MB.tube(rail, 0.02, fr).commit(true), _canopy_slide, "dark")
	var handle := PackedVector3Array([Vector3(0.45, 0.62, 0.9), Vector3(0.49, 0.64, 0.95), Vector3(0.49, 0.64, 1.1), Vector3(0.45, 0.62, 1.15)])
	_add("CanopyHandle", MB.tube(handle, 0.009, 6).commit(true), _canopy_slide, "chrome")
	var red_handle := PackedVector3Array([Vector3(-0.45, 0.62, 0.7), Vector3(-0.46, 0.66, 0.74), Vector3(-0.46, 0.66, 0.84)])
	_add("JettisonHandle", MB.tube(red_handle, 0.01, 6).commit(true), null, "light_red_dim")


func _sphere(r: float, seg: int) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = maxi(seg / 2, 8)
	s.rings = maxi(seg / 4, 4)
	return s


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

func _tyre_mesh(radius: float, width: float, seg: int) -> ArrayMesh:
	# Cross-section: rounded shoulders, two circumferential grooves on the crown.
	var r := radius
	var hw := width * 0.5
	var rim := radius * 0.58
	var prof := PackedVector2Array([
		Vector2(rim, -hw * 0.78), Vector2(r * 0.8, -hw), Vector2(r * 0.93, -hw * 0.95),
		Vector2(r * 0.985, -hw * 0.75), Vector2(r, -hw * 0.45), Vector2(r * 0.985, -hw * 0.3),
		Vector2(r, -hw * 0.15), Vector2(r, hw * 0.15), Vector2(r * 0.985, hw * 0.3),
		Vector2(r, hw * 0.45), Vector2(r * 0.985, hw * 0.75), Vector2(r * 0.93, hw * 0.95),
		Vector2(r * 0.8, hw), Vector2(rim, hw * 0.78)])
	var lugs := 28
	var crown := [4, 6, 7, 9]
	var tread := func(a: float, k: int) -> float:
		if k in crown:
			return -radius * 0.018 * (1.0 if fmod(a * lugs / TAU, 1.0) < 0.35 else 0.0)
		return 0.0
	return MB.lathe(prof, maxi(seg, 14), 0, true, tread).commit(true)


func _hub_mesh(radius: float, width: float, seg: int) -> ArrayMesh:
	var rim := radius * 0.58
	var hw := width * 0.5
	var prof := PackedVector2Array([
		Vector2(0.0, -hw * 0.5), Vector2(rim * 0.25, -hw * 0.55), Vector2(rim * 0.35, -hw * 0.5),
		Vector2(rim * 0.55, -hw * 0.35), Vector2(rim * 0.92, -hw * 0.45), Vector2(rim * 1.02, -hw * 0.8),
		Vector2(rim * 1.02, hw * 0.8), Vector2(rim * 0.92, hw * 0.45), Vector2(rim * 0.55, hw * 0.35),
		Vector2(rim * 0.35, hw * 0.5), Vector2(rim * 0.25, hw * 0.55), Vector2(0.0, hw * 0.5)])
	return MB.lathe(prof, maxi(seg / 2, 8), 0).commit(true)


func _build_gear(seg: int) -> void:
	var data := load("res://scripts/aircraft_data.gd")
	var spec: Dictionary = data.get_plane("kestrel")
	var fr := maxi(seg / 4, 6)
	for i in spec.wheels.size():
		var w: Dictionary = spec.wheels[i]
		var wpos: Vector3 = w.pos
		var radius: float = w.radius
		var nose: bool = w.steer
		# Main gear hinges inside the wing so the folded leg is hidden behind its door.
		var pivot_y := -0.62 if nose else WING_Y + 0.03 + (absf(wpos.x) - WING_ROOT_X) * tan(deg_to_rad(DIHEDRAL))
		var pivot := _node(String(w.name) + "Gear", Vector3(wpos.x, pivot_y, wpos.z))
		var length := pivot_y - wpos.y
		var side := signf(wpos.x)
		var axis: Vector3
		var ang: float
		if nose:
			axis = Vector3.RIGHT
			ang = -PI / 2.0  # folds backwards into the fuselage
		else:
			axis = Vector3.BACK
			ang = PI / 2.0 if wpos.x < 0.0 else -PI / 2.0  # folds inwards into the wing root
		var r_oleo := 0.075 if not nose else 0.06
		# Trunnion (hinge block) and upper oleo cylinder.
		var trun := CylinderMesh.new()
		trun.top_radius = r_oleo * 1.1
		trun.bottom_radius = r_oleo * 1.1
		trun.height = 0.22
		trun.radial_segments = fr
		var tr := _add("Trunnion", trun, pivot, "metal")
		tr.rotation_degrees = Vector3(90, 0, 0) if not nose else Vector3(0, 0, 90)
		var upper := MB.tube_var(PackedVector3Array([Vector3(0, 0.05, 0), Vector3(0, -length * 0.1, 0), Vector3(0, -length * 0.5, 0), Vector3(0, -length * 0.55, 0)]), PackedFloat32Array([r_oleo, r_oleo, r_oleo, r_oleo * 1.15]), fr)
		_add("Oleo", upper.commit(true), pivot, "metal")
		# Drag brace from the leg back up into the wing / fuselage, plus actuator.
		var brace_end := Vector3(0, 0.0, 0.45) if not nose else Vector3(0, 0.0, 0.5)
		_add("DragBrace", MB.tube(PackedVector3Array([Vector3(0, -length * 0.45, 0.02), brace_end]), 0.025, fr).commit(true), pivot, "metal")
		_add("Actuator", MB.tube_var(PackedVector3Array([Vector3(-side * 0.05 if not nose else 0.05, -length * 0.3, 0.0), Vector3(-side * 0.08 if not nose else 0.06, -0.02, -0.25)]), PackedFloat32Array([0.018, 0.026]), fr).commit(true), pivot, "chrome")
		var bl := -side if not nose else 1.0
		_add("BrakeLine", MB.tube(PackedVector3Array([Vector3(bl * 0.06, 0.0, -0.04), Vector3(bl * 0.08, -length * 0.5, -0.04), Vector3(bl * 0.07, -length * 0.85, -0.03)]), 0.006, 4).commit(true), pivot, "dark")
		# Gear door on the leg: lies flush with the skin when retracted.
		var door := BoxMesh.new()
		door.size = Vector3(0.022, length * 0.82, radius * 1.35) if not nose else Vector3(radius * 1.4, length * 0.62, 0.022)
		var d := _add("Door", door, pivot, "secondary")
		if nose:
			d.position = Vector3(0, -length * 0.31, -0.1)
		else:
			# Sits flush under the wing when folded: offset = hinge height above the
			# lower skin halfway along the leg, tilted to follow the dihedral.
			var mid_x := absf(wpos.x) - length * 0.41
			var ms: Array = _wing_section((mid_x - WING_ROOT_X) / (WING_TIP_X - WING_ROOT_X), side)
			var lower := _wing_surface(ms, clampf((wpos.z - float((ms[0] as Vector3).z)) / float(ms[1]), 0.0, 1.0), 0.02, false).y
			d.position = Vector3(side * (pivot_y - lower + 0.012), -length * 0.41, 0)
			d.rotation_degrees = Vector3(0, 0, side * DIHEDRAL)
		# Slider: piston + fork + wheel, moves up with suspension compression.
		var slider := _node("Slider", Vector3.ZERO, pivot)
		var piston := PackedVector3Array([Vector3(0, -length * 0.5, 0), Vector3(0, -length + radius * 0.9, 0)])
		_add("Piston", MB.tube(piston, r_oleo * 0.68, fr).commit(true), slider, "chrome")
		# Torque links (scissor) in front of the oleo.
		var tz := 0.09 if not nose else -0.08
		var mid := Vector3(0, -length * 0.62, tz * 1.6)
		_add("TorqueLinkUpper", MB.tube(PackedVector3Array([Vector3(0, -length * 0.53, tz * 0.6), mid]), 0.014, 6).commit(true), slider, "metal")
		_add("TorqueLinkLower", MB.tube(PackedVector3Array([mid, Vector3(0, -length + radius * 0.95, tz * 0.6)]), 0.014, 6).commit(true), slider, "metal")
		# Axle fork: single-sided on the mains (outboard), yoke on the nose.
		var forks := [-1.0, 1.0] if nose else [-side]  # inboard, so it tucks up into the wing
		var wheel_w := radius * 0.62
		for fx in forks:
			var fork := MB.tube_var(PackedVector3Array([Vector3(0, -length + radius * 0.9, 0), Vector3(fx * (wheel_w * 0.5 + 0.035), -length + radius * 0.5, 0), Vector3(fx * (wheel_w * 0.5 + 0.035), -length, 0)]), PackedFloat32Array([0.03, 0.025, 0.028]), fr)
			_add("Fork", fork.commit(true), slider, "metal")
		# Wheel: treaded tyre, hub with bolts, brake disc and calliper (mains).
		var wheel := _node("Wheel", Vector3(0, -length, 0), slider)
		_add("Tyre", _tyre_mesh(radius, wheel_w, seg), wheel, "tyre")
		_add("Hub", _hub_mesh(radius, wheel_w, seg), wheel, "metal")
		for k in (6 if micro else 0):
			var a := TAU * k / 6.0
			var bolt := _add("HubBolt", _sphere(0.012, 8), wheel, "chrome")
			bolt.position = Vector3(wheel_w * 0.28, cos(a) * radius * 0.2, sin(a) * radius * 0.2)
		var valve := _add("Valve", _sphere(0.01, 6), wheel, "chrome")
		valve.position = Vector3(-wheel_w * 0.3, radius * 0.45, 0)
		if not nose:
			var disc := MB.lathe(PackedVector2Array([Vector2(radius * 0.2, -0.008), Vector2(radius * 0.48, -0.008), Vector2(radius * 0.48, 0.008), Vector2(radius * 0.2, 0.008)]), maxi(seg / 2, 16), 0, true)
			var dm := _add("BrakeDisc", disc.commit(true), wheel, "brake")
			dm.position = Vector3(-side * wheel_w * 0.42, 0, 0)
			var cal := BoxMesh.new()
			cal.size = Vector3(0.05, 0.09, 0.07)
			var cm := _add("Calliper", cal, slider, "dark")
			cm.position = Vector3(-side * wheel_w * 0.44, -length + radius * 0.4, -0.05)
		_gear.append({"pivot": pivot, "slider": slider, "wheel": wheel, "axis": axis, "angle": ang, "nose": nose})
	# Nose gear doors: two clamshell doors under the nose, hinged along the belly.
	var nose_w: Dictionary = spec.wheels[0]
	var nz: float = nose_w.pos.z
	for side in [-1.0, 1.0]:
		var hinge_z: float = nz + 0.55
		var hx: float = side * 0.17
		var hp := _node("NoseDoor", Vector3(hx, fus_y(hx, hinge_z, false) - 0.007, hinge_z))
		var door := _belly_panel(side, nz - 0.08, nz + 1.25, 0.0, 0.17, hp.position, 0.007)
		_add("NoseDoorMesh", door, hp, "primary")
		_gear_doors.append({"pivot": hp, "axis": Vector3.BACK, "angle": side * deg_to_rad(80.0)})
	# Nose wheel bay: dark slot between the doors.
	_add("NoseWell", _belly_panel(1.0, nz - 0.06, nz + 1.23, -0.165, 0.165, Vector3.ZERO, 0.002), null, "interior_dark")


## Curved panel that follows the fuselage belly between x0..x1 (times side) and z0..z1.
## Vertices are relative to `origin`; `outset` lifts it off the skin (metres, + = outside).
func _belly_panel(side: float, z0: float, z1: float, x0: float, x1: float, origin: Vector3, outset := 0.006) -> ArrayMesh:
	var mb := MB.new()
	mb.uv_offset = origin
	var cols := 4
	var rows := 8
	var ids := []
	for k in rows + 1:
		var z := lerpf(z0, z1, float(k) / rows)
		var ring := PackedVector3Array()
		for c in cols + 1:
			var x := side * lerpf(x0, x1, float(c) / cols)
			ring.append(Vector3(x, fus_y(x, z, false) - outset, z) - origin)
		ids.append(mb.add_ring(ring))
	for k in rows:
		for c in cols:
			mb.quad(ids[k] + c, ids[k] + c + 1, ids[k + 1] + c + 1, ids[k + 1] + c)
	var m := mb.commit(false)
	# Belly panels are seen from below: make sure they face down.
	var arr := m.surface_get_arrays(0)
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	if nrm.size() > 0 and nrm[nrm.size() / 2].y > 0.0:
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for i in range(0, idx.size(), 3):
			var t := idx[i + 1]
			idx[i + 1] = idx[i + 2]
			idx[i + 2] = t
		for i in nrm.size():
			nrm[i] = -nrm[i]
		arr[Mesh.ARRAY_INDEX] = idx
		arr[Mesh.ARRAY_NORMAL] = nrm
		m = ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


# ---- small details

func _build_details(seg: int) -> void:
	var fr := maxi(seg / 6, 4)
	# Exhaust stacks, 6 per side: flattened fishtail pipes with a glowing throat.
	for side in [-1.0, 1.0]:
		for k in 6:
			var z := -3.95 + k * 0.24
			var s := _fus_at(z)
			var x: float = side * (float(s[1]) - 0.03)
			var stack := PackedVector3Array([Vector3(x - side * 0.02, 0.22, z - 0.02), Vector3(x + side * 0.05, 0.215, z + 0.02), Vector3(x + side * 0.1, 0.2, z + 0.09)])
			_add("Exhaust", MB.tube_var(stack, PackedFloat32Array([0.045, 0.045, 0.05]), fr, Vector2(1.0, 0.65)).commit(true), null, "exhaust")
			var disc := CylinderMesh.new()
			disc.top_radius = 0.036
			disc.bottom_radius = 0.036
			disc.height = 0.004
			disc.radial_segments = 8
			disc.rings = 0
			var glow := _add("ExhaustGlow", disc, null, "exhaust_glow")
			glow.position = Vector3(x + side * 0.1, 0.2, z + 0.093)
			glow.rotation_degrees = Vector3(90, 0, 0)
			glow.scale = Vector3(1.0, 1.0, 0.6)
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	_beacon_low = _add("BeaconTop", _sphere(0.045, 12), null, "light_red")
	_beacon_low.position = Vector3(0, 2.08, 4.75)
	# Clear lens domes over the nav lights.
	for lp in [red.position, green.position]:
		var lens := _add("NavLens", _sphere(0.075, 16), null, "lens")
		lens.position = lp + Vector3(0, 0, 0.08)
		lens.scale = Vector3(1.0, 0.8, 2.2)
	# VHF blade antennas (top and belly) and a GPS puck behind the canopy.
	for spec_a in [[Vector3(0, 0.7, 2.3), 1.0], [Vector3(0, -0.72, 1.6), -1.0]]:
		var base: Vector3 = spec_a[0]
		var dir: float = spec_a[1]
		var bsecs := []
		for k in 3:
			var u := float(k) / 2.0
			bsecs.append([base + Vector3(0, dir * u * 0.28, u * 0.16), lerpf(0.22, 0.08, u), 0.12])
		var ab = _airfoil_mesh(bsecs, 0.0, 1.0, 0.0, 5, Vector3.RIGHT)
		_add("BladeAntenna", ab.commit(true), null, "dark")
	var gps := CylinderMesh.new()
	gps.top_radius = 0.05
	gps.bottom_radius = 0.065
	gps.height = 0.03
	gps.radial_segments = 16
	var gp := _add("GPS", gps, null, "secondary")
	gp.position = Vector3(0, fus_y(0, 2.9, true) + 0.01, 2.9)


func _build_engine_details(seg: int) -> void:
	var fr := maxi(seg / 6, 5)
	# Spinner backplate ring and blade root cuffs.
	var bp := MB.lathe(PackedVector2Array([Vector2(0.0, 0.16), Vector2(0.4, 0.16), Vector2(0.41, 0.12), Vector2(0.395, 0.1), Vector2(0.0, 0.1)]), maxi(seg / 2, 12), 2)
	_add("Backplate", bp.commit(true), _prop, "metal")
	for b in 3:
		var holder: Node3D = _prop_blades.get_child(b)
		var cuff := MB.tube_var(PackedVector3Array([Vector3(0, 0.22, 0), Vector3(0, 0.33, 0), Vector3(0, 0.42, 0)]), PackedFloat32Array([0.07, 0.065, 0.035]), fr, Vector2(1.6, 0.7))
		var cm := _add("BladeCuff", cuff.commit(true), holder, "prop")
		cm.rotation_degrees = Vector3(0, 55.0, 0)
	# Cowl flaps: a row of hinged plates round the lower rear of the cowling.
	var cz := -2.62
	var cs := _fus_at(cz)
	var count := 10
	for k in count:
		var a := lerpf(PI * 1.12, PI * 1.88, (k + 0.5) / count)  # lower half
		var x: float = cos(a) * float(cs[1])
		var y: float = fus_y(x, cz, false)
		var hinge := _node("CowlFlap", Vector3(x, y, cz))
		var tangent := Vector3(-sin(a), cos(a), 0).normalized()
		var outward := Vector3(cos(a), sin(a), 0).normalized()
		hinge.basis = Basis(tangent, outward, Vector3.BACK).orthonormalized()
		var plate := BoxMesh.new()
		plate.size = Vector3(0.2, 0.012, 0.2)
		var pm := _add("Plate", plate, hinge, "primary")
		pm.position = Vector3(0, 0.0, 0.1)
		_cowl_flaps.append(hinge)
	# Carburettor air scoop on top of the cowling.
	var secs := []
	for k in 4:
		var u := float(k) / 3.0
		var z := lerpf(-4.1, -3.35, u)
		var top := fus_y(0, z, true)
		secs.append([z, lerpf(0.13, 0.05, u), top + lerpf(0.09, 0.012, u), top - 0.05])
	var mb := MB.new()
	var ids := []
	var n := maxi(seg / 3, 8)
	for sct in secs:
		ids.append(mb.add_ring(MB.section(sct[0], sct[1], sct[2], sct[3], (sct[2] + sct[3]) * 0.5, n, 3.0)))
	for k in ids.size() - 1:
		mb.bridge(ids[k], ids[k + 1], n)
	mb.cap(ids[ids.size() - 1], n, Vector3(0, secs[3][2] - 0.02, secs[3][0]), false)
	_add("CarbScoop", mb.commit(false), null, "primary")
	var mouth := CylinderMesh.new()
	mouth.top_radius = 0.1
	mouth.bottom_radius = 0.1
	mouth.height = 0.01
	mouth.radial_segments = n
	var mo := _add("CarbMouth", mouth, null, "interior_dark")
	mo.position = Vector3(0, (secs[0][2] + secs[0][3]) * 0.5 + 0.01, -4.105)
	mo.rotation_degrees = Vector3(90, 0, 0)
	mo.scale = Vector3(1.1, 1.0, 0.5)
	# Cowling fasteners (Dzus) along the cowl panel line.
	for side in [-1.0, 1.0]:
		for k in (7 if micro else 0):
			var z := lerpf(-4.2, -2.75, float(k) / 6.0)
			var x: float = side * (float(_fus_at(z)[1]) * 0.75)
			var fz := _add("Fastener", _sphere(0.012, 8), null, "chrome")
			fz.position = Vector3(x, fus_y(x, z, true) - 0.006, z)
			fz.scale = Vector3(1.0, 0.4, 1.0)
	# Oil cooler mesh inside the belly scoop mouth.
	var grille := BoxMesh.new()
	grille.size = Vector3(0.42, 0.18, 0.02)
	var g := _add("OilCooler", grille, null, "metal")
	g.position = Vector3(0, _fus_at(-0.1)[3] - 0.08, -0.12)


func _build_markings() -> void:
	# Registration on both sides of the fin, and on top of the right wing / under the left.
	for side in [-1.0, 1.0]:
		var lbl := Label3D.new()
		lbl.name = "Registration"
		lbl.text = registration
		lbl.font_size = 96
		lbl.pixel_size = 0.0028
		lbl.outline_size = 0
		lbl.modulate = Color(0.08, 0.08, 0.1)
		lbl.double_sided = false
		lbl.shaded = true
		lbl.position = Vector3(side * 0.085, 1.05, 4.3)
		lbl.rotation_degrees = Vector3(0, side * 90.0, 0)
		add_child(lbl)
	var wing := Label3D.new()
	wing.name = "WingRegistration"
	wing.text = registration
	wing.font_size = 128
	wing.pixel_size = 0.005
	wing.modulate = Color(0.1, 0.1, 0.12)
	wing.double_sided = false
	wing.shaded = true
	var ws: Array = _wing_section(0.6, 1.0)
	wing.position = _wing_surface(ws, 0.35, 0.02, true) + Vector3(0, 0.006, 0)
	wing.rotation_degrees = Vector3(-90, 0, 0)
	add_child(wing)
	# Stencils: NO STEP on the flaps, a red arrow and RESCUE by the canopy.
	for side in [-1.0, 1.0]:
		var fl: Array = _surfaces["FlapL" if side < 0.0 else "FlapR"]
		var fp: Node3D = fl[0]
		var ns := Label3D.new()
		ns.text = "NO STEP"
		ns.font_size = 48
		ns.pixel_size = 0.0018
		ns.modulate = Color(0.1, 0.1, 0.1)
		ns.double_sided = false
		ns.shaded = true
		var fsec: Array = _wing_section(0.22, side)
		ns.position = _wing_surface(fsec, 0.84, 0.02, true) + Vector3(0, 0.014, 0) - fp.position
		ns.rotation_degrees = Vector3(-90, 0, 0)
		fp.add_child(ns)
		var rescue := Label3D.new()
		rescue.text = "RESCUE  >"
		rescue.font_size = 48
		rescue.pixel_size = 0.0016
		rescue.modulate = Color(0.95, 0.85, 0.1)
		rescue.double_sided = false
		rescue.shaded = true
		var z := 1.45
		var x := float(_fus_at(z)[1]) + 0.012
		rescue.position = Vector3(side * x, 0.1, z)
		rescue.rotation_degrees = Vector3(0, side * 90.0, 0)
		add_child(rescue)
	# Small labels only render up close.
	for l in find_children("*", "Label3D", true, false):
		var lb := l as Label3D
		lb.visibility_range_end = 40.0 if lb.font_size <= 48 else 250.0
	# National roundels (decals: Forward+ and Mobile renderers).
	var tex := _roundel_texture()
	for spec_d in [[Vector3(0.62, 0.05, 2.3), Vector3(0, 90, 0), 0.62], [Vector3(-0.62, 0.05, 2.3), Vector3(0, -90, 0), 0.62],
			[Vector3(-4.3, -0.05, 0.12), Vector3(0, 0, 0), 0.72]]:
		var dc := Decal.new()
		dc.name = "Roundel"
		dc.texture_albedo = tex
		var sz: float = spec_d[2]
		dc.size = Vector3(sz, 0.5, sz)
		dc.position = spec_d[0]
		dc.rotation_degrees = spec_d[1]
		if absf((spec_d[0] as Vector3).x) < 1.0:
			# side roundels: project sideways onto the fuselage
			dc.rotation_degrees = Vector3(0, 0, -90.0 * signf((spec_d[0] as Vector3).x))
			dc.size = Vector3(sz, 0.3, sz)
		dc.upper_fade = 0.0
		dc.lower_fade = 0.0
		dc.normal_fade = 0.4
		dc.cull_mask = 1
		add_child(dc)


static var _roundel_cache: ImageTexture


## TurnFighter roundel (navy, white and orange rings): drawn once into an image.
func _roundel_texture() -> ImageTexture:
	if _roundel_cache:
		return _roundel_cache
	var size := 128
	var img := Image.create(size, size, true, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	for y in size:
		for x in size:
			var d := (Vector2(x + 0.5, y + 0.5) - c).length() / (size * 0.5)
			var col := Color(0, 0, 0, 0)
			if d < 0.98:
				col = Color(0.08, 0.14, 0.38)
			if d < 0.68:
				col = Color(0.97, 0.97, 0.95)
			if d < 0.36:
				col = Color(1.0, 0.45, 0.08)
			if d < 0.98 and d > 0.94:
				col = col.darkened(0.25)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	_roundel_cache = ImageTexture.create_from_image(img)
	return _roundel_cache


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
	var power := 0.6
	var trim_v := 0.0
	var throttle := 0.6
	var ias := 60.0
	var g_load := 1.0
	var buffet := 0.0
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
		power = plane.power
		trim_v = plane.trim
		throttle = plane.throttle
		ias = plane.ias
		g_load = plane.g_load
		buffet = (1.0 if plane.stalled else 0.5) if plane.stall_warning else 0.0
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
	# Gear: doors open first (0-15 %), then the legs swing down.
	var door_open := smoothstep(0.0, 0.15, gear)
	for dd in _gear_doors:
		(dd.pivot as Node3D).basis = Basis(dd.axis as Vector3, float(dd.angle) * door_open)
	for i in _gear.size():
		var g: Dictionary = _gear[i]
		var fold := 1.0 - smoothstep(0.15, 1.0, gear)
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
	# Trim tabs move opposite to the trim setting.
	for t in _trim_tabs:
		(t as Node3D).basis = Basis(Vector3.RIGHT, trim_v * deg_to_rad(15.0))
	# Cowl flaps open at low speed and high power (engine cooling).
	var cowl := clampf((1.0 - ias / 55.0) * 0.6 + power * 0.25, 0.0, 1.0) * deg_to_rad(22.0)
	_apply_cowl(cowl)
	# Exhaust glow follows engine power; landing light with the gear down.
	var eg: StandardMaterial3D = _mats["exhaust_glow"]
	eg.emission_energy_multiplier = 0.05 + power * power * 3.0 if rpm > 300.0 else 0.0
	if _landing_light:
		var on := gear > 0.95
		_landing_light.visible = on
		_landing_bulb.visible = on
	# Cockpit: stick, pedals, throttle, trim wheel and the pilot's pose.
	if _cockpit:
		_cockpit.pose(elev, ail, rud, throttle, trim_v, delta, g_load, buffet)
	# Engine vibration (strongest at idle, smooth at cruise) plus stall buffet.
	if plane and rpm > 100.0:
		var rough := 0.0025 * clampf(1.4 - rpm / 2000.0, 0.15, 1.0) + 0.012 * buffet
		position = Vector3(sin(_time * 71.0) * rough, sin(_time * 57.0 + 0.7) * rough, 0.0)
		rotation.z = sin(_time * 63.0 + 2.1) * rough * 0.4
	elif plane:
		position = Vector3.ZERO
		rotation.z = 0.0
	# Lights
	if _beacon:
		_beacon.visible = fmod(_time, 1.2) < 0.15
		_beacon_low.visible = fmod(_time + 0.6, 1.2) < 0.15
	for s in _strobes:
		s.visible = fmod(_time + 0.6, 1.5) < 0.06


var _cowl_base := []


func _apply_cowl(angle: float) -> void:
	if _cowl_base.size() != _cowl_flaps.size():
		_cowl_base.clear()
		for cf in _cowl_flaps:
			_cowl_base.append((cf as Node3D).basis)
	for i in _cowl_flaps.size():
		var b: Basis = _cowl_base[i]
		# hinge runs along the plate's local X (tangent to the cowling)
		(_cowl_flaps[i] as Node3D).basis = b * Basis(Vector3.RIGHT, -angle)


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
