extends Node
## External stores: bombs, rockets, drop tanks and (later) missiles that hang
## on the aircraft and can be released (Enter / gamepad LB).
##
## Loadouts come from the plane's spec ("stores" in aircraft_data / planes/*.gd):
##   {"type": "bomb" | "rocket" | "tank" | "missile", "name", "mass" kg, "pos" (body space)}
## While attached, stores add mass and drag to the flight model. Released
## stores fly on their own (gravity, drag, rocket thrust) and explode on impact
## through the shared damage interface (scripts/damage.gd, Damage.explode_at)
## when that file is present.

signal message(text: String)

const MB := preload("res://scripts/mesh_builder.gd")
const DAMAGE_PATH := "res://scripts/damage.gd"

## Per type: drag added while attached (fraction of the plane's cd0 scale),
## blast radius m, damage, rocket burn s, rocket thrust m/s^2.
const TYPES := {
	"bomb": {"drag": 0.0012, "radius": 12.0, "damage": 60.0, "burn": 0.0, "accel": 0.0, "cd": 0.0004},
	"rocket": {"drag": 0.0006, "radius": 5.0, "damage": 25.0, "burn": 1.8, "accel": 60.0, "cd": 0.0008},
	"tank": {"drag": 0.003, "radius": 0.0, "damage": 0.0, "burn": 0.0, "accel": 0.0, "cd": 0.002},
	"missile": {"drag": 0.0008, "radius": 15.0, "damage": 100.0, "burn": 2.5, "accel": 200.0, "cd": 0.00006, "guided": true},
	"hvar": {"drag": 0.0008, "radius": 10.0, "damage": 50.0, "burn": 1.0, "accel": 230.0, "cd": 0.0003},
}


static func type_of(def: Dictionary) -> Dictionary:
	if def.get("style", "") == "hvar":
		return TYPES.hvar
	return TYPES.get(def.type, TYPES.bomb)

var plane   ## aircraft.gd
var world   ## world.gd
var _attached := []   ## [{def, node}]
var _flying := []     ## released stores in flight
var _mats := {}


func _ready() -> void:
	_mats = {
		"bomb": _mat(Color(0.32, 0.33, 0.28), 0.6, 0.3),
		"band": _mat(Color(0.85, 0.7, 0.15), 0.5, 0.1),
		"rocket": _mat(Color(0.45, 0.42, 0.38), 0.5, 0.4),
		"wood": _mat(Color(0.55, 0.4, 0.22), 0.8, 0.0),
		"tank": _mat(Color(0.7, 0.72, 0.74), 0.35, 0.7),
		"missile": _mat(Color(0.9, 0.9, 0.88), 0.4, 0.1),
		"seeker": _mat(Color(0.08, 0.1, 0.12), 0.1, 0.5),
		"flash": _flash_mat(),
	}


func _mat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _flash_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.7, 0.3, 0.9)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.55, 0.15)
	m.emission_energy_multiplier = 6.0
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


## Hang the plane's full loadout on `model` (called after every spawn).
func load_out(model: Node3D) -> void:
	if _mats.is_empty():
		_ready()
	for a in _attached:
		if is_instance_valid(a.node):
			a.node.queue_free()
	_attached.clear()
	for def in plane.spec.get("stores", []):
		var node := _build(def)
		node.position = def.pos
		model.add_child(node)
		_attached.append({"def": def, "node": node})
	_update_plane()


func remaining() -> int:
	return _attached.size()


func _update_plane() -> void:
	var m := 0.0
	var d := 0.0
	for a in _attached:
		m += float(a.def.get("mass", 0.0))
		d += float(type_of(a.def).drag)
	plane.store_mass = m
	plane.store_drag = d


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("release_store") and plane and not plane.crashed_flag:
		release_next()


## Releases the next store. Rockets go in left/right pairs.
func release_next() -> bool:
	if _attached.is_empty():
		message.emit("No stores left")
		return false
	var a: Dictionary = _attached.pop_front()
	_release(a)
	if a.def.type == "rocket":
		for i in _attached.size():
			var b: Dictionary = _attached[i]
			if b.def.type == "rocket" and signf(b.def.pos.x) != signf(a.def.pos.x):
				_attached.remove_at(i)
				_release(b)
				break
	_update_plane()
	var left := _attached.size()
	message.emit("%s away%s" % [a.def.name, ("  (%d left)" % left) if left > 0 else ""])
	return true


func _release(a: Dictionary) -> void:
	var node: Node3D = a.node
	var xf := node.global_transform
	node.get_parent().remove_child(node)
	get_tree().current_scene.add_child(node)
	node.global_transform = xf
	var t: Dictionary = type_of(a.def)
	var fwd: Vector3 = -plane.global_basis.z
	var vel: Vector3 = plane.velocity - plane.global_basis.y * (1.5 if not a.def.type in ["rocket", "missile"] else 0.0)
	var f := {"node": node, "vel": vel, "t": 0.0, "type": a.def.type, "fwd": fwd, "def": t, "spin": 0.0}
	if t.get("guided", false):
		f.target = _pick_target(node.global_position, fwd)
		f.trail = _make_trail(node)
		if f.target:
			message.emit("%s: locked on %s" % [a.def.name, String(f.target.name)])
	_flying.append(f)


## Air-to-air seeker: the nearest damageable target within 30 degrees of the
## nose and 10 km. Returns null when nothing is in the seeker's view.
func _pick_target(from: Vector3, fwd: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := 10000.0
	for n in get_tree().get_nodes_in_group("damageable"):
		if not (n is Node3D) or n == plane:
			continue
		var to: Vector3 = (n as Node3D).global_position - from
		var d := to.length()
		if d < 50.0 or d > best_d:
			continue
		if fwd.angle_to(to) < deg_to_rad(30.0):
			best = n
			best_d = d
	return best


## Smoke trail that follows the missile while the motor burns.
func _make_trail(node: Node3D) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 60
	p.lifetime = 2.5
	p.local_coords = false
	var pm := SphereMesh.new()
	pm.radius = 0.5
	pm.height = 1.0
	pm.radial_segments = 6
	pm.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.85, 0.85, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.material = mat
	p.mesh = pm
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.5
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	node.add_child(p)
	p.position = Vector3(0, 0, 1.6)
	return p


func _physics_process(delta: float) -> void:
	for i in range(_flying.size() - 1, -1, -1):
		var f: Dictionary = _flying[i]
		var node: Node3D = f.node
		if not is_instance_valid(node):
			_flying.remove_at(i)
			continue
		f.t += delta
		var v: Vector3 = f.vel
		var d: Dictionary = f.def
		if d.get("guided", false) and f.t > 0.3:
			# Proportional navigation toward the target, turn limited to 30 g.
			var tgt = f.get("target")
			if tgt != null and is_instance_valid(tgt):
				var to: Vector3 = (tgt as Node3D).global_position - node.global_position
				if to.length() < 12.0:
					_explode(node.global_position, d.radius, d.damage)
					node.queue_free()
					_flying.remove_at(i)
					continue
				var want := to.normalized() * maxf(v.length(), 1.0)
				var turn := (want - v).limit_length(30.0 * 9.81 * delta)
				v += turn
				f.fwd = v.normalized()
		if f.t < d.burn:
			v += (f.fwd as Vector3) * d.accel * delta
		elif f.has("trail") and is_instance_valid(f.trail):
			(f.trail as CPUParticles3D).emitting = false
		v += Vector3.DOWN * 9.81 * delta
		var rho := exp(-maxf(node.global_position.y, 0.0) / 8500.0)
		v -= v * v.length() * d.cd * rho * delta
		f.vel = v
		node.global_position += v * delta
		if v.length() > 1.0:
			# Fins keep bombs and rockets pointing along their path.
			var dir := v.normalized()
			var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.FORWARD
			var target := Basis.looking_at(dir, up)
			node.global_basis = node.global_basis.slerp(target, clampf(delta * (2.0 if f.type == "tank" else 4.0), 0.0, 1.0)).orthonormalized()
		var p := node.global_position
		var surf: float = world.surface_height(p) if world and world.has_method("surface_height") else 0.0
		if d.get("guided", false) and f.t > 40.0:
			_explode(p, d.radius * 0.5, 0.0)  # self-destruct
		if p.y <= surf or f.t > 40.0:
			if f.t <= 40.0 and d.radius > 0.0:
				_explode(Vector3(p.x, surf, p.z), d.radius, d.damage)
			node.queue_free()
			_flying.remove_at(i)


func _explode(pos: Vector3, radius: float, damage: float) -> void:
	if ResourceLoader.exists(DAMAGE_PATH):
		var dmg = load(DAMAGE_PATH)
		if dmg.has_method("explode_at"):
			dmg.explode_at(get_tree(), pos, radius, damage, plane)
	# Flash that grows and fades, plus a dust/smoke burst.
	var flash := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 12
	sm.rings = 6
	flash.mesh = sm
	flash.material_override = _mats.flash.duplicate()
	get_tree().current_scene.add_child(flash)
	flash.global_position = pos
	var tw := flash.create_tween()
	tw.tween_property(flash, "scale", Vector3.ONE * radius, 0.35)
	tw.parallel().tween_property(flash.material_override, "albedo_color:a", 0.0, 0.6)
	tw.tween_callback(flash.queue_free)
	var smoke := CPUParticles3D.new()
	smoke.one_shot = true
	smoke.amount = 24
	smoke.lifetime = 3.0
	smoke.explosiveness = 0.9
	var pm := SphereMesh.new()
	pm.radius = 1.0
	pm.height = 2.0
	pm.radial_segments = 6
	pm.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.27, 0.22, 0.7)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.material = mat
	smoke.mesh = pm
	smoke.direction = Vector3.UP
	smoke.spread = 60.0
	smoke.initial_velocity_min = 4.0
	smoke.initial_velocity_max = 10.0
	smoke.gravity = Vector3(0, 1.0, 0)
	smoke.scale_amount_min = radius * 0.15
	smoke.scale_amount_max = radius * 0.35
	get_tree().current_scene.add_child(smoke)
	smoke.global_position = pos
	smoke.emitting = true
	get_tree().create_timer(4.0).timeout.connect(smoke.queue_free)


# ---------------------------------------------------------------- meshes (point along -Z)

func _build(def: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = String(def.name).replace(" ", "")
	var mass: float = def.get("mass", 11.3)
	match def.type:
		"rocket" when def.get("style", "") == "hvar":
			_part(root, _tube([Vector3(0, 0, -0.75), Vector3(0, 0, 0.9)], 0.065), "rocket")
			_part(root, _cone(0.065, 0.22, Vector3(0, 0, -0.97)), "band")
			for k in 4:
				var fin := BoxMesh.new()
				fin.size = Vector3(0.006, 0.26, 0.2)
				var fi := _part(root, fin, "rocket")
				fi.position = Vector3(0, 0, 0.8)
				fi.rotation = Vector3(0, 0, PI * 0.25 + k * PI * 0.5)
			# Launch rail / post to the wing.
			var post := BoxMesh.new()
			post.size = Vector3(0.03, 0.12, 0.25)
			var po := _part(root, post, "rocket")
			po.position = Vector3(0, 0.1, -0.2)
		"rocket":
			_part(root, _tube([Vector3(0, 0, -0.25), Vector3(0, 0, 0.2)], 0.045), "rocket")
			_part(root, _cone(0.045, 0.18, Vector3(0, 0, -0.34)), "rocket")
			# Le Prieur rockets ride on a long wooden guide stick.
			_part(root, _tube([Vector3(0, -0.03, 0.2), Vector3(0, -0.03, 1.3)], 0.012), "wood")
		"missile":
			# Air-to-air missile: white body, dark seeker head, canards and tail fins.
			var k := pow(mass / 86.0, 1.0 / 3.0)
			var r := 0.064 * k
			var half := 1.45 * k
			_part(root, _tube([Vector3(0, 0, -half + 0.25 * k), Vector3(0, 0, half)], r), "missile")
			_part(root, _cone(r, 0.25 * k, Vector3(0, 0, -half)), "seeker")
			for j in 4:
				var a := PI * 0.25 + j * PI * 0.5
				var can := BoxMesh.new()
				can.size = Vector3(0.006, 0.28 * k, 0.16 * k)
				var ci := _part(root, can, "missile")
				ci.position = Vector3(0, 0, -half + 0.45 * k)
				ci.rotation = Vector3(0, 0, a)
				var fin := BoxMesh.new()
				fin.size = Vector3(0.006, 0.4 * k, 0.24 * k)
				var fi := _part(root, fin, "missile")
				fi.position = Vector3(0, 0, half - 0.14 * k)
				fi.rotation = Vector3(0, 0, a)
			var rail := BoxMesh.new()
			rail.size = Vector3(0.05, 0.1, 1.2 * k)
			var ra := _part(root, rail, "rocket")
			ra.position = Vector3(0, r + 0.05, 0)
		"tank":
			var body := MB.new()
			var ids := []
			for k in 9:
				var u := float(k) / 8.0
				var z := lerpf(-0.9, 0.9, u)
				var r := 0.22 * sqrt(maxf(sin(u * PI), 0.02))
				ids.append(body.add_ring(MB.section(z, r, r, -r, 0.0, 12, 2.0)))
			for k in 8:
				body.bridge(ids[k], ids[k + 1], 12)
			_part(root, body.commit(false), "tank")
			root.scale = Vector3.ONE * pow(mass / 205.0, 1.0 / 3.0)
		_:
			# Bomb: streamlined body, nose band, four tail fins.
			var b := MB.new()
			var ids2 := []
			var n := 10
			var prof := [[-0.28, 0.01], [-0.24, 0.05], [-0.16, 0.075], [0.0, 0.08], [0.12, 0.065], [0.24, 0.03], [0.3, 0.01]]
			for pr in prof:
				ids2.append(b.add_ring(MB.section(pr[0], pr[1], pr[1], -pr[1], 0.0, n, 2.0)))
			for k in prof.size() - 1:
				b.bridge(ids2[k], ids2[k + 1], n)
			_part(root, b.commit(false), "bomb")
			var band := CylinderMesh.new()
			band.top_radius = 0.081
			band.bottom_radius = 0.081
			band.height = 0.03
			band.radial_segments = n
			var bi := _part(root, band, "band")
			bi.position = Vector3(0, 0, -0.12)
			bi.rotation_degrees = Vector3(90, 0, 0)
			for k in 4:
				var fin := BoxMesh.new()
				fin.size = Vector3(0.005, 0.16, 0.12)
				var fi := _part(root, fin, "bomb")
				fi.position = Vector3(0, 0, 0.27)
				fi.rotation = Vector3(0, 0, PI * 0.25 + k * PI * 0.5)
			root.scale = Vector3.ONE * pow(mass / 11.3, 1.0 / 3.0) * (0.75 if mass > 50.0 else 1.0)
	return root


func _part(parent: Node3D, mesh: Mesh, mat_key: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mats[mat_key]
	parent.add_child(mi)
	return mi


func _tube(pts: Array, r: float) -> Mesh:
	return MB.tube(PackedVector3Array(pts), r, 8).commit(true)


func _cone(r: float, h: float, at: Vector3) -> Mesh:
	var mb := MB.new()
	var ring := mb.add_ring(MB.section(at.z + h, r, r, -r, 0.0, 8, 2.0))
	mb.cap(ring, 8, at, false)
	mb.cap(ring, 8, Vector3(0, 0, at.z + h), true)
	return mb.commit(true)
