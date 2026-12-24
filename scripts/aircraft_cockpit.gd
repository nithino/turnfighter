extends RefCounted
## Cockpit interior and pilot for aircraft_model.gd.
##
## Interior: tub with frames and stringers, floor, bucket seat with harness,
## live instrument panel (the 2D gauges drawn into a SubViewport and shown on
## the 3D panel, with real bezels and glass on top), glare shield with a wet
## compass, side consoles with throttle quadrant, trim wheel, radio stack and
## circuit breakers, control stick and rudder pedals that move with the controls.
##
## Pilot: helmet with visor and visor housing, oxygen mask and hose, ear cups,
## flight suit with life vest and harness, gloved hands on stick and throttle,
## boots on the pedals. Arms and legs follow the controls with simple two-bone
## IK, and the head looks into turns.

const MB := preload("res://scripts/mesh_builder.gd")
const GaugePanel := preload("res://scripts/gauge_panel.gd")

## Cockpit opening in the fuselage (aircraft space).
const OPEN_Z0 := 0.08
const OPEN_Z1 := 1.72
const OPEN_HALF_W := 0.47
const OPEN_Y := 0.42

const FLOOR_Y := -0.16
const PANEL_Z := 0.17
const PANEL_W := 0.84
const PANEL_H := 0.345
const PANEL_Y := 0.53        ## panel centre height
const PANEL_TILT := -16.0    ## degrees, top leans away from the pilot

const STICK_BASE := Vector3(0.0, FLOOR_Y + 0.04, 0.6)
const STICK_LEN := 0.52
const PEDAL_Z := 0.12
const PEDAL_Y := FLOOR_Y + 0.12
const THROTTLE_PIVOT := Vector3(-0.47, 0.2, 0.78)

const SHOULDER_Y := 0.79
const SHOULDER_Z := 0.93
const HIP_Y := 0.29
const HIP_Z := 1.0
const UPPER_ARM := 0.31
const FOREARM := 0.3
const THIGH := 0.47
const SHIN := 0.47

var m  ## aircraft_model.gd
var live := false            ## true = live gauges (only for the player's plane)

var root: Node3D
var pilot: Node3D
var head: Node3D
var _stick: Node3D
var _pedals := []            ## [left, right] Node3D
var _throttle: Node3D
var _trim_wheel: Node3D
var _arms := []              ## per side: {upper, fore, hand, shoulder}
var _legs := []              ## per side: {thigh, shin, boot, hip}
var _viewport: SubViewport
var _gauges: Control
var _torso: Node3D
var _time := 0.0
var _g_smooth := 1.0
var _head_yaw := 0.0
var _head_pitch := 0.0


func _init(model) -> void:
	m = model


static func in_opening(v: Vector3) -> bool:
	return v.z > OPEN_Z0 and v.z < OPEN_Z1 and v.y > OPEN_Y and absf(v.x) < OPEN_HALF_W


func build(seg: int) -> void:
	root = m._node("Cockpit", Vector3.ZERO)
	_build_tub(seg)
	_build_panel(seg)
	_build_consoles(seg)
	_build_controls(seg)
	_build_seat(seg)
	_build_pilot(seg)
	# Interior parts are only seen up close; the pilot is visible a bit further.
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var g := mi as GeometryInstance3D
		if pilot.is_ancestor_of(g):
			g.visibility_range_end = 300.0
		else:
			g.visibility_range_end = 90.0
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ---------------------------------------------------------------- tub

func _build_tub(seg: int) -> void:
	# Inner skin: the fuselage cross-section shrunk inwards, faces pointing inside.
	var n := maxi(seg, 12)
	var mb := MB.new()
	var ids := []
	var zs := []
	var rings := maxi(seg / 4, 6)
	for k in rings + 1:
		zs.append(lerpf(0.04, 1.62, float(k) / rings))
	for z in zs:
		var s: Array = m._fus_at(z)
		var ring := MB.section(z, s[1] - 0.05, s[2] - 0.045, maxf(s[3] + 0.05, FLOOR_Y - 0.25), s[4], n)
		ids.append(mb.add_ring(ring))
	for k in ids.size() - 1:
		for i in n:
			var j := (i + 1) % n
			var a: int = ids[k] + i
			var b: int = ids[k] + j
			var c: int = ids[k + 1] + j
			var d: int = ids[k + 1] + i
			if in_opening(mb.verts[a]) and in_opening(mb.verts[b]) and in_opening(mb.verts[c]) and in_opening(mb.verts[d]):
				continue
			mb.quad(a, d, c, b)  # reversed: visible from inside
	m._add("CockpitTub", mb.commit(false), root, "interior")
	# Front bulkhead (behind the panel) and rear bulkhead (behind the seat).
	for z in [0.04, 1.62]:
		var s: Array = m._fus_at(z)
		var bh := MB.new()
		var ring := MB.section(z, s[1] - 0.05, minf(s[2] - 0.045, OPEN_Y + 0.12), maxf(s[3] + 0.05, FLOOR_Y - 0.25), s[4], n)
		var r := bh.add_ring(ring)
		bh.cap(r, n, Vector3(0, s[4], z), z < 1.0)
		m._add("Bulkhead", bh.commit(false), root, "interior_dark")
	# Floor with a raised centre channel for the control runs.
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(0.9, 0.02, 1.5)
	var f: MeshInstance3D = m._add("Floor", floor_mesh, root, "interior_dark")
	f.position = Vector3(0, FLOOR_Y, 0.82)
	var chan := BoxMesh.new()
	chan.size = Vector3(0.16, 0.06, 1.2)
	var ch: MeshInstance3D = m._add("Channel", chan, root, "interior")
	ch.position = Vector3(0, FLOOR_Y + 0.03, 0.9)
	# Frames (ribs) and stringers along the sidewalls.
	var fr := maxi(seg / 8, 4)
	for z in [0.55, 0.95, 1.35]:
		var s: Array = m._fus_at(z)
		var arc := PackedVector3Array()
		for k in 9:
			var a := lerpf(0.12, PI - 0.12, float(k) / 8.0)
			var x: float = cos(a) * (s[1] - 0.08)
			var y: float = OPEN_Y - 0.08 - sin(a) * (OPEN_Y - FLOOR_Y) * 0.85
			arc.append(Vector3(x, y, z))
		m._add("Frame", MB.tube(arc, 0.014, fr).commit(true), root, "interior")
	for side in [-1.0, 1.0]:
		for y in [0.05, 0.3]:
			var path := PackedVector3Array()
			for k in 5:
				var z := lerpf(0.1, 1.55, float(k) / 4.0)
				var s: Array = m._fus_at(z)
				path.append(Vector3(side * (float(s[1]) - 0.07), y, z))
			m._add("Stringer", MB.tube(path, 0.01, fr).commit(true), root, "interior")
	# Padded coaming around the cockpit opening.
	var loop := PackedVector3Array()
	var steps := 24
	for k in steps + 1:
		var u := float(k) / steps
		var z := lerpf(OPEN_Z0 + 0.06, OPEN_Z1 - 0.04, u)
		loop.append(Vector3(OPEN_HALF_W + 0.02, m.fus_y(OPEN_HALF_W + 0.02, z, true) + 0.005, z))
	for k in range(steps, -1, -1):
		var p := loop[k]
		loop.append(Vector3(-p.x, p.y, p.z))
	loop.append(loop[0])
	m._add("Coaming", MB.tube(loop, 0.03, fr).commit(true), root, "leather")


# ---------------------------------------------------------------- panel

func _panel_basis() -> Basis:
	return Basis(Vector3.RIGHT, deg_to_rad(PANEL_TILT))


## Point on the panel face (u, v in metres from the centre, +v up) in aircraft space.
func _panel_point(u: float, v: float, out := 0.0) -> Vector3:
	var b := _panel_basis()
	return Vector3(0, PANEL_Y, PANEL_Z) + b * Vector3(u, v, out)


func _build_panel(seg: int) -> void:
	var b := _panel_basis()
	var holder: Node3D = m._node("InstrumentPanel", Vector3(0, PANEL_Y, PANEL_Z), root)
	holder.basis = b
	# Backing plate
	var plate := BoxMesh.new()
	plate.size = Vector3(PANEL_W + 0.04, PANEL_H + 0.04, 0.03)
	var pl: MeshInstance3D = m._add("PanelPlate", plate, holder, "interior_dark")
	pl.position = Vector3(0, 0, -0.016)
	# Gauge face: live SubViewport or a static dark face for traffic planes.
	var quad := QuadMesh.new()
	quad.size = Vector2(PANEL_W, PANEL_H)
	var face: MeshInstance3D = m._add("PanelFace", quad, holder)
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.7
	if live:
		_viewport = SubViewport.new()
		_viewport.size = GaugePanel.COCKPIT_SIZE
		_viewport.transparent_bg = false
		_viewport.disable_3d = true
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_gauges = GaugePanel.new()
		_gauges.cockpit_layout = true
		_gauges.plane = m.plane
		_gauges.size = Vector2(GaugePanel.COCKPIT_SIZE)
		_viewport.add_child(_gauges)
		holder.add_child(_viewport)
		mat.albedo_texture = _viewport.get_texture()
		# A little self-illumination so the gauges stay readable in shadow.
		mat.emission_enabled = true
		mat.emission_texture = _viewport.get_texture()
		mat.emission = Color(1, 1, 1)
		mat.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY  # adding would wash the panel out to white
		mat.emission_energy_multiplier = 0.6
		mat.metallic_specular = 0.15
	else:
		mat.albedo_color = GaugePanel.COCKPIT_PANEL
	face.material_override = mat
	# 3D bezels and glass over each gauge.
	var slots := GaugePanel.cockpit_slots()
	var px := PANEL_W / float(GaugePanel.COCKPIT_SIZE.x)
	var r: float = slots.r * px
	var n := maxi(seg, 12)
	var bezel_prof := PackedVector2Array([
		Vector2(r * 0.97, 0.0), Vector2(r * 1.02, 0.008), Vector2(r * 1.1, 0.012),
		Vector2(r * 1.16, 0.006), Vector2(r * 1.17, -0.002), Vector2(r * 0.97, -0.002)])
	var bezel_mesh: ArrayMesh = MB.lathe(bezel_prof, n, 2, true).commit(true)
	var glass := CylinderMesh.new()
	glass.top_radius = r
	glass.bottom_radius = r
	glass.height = 0.002
	glass.radial_segments = n
	glass.rings = 1
	for c in slots.centres:
		var cc: Vector2 = c
		var pos := Vector3((cc.x - GaugePanel.COCKPIT_SIZE.x * 0.5) * px, (GaugePanel.COCKPIT_SIZE.y * 0.5 - cc.y) * px, 0.0)
		var bz: MeshInstance3D = m._add("Bezel", bezel_mesh, holder, "bezel")
		bz.position = pos
		var gl: MeshInstance3D = m._add("GaugeGlass", glass, holder, "gauge_glass")
		gl.position = pos + Vector3(0, 0, 0.006)
		gl.rotation_degrees = Vector3(90, 0, 0)
		# Mounting screws
		for k in (4 if m.micro else 0):
			var a := TAU * (k + 0.5) / 4.0
			var sc: MeshInstance3D = m._add("Screw", m._sphere(0.004, 8), holder, "metal")
			sc.position = pos + Vector3(cos(a), sin(a), 0) * r * 1.13 + Vector3(0, 0, 0.008)
	# Switch row along the bottom, with guards for the important ones.
	for k in (8 if m.micro else 0):
		var sx := lerpf(-0.36, 0.0, float(k) / 7.0)
		var base := CylinderMesh.new()
		base.top_radius = 0.008
		base.bottom_radius = 0.008
		base.height = 0.01
		base.radial_segments = 8
		var sb: MeshInstance3D = m._add("SwitchBase", base, holder, "metal")
		sb.position = Vector3(sx, -PANEL_H * 0.5 - 0.005, 0.005)
		sb.rotation_degrees = Vector3(90, 0, 0)
		var tog := PackedVector3Array([Vector3(sx, -PANEL_H * 0.5 - 0.005, 0.008), Vector3(sx, -PANEL_H * 0.5 + 0.005, 0.03)])
		m._add("Toggle", MB.tube(tog, 0.003, 5).commit(true), holder, "chrome")
	# Glare shield: padded hood over the panel.
	var gs := MB.new()
	var gn := maxi(seg / 3, 8)
	var gids := []
	for k in 4:
		var u := float(k) / 3.0
		var z := lerpf(PANEL_Z - 0.12, PANEL_Z + 0.05, u)
		var ring := PackedVector3Array()
		for i in gn + 1:
			var a := float(i) / gn * PI
			var top := PANEL_Y + PANEL_H * 0.5 + 0.0 + 0.03 * sin(a) * (1.0 - 0.6 * u)
			ring.append(Vector3(cos(a) * (PANEL_W * 0.5 + 0.06), top, z))
		gids.append(gs.add_ring(ring))
	for k in 3:
		gs.bridge(gids[k], gids[k + 1], gn + 1, false)
	var gsm: ArrayMesh = gs.commit(false)
	m._add("GlareShield", gsm, root, "interior_dark")
	var lip := PackedVector3Array()
	for i in gn + 1:
		var a := float(i) / gn * PI
		lip.append(Vector3(cos(a) * (PANEL_W * 0.5 + 0.06), PANEL_Y + PANEL_H * 0.5 + 0.012 * sin(a), PANEL_Z + 0.05))
	m._add("GlareLip", MB.tube(lip, 0.014, 6).commit(true), root, "rubber")
	# Wet compass on top of the glare shield.
	var comp: MeshInstance3D = m._add("Compass", m._sphere(0.035, seg), root, "interior_dark")
	comp.position = Vector3(0.0, PANEL_Y + PANEL_H * 0.5 + 0.05, PANEL_Z - 0.04)
	comp.scale = Vector3(1.0, 0.8, 1.0)
	var cw: MeshInstance3D = m._add("CompassWindow", m._sphere(0.026, seg), root, "gauge_glass")
	cw.position = comp.position + Vector3(0, 0, 0.016)


# ---------------------------------------------------------------- consoles

func _build_consoles(seg: int) -> void:
	for side in [-1.0, 1.0]:
		var con := BoxMesh.new()
		con.size = Vector3(0.13, 0.04, 0.75)
		var c: MeshInstance3D = m._add("Console", con, root, "interior_dark")
		c.position = Vector3(side * 0.5, 0.14, 0.92)
		var wall := BoxMesh.new()
		wall.size = Vector3(0.02, 0.3, 0.75)
		var w: MeshInstance3D = m._add("ConsoleSide", wall, root, "interior")
		w.position = Vector3(side * 0.435, 0.0, 0.92)
	# Left: throttle quadrant with throttle, propeller and mixture levers.
	var quad := BoxMesh.new()
	quad.size = Vector3(0.06, 0.08, 0.3)
	var q: MeshInstance3D = m._add("ThrottleQuadrant", quad, root, "interior")
	q.position = THROTTLE_PIVOT + Vector3(0.01, 0.0, 0.02)
	_throttle = m._node("Throttle", THROTTLE_PIVOT, root)
	m._add("ThrottleLever", MB.tube(PackedVector3Array([Vector3.ZERO, Vector3(0, 0.17, 0)]), 0.008, 6).commit(true), _throttle, "chrome")
	var knob: MeshInstance3D = m._add("ThrottleKnob", m._sphere(0.025, seg), _throttle, "interior_dark")
	knob.position = Vector3(0, 0.18, 0)
	knob.scale = Vector3(0.9, 1.0, 1.4)
	for k in 2:
		var lever: Node3D = m._node("Lever%d" % k, THROTTLE_PIVOT + Vector3(0.022 * (k + 1), 0, 0.02), root)
		lever.rotation_degrees = Vector3(-25, 0, 0)
		m._add("Lever", MB.tube(PackedVector3Array([Vector3.ZERO, Vector3(0, 0.12, 0)]), 0.005, 5).commit(true), lever, "chrome")
		var kb: MeshInstance3D = m._add("LeverKnob", m._sphere(0.012, 12), lever, "prop_tip" if k == 0 else "light_red_dim")
		kb.position = Vector3(0, 0.125, 0)
	# Elevator trim wheel beside the quadrant.
	_trim_wheel = m._node("TrimWheel", Vector3(-0.42, 0.16, 1.1), root)
	var tw := CylinderMesh.new()
	tw.top_radius = 0.07
	tw.bottom_radius = 0.07
	tw.height = 0.018
	tw.radial_segments = maxi(seg / 2, 12)
	var twi: MeshInstance3D = m._add("Wheel", tw, _trim_wheel, "interior_dark")
	twi.rotation_degrees = Vector3(0, 0, 90)
	# Right: radio stack and circuit breaker rows.
	var radio := BoxMesh.new()
	radio.size = Vector3(0.11, 0.05, 0.16)
	for k in 2:
		var rb: MeshInstance3D = m._add("Radio", radio, root, "interior_dark")
		rb.position = Vector3(0.5, 0.18, 0.7 + k * 0.19)
		var disp := BoxMesh.new()
		disp.size = Vector3(0.07, 0.003, 0.03)
		var dm: MeshInstance3D = m._add("RadioDisplay", disp, root, "light_green_dim")
		dm.position = rb.position + Vector3(0, 0.026, -0.03)
		for kk in (2 if m.micro else 0):
			var kn := CylinderMesh.new()
			kn.top_radius = 0.009
			kn.bottom_radius = 0.01
			kn.height = 0.015
			kn.radial_segments = 10
			var kni: MeshInstance3D = m._add("Knob", kn, root, "metal")
			kni.position = rb.position + Vector3(-0.025 + kk * 0.05, 0.032, 0.04)
	var cb := CylinderMesh.new()
	cb.top_radius = 0.005
	cb.bottom_radius = 0.005
	cb.height = 0.012
	cb.radial_segments = 6
	for row in (2 if m.micro else 0):
		for k in 7:
			var b: MeshInstance3D = m._add("Breaker", cb, root, "interior_dark")
			b.position = Vector3(0.475 + row * 0.03, 0.166, 1.12 + k * 0.022)


# ---------------------------------------------------------------- stick and pedals

func _build_controls(seg: int) -> void:
	var fr := maxi(seg / 6, 6)
	# Rubber boot at the stick base
	var boot := MB.lathe(PackedVector2Array([Vector2(0.07, 0.0), Vector2(0.06, 0.03), Vector2(0.035, 0.07), Vector2(0.02, 0.09), Vector2(0.0, 0.09)]), maxi(seg / 2, 10), 1)
	var bm: MeshInstance3D = m._add("StickBoot", boot.commit(true), root, "rubber")
	bm.position = STICK_BASE
	_stick = m._node("Stick", STICK_BASE, root)
	m._add("StickShaft", MB.tube_var(PackedVector3Array([Vector3.ZERO, Vector3(0, STICK_LEN * 0.6, 0.02), Vector3(0, STICK_LEN * 0.9, 0.0)]), PackedFloat32Array([0.016, 0.013, 0.012]), fr).commit(true), _stick, "dark")
	var grip := MB.tube_var(PackedVector3Array([Vector3(0, STICK_LEN * 0.86, 0), Vector3(0, STICK_LEN * 0.95, -0.005), Vector3(0, STICK_LEN * 1.04, -0.01), Vector3(0, STICK_LEN * 1.07, -0.01)]), PackedFloat32Array([0.018, 0.022, 0.02, 0.008]), fr)
	m._add("StickGrip", grip.commit(true), _stick, "rubber")
	var trig: MeshInstance3D = m._add("Trigger", m._sphere(0.008, 8), _stick, "light_red_dim")
	trig.position = Vector3(0, STICK_LEN * 1.05, -0.02)
	# Rudder pedals on a pivot bar.
	for side in [-1.0, 1.0]:
		var p: Node3D = m._node("Pedal" + ("L" if side < 0.0 else "R"), Vector3(side * 0.15, PEDAL_Y - 0.1, PEDAL_Z - 0.05), root)
		m._add("PedalArm", MB.tube(PackedVector3Array([Vector3.ZERO, Vector3(0, 0.1, 0.03)]), 0.012, 6).commit(true), p, "metal")
		var plate := BoxMesh.new()
		plate.size = Vector3(0.1, 0.16, 0.015)
		var pp: MeshInstance3D = m._add("PedalPlate", plate, p, "metal")
		pp.position = Vector3(0, 0.12, 0.04)
		pp.rotation_degrees = Vector3(-25, 0, 0)
		_pedals.append(p)


# ---------------------------------------------------------------- seat

func _build_seat(seg: int) -> void:
	var n := maxi(seg / 3, 8)
	# Bucket: a U-shaped shell lofted from the seat pan up to the headrest.
	var mb := MB.new()
	var ids := []
	var rows := 6
	for k in rows + 1:
		var u := float(k) / rows
		var y := lerpf(0.16, 0.95, u)
		var z := lerpf(1.12, 1.25, u)
		var hw := lerpf(0.27, 0.24, u)
		var ring := PackedVector3Array()
		for i in n + 1:
			var a := float(i) / n * PI
			ring.append(Vector3(cos(a) * hw, y, z - sin(a) * 0.12 + 0.12))
		ids.append(mb.add_ring(ring))
	for k in rows:
		mb.bridge(ids[k], ids[k + 1], n + 1, false)
	var shell: MeshInstance3D = m._add("SeatShell", mb.commit(false), root, "seat")
	shell.material_override = m._mats["seat_2s"]
	var pan := BoxMesh.new()
	pan.size = Vector3(0.48, 0.06, 0.45)
	var pn: MeshInstance3D = m._add("SeatPan", pan, root, "seat")
	pn.position = Vector3(0, 0.15, 0.97)
	var cushion := BoxMesh.new()
	cushion.size = Vector3(0.42, 0.06, 0.4)
	var cu: MeshInstance3D = m._add("Cushion", cushion, root, "leather")
	cu.position = Vector3(0, 0.2, 0.96)
	var back := BoxMesh.new()
	back.size = Vector3(0.4, 0.6, 0.05)
	var bk: MeshInstance3D = m._add("BackCushion", back, root, "leather")
	bk.position = Vector3(0, 0.55, 1.17)
	bk.rotation_degrees = Vector3(10, 0, 0)
	var hr := BoxMesh.new()
	hr.size = Vector3(0.24, 0.17, 0.08)
	var h: MeshInstance3D = m._add("Headrest", hr, root, "leather")
	h.position = Vector3(0, 1.02, 1.08)
	# Armour plate behind the seat
	var armour := BoxMesh.new()
	armour.size = Vector3(0.5, 0.42, 0.02)
	var ar: MeshInstance3D = m._add("Armour", armour, root, "interior_dark")
	ar.position = Vector3(0, 0.55, 1.42)


# ---------------------------------------------------------------- pilot

## Vertical loft of ellipses. stations: [y, half width, half depth, z offset].
func _body_loft(stations: Array, n: int) -> MB:
	var mb := MB.new()
	var ids := []
	for st in stations:
		var ring := PackedVector3Array()
		for i in n:
			var a := float(i) / n * TAU
			ring.append(Vector3(cos(a) * st[1], st[0], st[3] + sin(a) * st[2]))
		ids.append(mb.add_ring(ring))
	for k in ids.size() - 1:
		mb.bridge(ids[k], ids[k + 1], n)
	var first: Array = stations[0]
	var last: Array = stations[stations.size() - 1]
	mb.cap(ids[0], n, Vector3(0, first[0], first[3]), false)
	mb.cap(ids[ids.size() - 1], n, Vector3(0, last[0], last[3]), true)
	return mb


## Limb segment pointing along -Z from its node, length l.
func _limb(l: float, r0: float, r1: float, n: int) -> ArrayMesh:
	var path := PackedVector3Array()
	var radii := PackedFloat32Array()
	for k in 5:
		var u := float(k) / 4.0
		path.append(Vector3(0, 0, -l * u))
		# slight muscle bulge in the middle
		radii.append(lerpf(r0, r1, u) * (1.0 + 0.12 * sin(u * PI)))
	return MB.tube_var(path, radii, n).commit(true)


func _build_pilot(seg: int) -> void:
	pilot = m._node("Pilot", Vector3.ZERO, root)
	var n := maxi(seg / 2, 10)
	var fr := maxi(seg / 4, 8)
	# Torso: hips to shoulders, reclined about 12 degrees.
	var torso_node: Node3D = m._node("PilotTorso", Vector3(0, HIP_Y, HIP_Z), pilot)
	torso_node.rotation_degrees = Vector3(-12, 0, 0)
	_torso = torso_node
	var torso := _body_loft([
		[-0.04, 0.17, 0.12, 0.0], [0.08, 0.18, 0.13, -0.01], [0.22, 0.17, 0.12, -0.02],
		[0.36, 0.2, 0.135, -0.03], [0.46, 0.215, 0.125, -0.02], [0.52, 0.19, 0.1, -0.01],
		[0.56, 0.1, 0.07, 0.0]], n)
	m._add("Torso", torso.commit(true), torso_node, "suit")
	# Life vest over the chest
	var vest := _body_loft([[0.22, 0.185, 0.135, -0.03], [0.34, 0.21, 0.15, -0.045], [0.45, 0.225, 0.14, -0.03], [0.5, 0.2, 0.115, -0.015]], n)
	m._add("LifeVest", vest.commit(true), torso_node, "vest")
	# Harness: shoulder straps and lap belt
	for side in [-1.0, 1.0]:
		var strap := PackedVector3Array([Vector3(side * 0.09, 0.54, 0.1), Vector3(side * 0.1, 0.5, -0.12), Vector3(side * 0.08, 0.3, -0.16), Vector3(side * 0.05, 0.06, -0.14)])
		m._add("Strap", MB.tube(strap, 0.018, 5).commit(true), torso_node, "strap")
	var lap := PackedVector3Array()
	for k in 9:
		var a := lerpf(-0.2, PI + 0.2, float(k) / 8.0)
		lap.append(Vector3(cos(a) * 0.19, 0.03, -sin(a) * 0.13))
	m._add("LapBelt", MB.tube(lap, 0.02, 5).commit(true), torso_node, "strap")
	var buckle: MeshInstance3D = m._add("Buckle", m._sphere(0.03, 12), torso_node, "chrome")
	buckle.position = Vector3(0, 0.06, -0.15)
	buckle.scale = Vector3(1.0, 1.0, 0.4)

	# Head group (hidden in cockpit view): neck, helmet, visor, mask.
	head = m._node("PilotHead", Vector3(0, 0.9, 0.86), pilot)
	var neck := MB.tube_var(PackedVector3Array([Vector3(0, -0.1, 0.04), Vector3(0, 0.0, 0.02)]), PackedFloat32Array([0.06, 0.055]), fr)
	m._add("Neck", neck.commit(true), head, "suit")
	var hp := PackedVector2Array()
	for k in 13:
		var a := lerpf(-PI * 0.42, PI * 0.5, float(k) / 12.0)
		hp.append(Vector2(cos(a) * 0.14, sin(a) * 0.15))
	var helmet := MB.lathe(hp, n, 1)
	var hm: MeshInstance3D = m._add("Helmet", helmet.commit(true), head, "helmet")
	hm.position = Vector3(0, 0.12, -0.02)
	hm.scale = Vector3(1.0, 1.0, 1.12)
	# Visor: a sphere sector over the face, double-sided dark glass.
	var vmb := MB.new()
	var vrows := 6
	var vcols := maxi(n / 2, 8)
	var vids := []
	for r in vrows + 1:
		var el := lerpf(deg_to_rad(-30.0), deg_to_rad(18.0), float(r) / vrows)
		var ring := PackedVector3Array()
		for c in vcols + 1:
			var az := lerpf(deg_to_rad(-75.0), deg_to_rad(75.0), float(c) / vcols)
			ring.append(Vector3(sin(az) * cos(el) * 0.152, sin(el) * 0.155 + 0.11, -cos(az) * cos(el) * 0.17 - 0.02))
		vids.append(vmb.add_ring(ring))
	for r in vrows:
		vmb.bridge(vids[r], vids[r + 1], vcols + 1, false)
	m._add("Visor", vmb.commit(false), head, "visor")
	# Visor housing ridge on the helmet front
	var ridge := PackedVector3Array()
	for c in 11:
		var az := lerpf(deg_to_rad(-80.0), deg_to_rad(80.0), float(c) / 10.0)
		ridge.append(Vector3(sin(az) * 0.152, 0.17 + 0.01 * cos(az), -cos(az) * 0.168 - 0.02))
	m._add("VisorHousing", MB.tube(ridge, 0.014, 6).commit(true), head, "helmet")
	# Ear cups
	for side in [-1.0, 1.0]:
		var cup := CylinderMesh.new()
		cup.top_radius = 0.05
		cup.bottom_radius = 0.055
		cup.height = 0.03
		cup.radial_segments = 14
		var cp: MeshInstance3D = m._add("EarCup", cup, head, "helmet")
		cp.position = Vector3(side * 0.142, 0.08, -0.01)
		cp.rotation_degrees = Vector3(0, 0, 90)
	# Oxygen mask and hose to the chest connector
	var mask := MB.lathe(PackedVector2Array([Vector2(0.05, 0.0), Vector2(0.048, -0.03), Vector2(0.035, -0.06), Vector2(0.018, -0.075), Vector2(0.0, -0.078)]), 14, 2)
	var mk: MeshInstance3D = m._add("OxygenMask", mask.commit(true), head, "rubber")
	mk.position = Vector3(0, 0.03, -0.15)
	mk.scale = Vector3(1.0, 1.15, 1.0)
	var hose := PackedVector3Array([Vector3(0, 0.0, -0.225), Vector3(0.03, -0.06, -0.22), Vector3(0.08, -0.15, -0.17), Vector3(0.1, -0.25, -0.1)])
	var radii := PackedFloat32Array([0.016, 0.016, 0.016, 0.016])
	m._add("Hose", MB.tube_var(hose, radii, 8).commit(true), head, "rubber")

	# Arms (shoulder -> elbow -> hand) and legs (hip -> knee -> foot).
	for side in [-1.0, 1.0]:
		var sh: Node3D = m._node("PilotShoulder", Vector3(side * 0.205, SHOULDER_Y, SHOULDER_Z), pilot)
		var ball: MeshInstance3D = m._add("ShoulderBall", m._sphere(0.07, seg), sh, "suit")
		ball.scale = Vector3(1.0, 0.9, 1.0)
		var upper: Node3D = m._node("UpperArm", Vector3.ZERO, sh)
		m._add("Upper", _limb(UPPER_ARM, 0.058, 0.048, fr), upper, "suit")
		var fore: Node3D = m._node("Forearm", Vector3.ZERO, pilot)
		m._add("Fore", _limb(FOREARM, 0.048, 0.04, fr), fore, "suit")
		var elbow: MeshInstance3D = m._add("Elbow", m._sphere(0.05, seg), fore, "suit")
		elbow.position = Vector3.ZERO
		var hand: Node3D = m._node("Hand", Vector3.ZERO, pilot)
		var palm := MB.tube_var(PackedVector3Array([Vector3(0, 0, 0.01), Vector3(0, 0, -0.05), Vector3(0, -0.005, -0.09)]), PackedFloat32Array([0.04, 0.045, 0.035]), fr, Vector2(1.0, 0.6))
		m._add("Glove", palm.commit(true), hand, "glove")
		var thumb := MB.tube(PackedVector3Array([Vector3(side * -0.03, 0.0, -0.03), Vector3(side * -0.05, 0.02, -0.07)]), 0.013, 6)
		m._add("Thumb", thumb.commit(true), hand, "glove")
		var cuff := MB.tube(PackedVector3Array([Vector3(0, 0, 0.03), Vector3(0, 0, -0.005)]), 0.045, fr)
		m._add("Cuff", cuff.commit(true), hand, "glove")
		_arms.append({"shoulder": sh, "upper": upper, "fore": fore, "hand": hand, "side": side})

		var hip := Vector3(side * 0.1, HIP_Y + 0.02, HIP_Z - 0.06)
		var thigh: Node3D = m._node("Thigh", hip, pilot)
		m._add("ThighMesh", _limb(THIGH, 0.085, 0.065, fr), thigh, "suit")
		var shin: Node3D = m._node("Shin", Vector3.ZERO, pilot)
		m._add("ShinMesh", _limb(SHIN, 0.062, 0.048, fr), shin, "suit")
		var knee: MeshInstance3D = m._add("Knee", m._sphere(0.064, seg), shin, "suit")
		knee.position = Vector3.ZERO
		# Knee board strapped to the right thigh
		if side > 0.0:
			var kb := BoxMesh.new()
			kb.size = Vector3(0.12, 0.012, 0.18)
			var kbi: MeshInstance3D = m._add("KneeBoard", kb, thigh, "paper")
			kbi.position = Vector3(0, 0.075, -THIGH * 0.6)
		var foot: Node3D = m._node("Boot", Vector3.ZERO, pilot)
		var boot := MB.tube_var(PackedVector3Array([Vector3(0, 0.04, 0.05), Vector3(0, 0.0, 0.0), Vector3(0, -0.03, -0.1), Vector3(0, -0.035, -0.2)]), PackedFloat32Array([0.05, 0.052, 0.045, 0.03]), fr, Vector2(1.0, 0.75))
		m._add("BootMesh", boot.commit(true), foot, "boot")
		_legs.append({"thigh": thigh, "shin": shin, "boot": foot, "hip": hip, "side": side})
	pose(0.0, 0.0, 0.0, 0.0, 0.0, 0.0)


## Two-bone IK: returns the joint position between root a and target b.
static func _ik_joint(a: Vector3, b: Vector3, l1: float, l2: float, pole: Vector3) -> Vector3:
	var d := b - a
	var dist := clampf(d.length(), absf(l1 - l2) + 0.001, l1 + l2 - 0.001)
	var dir := d.normalized()
	var x := (dist * dist + l1 * l1 - l2 * l2) / (2.0 * dist)
	var h := sqrt(maxf(l1 * l1 - x * x, 0.0))
	var bend := (pole - dir * pole.dot(dir)).normalized()
	return a + dir * x + bend * h


static func _aim(node: Node3D, from: Vector3, to: Vector3, up: Vector3) -> void:
	var dir := (to - from)
	if dir.length_squared() < 1e-6:
		return
	node.position = from
	node.basis = Basis.looking_at(dir.normalized(), up)


## Moves stick, pedals, throttle and trim wheel, and poses the pilot to match.
func pose(pitch: float, roll: float, yaw: float, throttle: float, trim: float, delta: float, g_load := 1.0, buffet := 0.0) -> void:
	if not pilot:
		return
	_time += delta
	# Stall buffet shakes the stick.
	if buffet > 0.0:
		pitch += sin(_time * 53.0) * 0.08 * buffet
		roll += sin(_time * 41.0 + 1.3) * 0.06 * buffet
	# Stick tilts: pull back = top moves aft (+Z), right roll = top moves right.
	_stick.basis = Basis.from_euler(Vector3(pitch * deg_to_rad(16.0), 0, -roll * deg_to_rad(14.0)))
	var grip := STICK_BASE + _stick.basis * Vector3(0, STICK_LEN * 0.95, 0)
	for i in _pedals.size():
		var p: Node3D = _pedals[i]
		var push := yaw if i == 1 else -yaw  # right rudder pushes the right pedal
		p.rotation_degrees = Vector3(-push * 12.0, 0, 0)
	_throttle.rotation_degrees = Vector3(lerpf(25.0, -30.0, throttle), 0, 0)
	var knob := THROTTLE_PIVOT + _throttle.basis * Vector3(0, 0.18, 0)
	if _trim_wheel:
		_trim_wheel.rotation = Vector3(-trim * 3.0, 0, 0)
	# Arms: right hand on the stick, left hand on the throttle.
	for arm in _arms:
		var side: float = arm.side
		var sh: Vector3 = (arm.shoulder as Node3D).position
		var hand_pos := grip + Vector3(0.012, -0.01, 0.0) if side > 0.0 else knob + Vector3(0.03, -0.01, 0.025)
		var elbow := _ik_joint(sh, hand_pos, UPPER_ARM, FOREARM, Vector3(side * 0.8, -1.0, 0.4))
		_aim(arm.upper, Vector3.ZERO, elbow - sh, Vector3.UP)
		(arm.upper as Node3D).position = Vector3.ZERO
		_aim(arm.fore, elbow, hand_pos, Vector3.UP)
		var hand_dir := (hand_pos - elbow).normalized()
		_aim(arm.hand, hand_pos, hand_pos + hand_dir, Vector3(-side, 0.3, 0).normalized())
	# Legs: feet on the pedals.
	for i in _legs.size():
		var leg: Dictionary = _legs[i]
		var pedal: Node3D = _pedals[i]
		var foot_pos := pedal.position + pedal.basis * Vector3(0, 0.15, 0.09)
		var hip: Vector3 = leg.hip
		var knee := _ik_joint(hip, foot_pos, THIGH, SHIN, Vector3(float(leg.side) * 0.15, 1.0, -0.3))
		_aim(leg.thigh, hip, knee, Vector3.UP)
		_aim(leg.shin, knee, foot_pos, Vector3.UP)
		(leg.boot as Node3D).position = foot_pos
		(leg.boot as Node3D).basis = pedal.basis * Basis(Vector3.RIGHT, deg_to_rad(-20.0))
	# Head looks into the turn and a little towards the nose when pulling.
	if delta > 0.0:
		var k := 1.0 - exp(-3.0 * delta)
		_head_yaw = lerpf(_head_yaw, -roll * 0.35 - yaw * 0.2, k)
		_head_pitch = lerpf(_head_pitch, pitch * 0.12, k)
	# Breathing, and G pushes the pilot down into the seat (head drops, chin down).
	if delta > 0.0:
		_g_smooth = lerpf(_g_smooth, g_load, 1.0 - exp(-4.0 * delta))
	var g := clampf(_g_smooth - 1.0, -2.0, 6.0)
	var breath := sin(_time * TAU * 0.25) * (1.0 + clampf(g, 0.0, 4.0) * 0.5)
	if _torso:
		_torso.scale = Vector3(1.0 + 0.012 * breath, 1.0 - 0.012 * g, 1.0 + 0.02 * breath)
	head.position = Vector3(0, 0.9 - 0.012 * g, 0.86)
	head.rotation = Vector3(_head_pitch - 0.04 * g, _head_yaw, 0)
