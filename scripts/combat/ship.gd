extends CombatTarget
## Enemy warship that patrols a circle at sea. Two classes:
##   "destroyer"  110 m, two gun turrets, two AA guns, 90 hits
##   "patrol"      34 m, one gun, one AA gun, 30 hits
## Shot to 0 hit points it blows up, burns, rolls over and sinks, then a new
## one appears after respawn_time. Low-poly model built in code. -Z is the bow.

const MB := preload("res://scripts/mesh_builder.gd")
const AAGun := preload("res://scripts/combat/aa_gun.gd")
const StaticMerge := preload("res://scripts/static_merge.gd")

@export var ship_class := "destroyer"
@export var centre := Vector3.ZERO
@export var radius := 1000.0
@export var speed := 8.0                 ## m/s
@export var clockwise := false
@export var angle := 0.0

var length := 110.0
var beam := 12.0
var freeboard := 6.0
var draft := 4.0
var bullets
var focus: Node3D
var _aa: Array = []
var _sink := 0.0          ## 0 = afloat, 1 = gone
var _speed_now := 0.0
var _wake: MeshInstance3D
var _roll_dir := 1.0


func _ready() -> void:
	kind = "ship"
	if ship_class == "patrol":
		display_name = "Patrol boat"
		length = 34.0; beam = 6.0; freeboard = 3.0; draft = 1.8
		max_hp = 30.0
	else:
		display_name = "Destroyer"
		max_hp = 90.0
	marker_height = freeboard + length * 0.25
	respawn_time = 150.0
	_speed_now = speed
	_build()
	add_hitbox(Vector3(0, (freeboard - draft) * 0.5, 0), Vector3(beam, freeboard + draft, length))
	add_hitbox(Vector3(0, freeboard + length * 0.04, length * 0.05), Vector3(beam * 0.6, length * 0.08, length * 0.3))
	super._ready()
	_place(0.0)
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if alive:
		_speed_now = move_toward(_speed_now, speed, delta * 0.5)
	else:
		_speed_now = move_toward(_speed_now, 0.0, delta * 0.4)
		_sink = minf(1.0, _sink + delta / 35.0)
		if _sink >= 1.0:
			visible = false
	_place(delta)


func _place(delta: float) -> void:
	var dir_sign := -1.0 if clockwise else 1.0
	angle += dir_sign * _speed_now / radius * delta
	var pos := centre + Vector3(cos(angle), 0, sin(angle)) * radius
	var fwd := Vector3(-sin(angle), 0, cos(angle)) * dir_sign
	var b := Basis.looking_at(fwd, Vector3.UP)
	if _sink > 0.0:
		var s := smoothstep(0.0, 1.0, _sink)
		b = b * Basis(Vector3.FORWARD, deg_to_rad(28.0 * _roll_dir) * s) * Basis(Vector3.RIGHT, deg_to_rad(-6.0) * s)
		pos.y -= s * (freeboard + draft + 14.0)
	global_transform = Transform3D(b, pos)


func velocity() -> Vector3:
	return -global_basis.z * _speed_now


func _on_destroyed() -> void:
	_roll_dir = 1.0 if randf() < 0.5 else -1.0
	for a in _aa:
		a.active = false
	Fx.burning(self, Vector3(0, freeboard, length * 0.15), 1.2).name = "Wreck"
	# Secondary blasts along the hull.
	for k in 2:
		var p := global_transform * Vector3(randf_range(-beam, beam) * 0.3, freeboard, randf_range(-0.4, 0.4) * length)
		get_tree().create_timer(0.4 + k * 0.7, false).timeout.connect(Fx.explosion.bind(get_tree(), p, _fx_size() * 0.7))
	if _wake:
		_wake.visible = false


func _on_respawn() -> void:
	_sink = 0.0
	visible = true
	_speed_now = speed
	angle += PI          # come back on the far side of the circle
	var w := get_node_or_null("Wreck")
	if w:
		w.queue_free()
	for a in _aa:
		a.active = true
	if _wake:
		_wake.visible = true
	_place(0.0)
	reset_physics_interpolation()


func set_combat(b, f: Node3D) -> void:
	bullets = b
	focus = f
	for a in _aa:
		a.bullets = b
		a.focus = f


func _fx_size() -> float:
	return 2.2 if ship_class == "destroyer" else 1.0


# ---------------------------------------------------------------- model

func _build() -> void:
	var hull_c := mat(Color(0.3, 0.32, 0.34), 0.7, 0.2)
	var deck_c := mat(Color(0.42, 0.38, 0.33), 0.95)
	var red := mat(Color(0.55, 0.1, 0.08))
	var dark := mat(Color(0.08, 0.08, 0.09), 0.5, 0.5)
	var light := mat(Color(0.5, 0.52, 0.54), 0.7, 0.2)
	var L := length
	var hb := beam * 0.5

	# Hull: lofted sections, sharp raked bow, square stern.
	var n := 14
	var mb := MB.new()
	var ids := []
	var zf := [-0.5, -0.43, -0.3, -0.1, 0.15, 0.38, 0.5]
	var wf := [0.03, 0.45, 0.85, 1.0, 1.0, 0.92, 0.8]
	for k in zf.size():
		var z: float = zf[k] * L
		var top := freeboard + (freeboard * 0.25 if k < 2 else 0.0)
		var keel := -draft if k > 0 else freeboard * 0.3
		ids.append(mb.add_ring(MB.section(z, hb * wf[k], top, keel, freeboard * 0.35, n, 2.6)))
	for k in zf.size() - 1:
		mb.bridge(ids[k], ids[k + 1], n)
	mb.cap(ids[0], n, Vector3(0, freeboard, -0.5 * L), true)
	mb.cap(ids[zf.size() - 1], n, Vector3(0, freeboard * 0.3, 0.5 * L), false)
	var hull := MeshInstance3D.new()
	hull.name = "Hull"
	hull.mesh = mb.commit(true, hull_c)
	add_child(hull)
	box("Deck", Vector3(beam * 0.84, 0.2, L * 0.78), Vector3(0, freeboard - 0.05, L * 0.08), deck_c)
	box("Boot", Vector3(beam * 0.98, 0.6, L * 0.8), Vector3(0, 0.05, L * 0.06), red)
	box("RedBand", Vector3(beam * 1.01, freeboard * 0.08, L * 0.5), Vector3(0, freeboard * 0.8, L * 0.05), red)

	# Superstructure: bridge block, windows, funnel(s), mast.
	var s := L / 110.0
	var sup_h := 7.0 * s
	box("Superstructure", Vector3(beam * 0.6, sup_h, L * 0.22), Vector3(0, freeboard + sup_h * 0.5, -L * 0.08), light)
	box("Bridge", Vector3(beam * 0.7, 3.0 * s, L * 0.08), Vector3(0, freeboard + sup_h + 1.5 * s, -L * 0.13), light)
	box("Windows", Vector3(beam * 0.71, 0.9 * s, L * 0.081), Vector3(0, freeboard + sup_h + 1.8 * s, -L * 0.13), dark)
	box("Mast", Vector3(0.5 * s, 12.0 * s, 0.5 * s), Vector3(0, freeboard + sup_h + 8.0 * s, -L * 0.1), dark)
	box("Yard", Vector3(beam * 0.6, 0.3 * s, 0.3 * s), Vector3(0, freeboard + sup_h + 11.0 * s, -L * 0.1), dark)
	var flag := box("Flag", Vector3(0.1, 1.4 * s, 2.2 * s), Vector3(0, freeboard + sup_h + 13.0 * s, -L * 0.1 + 1.2 * s), red)
	flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var funnels := 2 if ship_class == "destroyer" else 1
	for k in funnels:
		cyl("Funnel", 1.6 * s, 1.9 * s, 6.0 * s, Vector3(0, freeboard + sup_h * 0.6 + 3.0 * s, L * (0.06 + k * 0.1)), light, null, 10)
		cyl("FunnelTop", 1.65 * s, 1.65 * s, 0.8 * s, Vector3(0, freeboard + sup_h * 0.6 + 6.2 * s, L * (0.06 + k * 0.1)), dark, null, 10)
	if ship_class == "patrol":
		box("Cabin", Vector3(beam * 0.55, 2.6, L * 0.25), Vector3(0, freeboard + 1.3, -L * 0.02), light)

	# Main guns: turret + barrel, fore (and aft on a destroyer).
	var gun_z := [-L * 0.3, L * 0.3] if ship_class == "destroyer" else [-L * 0.28]
	for gz in gun_z:
		var face := -1.0 if gz < 0.0 else 1.0
		var t := Node3D.new()
		t.position = Vector3(0, freeboard, gz)
		t.rotation_degrees.y = 0.0 if face < 0.0 else 180.0
		add_child(t)
		box("Turret", Vector3(4.0 * s, 2.2 * s, 5.0 * s), Vector3(0, 1.1 * s, 0), light, t)
		var barrel := cyl("Barrel", 0.18 * s, 0.22 * s, 6.0 * s, Vector3(0, 1.3 * s, -5.0 * s), dark, t, 6)
		barrel.rotation_degrees.x = -90

	# AA guns on the superstructure wings (patrol boat: one aft).
	var aa_spots := [Vector3(-hb * 0.55, freeboard + sup_h, L * 0.0), Vector3(hb * 0.55, freeboard + sup_h, L * 0.0)] if ship_class == "destroyer" else [Vector3(0, freeboard, L * 0.3)]
	for p in aa_spots:
		var g := AAGun.new()
		g.position = p
		add_child(g)
		g.build(dark, 0.9 if ship_class == "destroyer" else 0.7)
		g.range_m = 1500.0 if ship_class == "destroyer" else 1000.0
		_aa.append(g)

	StaticMerge.merge(self, _aa)
	_wake = _make_wake()
	add_child(_wake)


func _make_wake() -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 8
	var prev := []
	var z0 := length * 0.5
	for i in steps + 1:
		var f := float(i) / steps
		var w := lerpf(beam * 0.5, beam * 2.5, sqrt(f))
		var a := 0.45 * pow(1.0 - f, 2.0)
		var cur := [Vector3(-w, 0.15, z0 + f * length * 2.0), Vector3(w, 0.15, z0 + f * length * 2.0), a]
		if i > 0:
			for v in [[prev[0], prev[2]], [cur[1], a], [prev[1], prev[2]], [prev[0], prev[2]], [cur[0], a], [cur[1], a]]:
				st.set_color(Color(0.95, 0.97, 1.0, v[1]))
				st.set_normal(Vector3.UP)
				st.add_vertex(v[0])
		prev = cur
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
	return mi
