extends Node3D
## Aircraft carrier: low-poly hull, flight deck with markings, island with a
## turning radar, four arresting wires, a stern wake, and two parked planes.
## It steams slowly in a big circle. The flight model asks it for deck height,
## deck velocity (so wheels grip a moving deck) and wire crossings (tailhook).
##
## Local frame: -Z is the bow, +X starboard, deck surface at DECK_Y.

const MB := preload("res://scripts/mesh_builder.gd")
const AircraftModel := preload("res://scripts/aircraft_model.gd")
const StaticMerge := preload("res://scripts/static_merge.gd")

const DECK_Y := 18.0
const DECK_HALF_W := 19.0
const BOW_Z := -135.0
const STERN_Z := 130.0
const WIRE_Z := [114.0, 102.0, 90.0, 78.0]   ## arresting wires 1-4, counted from the stern
const WIRE_HALF := 14.0
const ISLAND := AABB(Vector3(12.0, 0.0, -20.0), Vector3(7.0, 30.0, 40.0))  ## local, above the deck

@export var speed := 12.0                 ## m/s (about 23 kt)
## The ship sails a racetrack north of the island: long straight legs (for
## landing, like a real carrier steaming into the wind) joined by slow turns.
@export var track_centre := Vector3(0, 0, -8000)
@export var leg_half := 4500.0
@export var turn_radius := 1500.0

var s := 900.0                            ## distance along the racetrack (m)
var _radar: Node3D
var _omega := 0.0                         ## current turn rate about +Y (rad/s)


func _ready() -> void:
	_place()
	_build()


func _physics_process(delta: float) -> void:
	s = fposmod(s + speed * delta, _track_length())
	_place()
	if _radar:
		_radar.rotate_y(delta * 1.5)


func _track_length() -> float:
	return 4.0 * leg_half + TAU * turn_radius


## Puts the ship near the start of a straight leg (used when spawning on or
## near it, so the deck holds a steady heading for the next ~10 minutes).
func start_straight_leg() -> void:
	s = 300.0
	_place()


## Seconds of straight steaming left before the next turn (0 while turning).
func straight_time_left() -> float:
	var l := 2.0 * leg_half
	var arc := PI * turn_radius
	if s < l:
		return (l - s) / speed
	if s >= l + arc and s < 2.0 * l + arc:
		return (2.0 * l + arc - s) / speed
	return 0.0


func _place() -> void:
	var l := 2.0 * leg_half
	var arc := PI * turn_radius
	var pos: Vector3
	var dir: Vector3
	_omega = 0.0
	if s < l:
		pos = Vector3(-leg_half + s, 0, -turn_radius)
		dir = Vector3.RIGHT
	elif s < l + arc:
		var th := -PI * 0.5 + (s - l) / turn_radius
		pos = Vector3(leg_half + cos(th) * turn_radius, 0, sin(th) * turn_radius)
		dir = Vector3(-sin(th), 0, cos(th))
		_omega = -speed / turn_radius
	elif s < 2.0 * l + arc:
		pos = Vector3(leg_half - (s - l - arc), 0, turn_radius)
		dir = Vector3.LEFT
	else:
		var th := PI * 0.5 + (s - 2.0 * l - arc) / turn_radius
		pos = Vector3(-leg_half + cos(th) * turn_radius, 0, sin(th) * turn_radius)
		dir = Vector3(-sin(th), 0, cos(th))
		_omega = -speed / turn_radius
	global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), track_centre + pos)


# ---------------------------------------------------------------- queries

func velocity() -> Vector3:
	return -global_basis.z * speed


## Velocity of a point riding on the ship (includes the turn).
func point_velocity(p: Vector3) -> Vector3:
	return velocity() + (Vector3.UP * _omega).cross(p - global_position)


func _local(p: Vector3) -> Vector3:
	return global_transform.affine_inverse() * p


func on_deck_footprint(p: Vector3) -> bool:
	var l := _local(p)
	return absf(l.x) <= DECK_HALF_W and l.z >= BOW_Z and l.z <= STERN_Z


## Deck surface height (world y) under p, or -INF when p is not over the deck.
func deck_height(p: Vector3) -> float:
	if not on_deck_footprint(p):
		return -INF
	return global_position.y + DECK_Y


func hits_island(p: Vector3) -> bool:
	var l := _local(p) - Vector3(0, DECK_Y, 0)
	return ISLAND.has_point(l)


## True when a tailhook moving from a to b (world) crosses a wire close to the deck.
func wire_caught(a: Vector3, b: Vector3) -> int:
	var la := _local(a)
	var lb := _local(b)
	for i in WIRE_Z.size():
		var wz: float = WIRE_Z[i]
		if (la.z - wz) * (lb.z - wz) <= 0.0 and la.z != lb.z:
			var t := (wz - la.z) / (lb.z - la.z)
			var hit := la.lerp(lb, t)
			if absf(hit.x) < WIRE_HALF and hit.y < DECK_Y + 0.6 and hit.y > DECK_Y - 1.0:
				return i + 1
	return 0


## A deck spot for spawning (world transform facing the bow), near the stern.
func deck_spawn() -> Transform3D:
	return global_transform * Transform3D(Basis(), Vector3(-4.0, DECK_Y, 100.0))


# ---------------------------------------------------------------- build

func _mat(c: Color, rough := 0.8, metal := 0.1) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _box(n: String, size: Vector3, pos: Vector3, mat: Material, parent: Node3D = null) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	(parent if parent else self).add_child(mi)
	return mi


func _build() -> void:
	var hull_grey := _mat(Color(0.42, 0.45, 0.48), 0.7, 0.2)
	var deck_grey := _mat(Color(0.2, 0.21, 0.22), 0.95, 0.0)
	var red := _mat(Color(0.45, 0.12, 0.1))
	var white := _mat(Color(0.92, 0.92, 0.9))
	var yellow := _mat(Color(0.95, 0.8, 0.15))
	var dark := _mat(Color(0.08, 0.08, 0.09), 0.5, 0.6)

	# Hull: lofted sections, narrow sharp bow, flat transom. Red below the waterline.
	var n := 16
	var mb := MB.new()
	var ids := []
	var zs := [-150.0, -135.0, -110.0, -60.0, 0.0, 60.0, 110.0, 128.0]
	var ws := [0.5, 6.0, 12.0, 17.0, 18.0, 17.5, 16.0, 14.0]
	for k in zs.size():
		var z: float = zs[k]
		var w: float = ws[k]
		var keel := -11.0 if k > 0 else 2.0
		ids.append(mb.add_ring(MB.section(z, w, DECK_Y - 1.0, keel, (DECK_Y - 1.0 + keel) * 0.5, n, 3.0)))
	for k in zs.size() - 1:
		mb.bridge(ids[k], ids[k + 1], n)
	mb.cap(ids[0], n, Vector3(0, 8, -150), true)
	mb.cap(ids[zs.size() - 1], n, Vector3(0, 4, 128), false)
	var hull := MeshInstance3D.new()
	hull.name = "Hull"
	hull.mesh = mb.commit(true, hull_grey)
	add_child(hull)
	_box("Boot", Vector3(34.0, 3.0, 230.0), Vector3(0, -1.0, 5.0), red)

	# Flight deck (slight overhang) and its edge
	_box("FlightDeck", Vector3(DECK_HALF_W * 2.0, 1.2, STERN_Z - BOW_Z), Vector3(0, DECK_Y - 0.6, (STERN_Z + BOW_Z) * 0.5), deck_grey)
	_box("DeckEdge", Vector3(DECK_HALF_W * 2.0 + 0.6, 0.5, STERN_Z - BOW_Z + 0.6), Vector3(0, DECK_Y - 1.4, (STERN_Z + BOW_Z) * 0.5), hull_grey)
	# Markings: centre line, landing-area edges, wires, bow and stern lines
	var z := BOW_Z + 10.0
	while z < STERN_Z - 10.0:
		_box("CL", Vector3(0.5, 0.05, 8.0), Vector3(0, DECK_Y + 0.02, z + 4.0), white)
		z += 16.0
	for sx in [-1.0, 1.0]:
		_box("Edge", Vector3(0.4, 0.05, STERN_Z - BOW_Z - 6.0), Vector3(sx * (DECK_HALF_W - 1.0), DECK_Y + 0.02, (STERN_Z + BOW_Z) * 0.5), yellow)
	_box("SternLine", Vector3(DECK_HALF_W * 2.0 - 2.0, 0.05, 1.0), Vector3(0, DECK_Y + 0.02, STERN_Z - 3.0), white)
	for wz in WIRE_Z:
		var wire := CylinderMesh.new()
		wire.top_radius = 0.06
		wire.bottom_radius = 0.06
		wire.height = WIRE_HALF * 2.0
		wire.radial_segments = 6
		var wi := MeshInstance3D.new()
		wi.mesh = wire
		wi.material_override = dark
		wi.position = Vector3(0, DECK_Y + 0.12, wz)
		wi.rotation_degrees = Vector3(0, 0, 90)
		add_child(wi)
		for sx in [-1.0, 1.0]:
			_box("Sheave", Vector3(0.5, 0.3, 0.5), Vector3(sx * WIRE_HALF, DECK_Y + 0.15, wz), dark)
	var label := Label3D.new()
	label.text = "73"
	label.font_size = 512
	label.pixel_size = 0.04
	label.modulate = Color(0.92, 0.92, 0.9)
	label.position = Vector3(0, DECK_Y + 0.05, BOW_Z + 30.0)
	label.rotation_degrees = Vector3(-90, 180, 0)
	add_child(label)

	# Island superstructure on the starboard side, with mast and radar
	var c := ISLAND.get_center() + Vector3(0, DECK_Y, 0)
	_box("Island", Vector3(ISLAND.size.x, 14.0, ISLAND.size.z), Vector3(c.x, DECK_Y + 7.0, c.z), hull_grey)
	_box("Bridge", Vector3(ISLAND.size.x + 1.0, 4.0, ISLAND.size.z * 0.55), Vector3(c.x, DECK_Y + 16.0, c.z - 5.0), hull_grey)
	_box("BridgeWindows", Vector3(ISLAND.size.x + 1.1, 1.2, ISLAND.size.z * 0.56), Vector3(c.x, DECK_Y + 16.5, c.z - 5.0), dark)
	_box("Mast", Vector3(1.2, 10.0, 1.2), Vector3(c.x, DECK_Y + 23.0, c.z - 4.0), hull_grey)
	_radar = Node3D.new()
	_radar.position = Vector3(c.x, DECK_Y + 28.5, c.z - 4.0)
	add_child(_radar)
	_box("Radar", Vector3(7.0, 1.6, 0.3), Vector3.ZERO, white, _radar)
	_box("Funnel", Vector3(5.0, 5.0, 10.0), Vector3(c.x, DECK_Y + 20.0, c.z + 9.0), dark)

	# Wake: foam that spreads and fades behind the stern, plus a bow wave.
	_build_wake()

	# Deck details: two aircraft lifts, bow catapult tracks, hangar openings,
	# island windows and antennas.
	var lift := _mat(Color(0.25, 0.26, 0.27), 0.9, 0.0)
	_box("LiftFwd", Vector3(14.0, 0.06, 16.0), Vector3(DECK_HALF_W - 7.5, DECK_Y + 0.01, -60.0), lift)
	_box("LiftAft", Vector3(14.0, 0.06, 16.0), Vector3(-(DECK_HALF_W - 7.5), DECK_Y + 0.01, 30.0), lift)
	for cx in [-5.0, 5.0]:
		_box("Catapult", Vector3(0.35, 0.05, 80.0), Vector3(cx, DECK_Y + 0.025, BOW_Z + 48.0), dark)
		_box("BlastDeflector", Vector3(10.0, 0.4, 0.4), Vector3(cx, DECK_Y + 0.2, BOW_Z + 92.0), dark)
	for side in [-1.0, 1.0]:
		for k in 5:
			_box("HangarOpening", Vector3(0.2, 5.0, 14.0), Vector3(side * 17.6, DECK_Y - 5.0, -70.0 + k * 34.0), dark)
	for row in 3:
		_box("IslandWindows", Vector3(ISLAND.size.x + 0.05, 0.5, ISLAND.size.z * 0.8), Vector3(c.x, DECK_Y + 4.0 + row * 3.5, c.z), dark)
	for k in 3:
		_box("Whip", Vector3(0.15, 6.0, 0.15), Vector3(c.x - 2.0 + k * 2.0, DECK_Y + 31.0, c.z - 4.0), dark)
	# Landing guide: red/green drop lights on the left side of the landing area.
	var glow_g := StandardMaterial3D.new()
	glow_g.albedo_color = Color(0.2, 1.0, 0.3)
	glow_g.emission_enabled = true
	glow_g.emission = Color(0.2, 1.0, 0.3)
	glow_g.emission_energy_multiplier = 3.0
	_box("GuideLights", Vector3(0.4, 0.4, 3.0), Vector3(-DECK_HALF_W + 0.5, DECK_Y + 0.6, 95.0), glow_g)

	# Two parked planes near the bow (low detail, gear down)
	for k in 2:
		var m := AircraftModel.new()
		m.segments = 12
		m.primary = Color(0.35, 0.4, 0.45)
		m.secondary = Color(0.55, 0.58, 0.6)
		m.trim = Color(0.9, 0.75, 0.1)
		m.position = Vector3(10.0, DECK_Y + 2.08, -100.0 + k * 16.0)
		m.rotation_degrees = Vector3(0, -30, 0)
		add_child(m)
		m.set_physics_process(false)  # parked: nothing moves
	# ~290 boxes and parts -> a handful of meshes (big draw-call saving).
	StaticMerge.merge(self, [_radar])


func _build_wake() -> void:
	# A strip of quads with vertex alpha: white at the stern, fading out and
	# getting wider over ~260 m.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 12
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_a := 0.0
	for i in steps + 1:
		var f := float(i) / steps
		var z := STERN_Z - 5.0 + f * 260.0
		var w := lerpf(9.0, 30.0, sqrt(f))
		var a := 0.42 * pow(1.0 - f, 2.5)
		var l := Vector3(-w, 0.12, z)
		var r := Vector3(w, 0.12, z)
		if i > 0:
			for v in [[prev_l, prev_a], [r, a], [prev_r, prev_a], [prev_l, prev_a], [l, a], [r, a]]:
				st.set_color(Color(0.95, 0.97, 1.0, v[1]))
				st.set_normal(Vector3.UP)
				st.add_vertex(v[0])
		prev_l = l
		prev_r = r
		prev_a = a
	# Bow wave: two short fans either side of the bow.
	for side in [-1.0, 1.0]:
		var pts := [Vector3(side * 2.0, 0.12, BOW_Z - 12.0), Vector3(side * 26.0, 0.12, BOW_Z + 40.0), Vector3(side * 16.0, 0.12, BOW_Z + 45.0)]
		var alphas := [0.6, 0.0, 0.0]
		for k in [0, 1, 2] if side > 0 else [0, 2, 1]:
			st.set_color(Color(0.95, 0.97, 1.0, alphas[k]))
			st.set_normal(Vector3.UP)
			st.add_vertex(pts[k])
	var foam := StandardMaterial3D.new()
	foam.vertex_color_use_as_albedo = true
	foam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	foam.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mi := MeshInstance3D.new()
	mi.name = "Wake"
	mi.mesh = st.commit()
	mi.material_override = foam
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
