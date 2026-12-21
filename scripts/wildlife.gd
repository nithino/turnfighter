extends Node3D
## Birds and fish. Everything is drawn with two MultiMeshes (one draw call
## each); wings and tails are animated in the vertex shader, so the CPU only
## moves the flock centres and a few hundred transforms per frame.
##
## Birds: flocks wander over the hills, gulls circle the carrier. Flying
## through a bird counts as a bird strike (signal; the bird is removed).
## Fish: schools swim in the shallow water around the coast, and now and
## then one jumps out of the water.

signal bird_strike

var world   ## world.gd
var plane: Node3D  ## the player's aircraft, for bird strikes (optional)

const FLOCKS := 9
const BIRDS_PER_FLOCK := 11
const GULLS := 14
const SCHOOLS := 14
const FISH_PER_SCHOOL := 16
const STRIKE_RADIUS := 3.2

var _rng := RandomNumberGenerator.new()
var _time := 0.0

var _bird_mm: MultiMesh
var _flocks := []      ## {centre, vel, alt, offsets[], alive[]}
var _gull_alive := []
var _fish_mm: MultiMesh
var _schools := []     ## {centre, radius, depth, speed, phase, jump_t, jump_i}
var _bird_buf := PackedFloat32Array()   ## MultiMesh buffer: 12 transform + 4 custom floats per instance
var _fish_buf := PackedFloat32Array()
var _cam_pos := Vector3.ZERO

const BIRD_VIEW := 1500.0   ## birds further than this are not updated (too small to see)
const FISH_VIEW := 600.0
const HIDDEN := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3(0, -500, 0))


func _ready() -> void:
	_rng.seed = 4242
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_build_birds()
	_build_fish()


# ---------------------------------------------------------------- meshes

const BIRD_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 colour : source_color = vec4(0.2, 0.2, 0.22, 1.0);
uniform vec4 belly : source_color = vec4(0.85, 0.85, 0.85, 1.0);
varying float shade;
void vertex() {
	float phase = INSTANCE_CUSTOM.x * 6.2831;
	float rate = 6.0 + INSTANCE_CUSTOM.y * 5.0;
	// Gliding part of the time, flapping the rest.
	float glide = smoothstep(0.2, 0.6, sin(TIME * 0.7 + phase));
	float flap = sin(TIME * rate + phase) * (1.0 - glide * 0.85);
	float span = abs(VERTEX.x);
	VERTEX.y += span * span * 0.9 * flap + span * 0.12;
	shade = INSTANCE_CUSTOM.z;
}
void fragment() {
	ALBEDO = mix(colour.rgb, belly.rgb, shade);
	ROUGHNESS = 0.9;
}
"""

const FISH_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 colour : source_color = vec4(0.25, 0.35, 0.45, 1.0);
uniform vec4 belly : source_color = vec4(0.8, 0.82, 0.85, 1.0);
void vertex() {
	float phase = INSTANCE_CUSTOM.x * 6.2831;
	float tail = max(VERTEX.z, 0.0);
	VERTEX.x += sin(TIME * 9.0 + phase - VERTEX.z * 2.5) * 0.18 * tail * tail;
}
void fragment() {
	ALBEDO = mix(colour.rgb, belly.rgb, clamp(-NORMAL.y, 0.0, 1.0) * 0.0 + 0.15);
	ROUGHNESS = 0.4;
	METALLIC = 0.3;
}
"""


## Bird: body, head, tail and two wings, about 1.6 m wingspan. Faces -Z.
func _bird_mesh() -> ArrayMesh:
	var v := PackedVector3Array()
	var add := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		v.append(a); v.append(b); v.append(c)
	var nose := Vector3(0, 0, -0.38)
	var tailp := Vector3(0, 0.0, 0.42)
	var top := Vector3(0, 0.07, 0)
	var bot := Vector3(0, -0.06, 0)
	var l := Vector3(-0.07, 0, 0)
	var r := Vector3(0.07, 0, 0)
	for side in [l, r]:
		add.call(nose, top, side)
		add.call(nose, side, bot)
		add.call(tailp, side, top)
		add.call(tailp, bot, side)
	# Tail fan
	add.call(Vector3(0, 0, 0.3), Vector3(-0.12, 0, 0.55), Vector3(0.12, 0, 0.55))
	# Wings: swept, tapered, two panels each so the tip bends more.
	for sx in [-1.0, 1.0]:
		var root_f := Vector3(0.05 * sx, 0.02, -0.12)
		var root_b := Vector3(0.05 * sx, 0.02, 0.12)
		var mid_f := Vector3(0.45 * sx, 0.03, -0.1)
		var mid_b := Vector3(0.45 * sx, 0.03, 0.14)
		var tip := Vector3(0.82 * sx, 0.02, 0.12)
		add.call(root_f, mid_f, root_b)
		add.call(mid_f, mid_b, root_b)
		add.call(mid_f, tip, mid_b)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.generate_normals()
	return st.commit()


## Fish: a fusiform body with a forked tail and a dorsal fin, ~1.2 m. Faces -Z.
func _fish_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 6
	var zs := [-0.6, -0.45, -0.15, 0.2, 0.45, 0.55]
	var rs := [0.0, 0.1, 0.16, 0.12, 0.05, 0.03]
	var rings := []
	for k in zs.size():
		var ring := []
		for i in n:
			var a := TAU * i / n
			ring.append(Vector3(cos(a) * rs[k] * 0.75, sin(a) * rs[k], zs[k]))
		rings.append(ring)
	for k in zs.size() - 1:
		for i in n:
			var j := (i + 1) % n
			var a: Vector3 = rings[k][i]
			var b: Vector3 = rings[k][j]
			var c: Vector3 = rings[k + 1][i]
			var d: Vector3 = rings[k + 1][j]
			for p in [a, c, b, b, c, d]:
				st.add_vertex(p)
	# forked tail
	for p in [Vector3(0, 0, 0.5), Vector3(0, 0.28, 0.85), Vector3(0, 0.05, 0.72),
			Vector3(0, 0, 0.5), Vector3(0, -0.05, 0.72), Vector3(0, -0.24, 0.82),
			Vector3(0, 0.15, -0.2), Vector3(0, 0.32, 0.05), Vector3(0, 0.1, 0.15)]:
		st.add_vertex(p)
	st.generate_normals()
	return st.commit()


func _mm_instance(mesh: Mesh, shader_code: String, count: int, colours: Array) -> MultiMesh:
	var sh := Shader.new()
	sh.code = shader_code
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("colour", colours[0])
	mat.set_shader_parameter("belly", colours[1])
	mesh.surface_set_material(0, mat)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# The instances move all over the map; give it a huge box so it is never culled.
	mmi.custom_aabb = AABB(Vector3(-30000, -100, -30000), Vector3(60000, 3000, 60000))
	add_child(mmi)
	return mm


# ---------------------------------------------------------------- birds

func _build_birds() -> void:
	var count := FLOCKS * BIRDS_PER_FLOCK + GULLS
	_bird_mm = _mm_instance(_bird_mesh(), BIRD_SHADER, count, [Color(0.18, 0.17, 0.17), Color(0.6, 0.55, 0.5)])
	var half: float = world.terrain_size * 0.4 if world else 3000.0
	for f in FLOCKS:
		var c := Vector3(_rng.randf_range(-half, half), 0.0, _rng.randf_range(-half, half))
		var offs := []
		var alive := []
		for i in BIRDS_PER_FLOCK:
			# Loose V / cluster formation
			var row := (i + 1) / 2
			var side := -1.0 if i % 2 else 1.0
			offs.append(Vector3(side * row * 2.2 + _rng.randf_range(-0.8, 0.8), _rng.randf_range(-1.0, 1.0), row * 2.6 + _rng.randf_range(-0.8, 0.8)))
			alive.append(true)
		var heading := _rng.randf() * TAU
		_flocks.append({"centre": c, "heading": heading, "turn": 0.0, "alt": _rng.randf_range(50.0, 260.0),
			"speed": _rng.randf_range(11.0, 16.0), "offs": offs, "alive": alive})
	for i in GULLS:
		_gull_alive.append(true)
	_bird_buf.resize(count * 16)
	for i in count:
		var cd := Color(_rng.randf(), _rng.randf(), 0.0 if i < FLOCKS * BIRDS_PER_FLOCK else 0.85, 0.0)
		_bird_mm.set_instance_custom_data(i, cd)
		_bird_buf[i * 16 + 12] = cd.r; _bird_buf[i * 16 + 13] = cd.g; _bird_buf[i * 16 + 14] = cd.b; _bird_buf[i * 16 + 15] = cd.a


func _update_birds(delta: float) -> void:
	var idx := 0
	var half: float = world.terrain_size * 0.42 if world else 3000.0
	var hidden := HIDDEN
	for fl in _flocks:
		# Wander: slowly changing turn rate, steer back toward the island.
		fl.turn = clampf(fl.turn + _rng.randf_range(-0.05, 0.05) * delta * 10.0, -0.12, 0.12)
		var c: Vector3 = fl.centre
		if absf(c.x) > half or absf(c.z) > half:
			var to_mid := atan2(-c.x, -c.z)
			fl.heading = lerp_angle(fl.heading, to_mid, delta * 0.3)
		fl.heading += fl.turn * delta
		var dir := Vector3(sin(fl.heading), 0.0, cos(fl.heading))
		c += dir * fl.speed * delta
		var ground: float = maxf(world.height_at(c.x, c.z), 0.0) if world else 0.0
		c.y = lerpf(c.y if c.y > 0.0 else ground + fl.alt, ground + fl.alt, delta * 0.3)
		fl.centre = c
		if c.distance_squared_to(_cam_pos) > BIRD_VIEW * BIRD_VIEW:
			if not fl.get("hidden", false):
				for i in BIRDS_PER_FLOCK:
					_put(false, idx + i, hidden)
				fl.hidden = true
			idx += BIRDS_PER_FLOCK
			continue
		fl.hidden = false
		var basis := Basis.looking_at(dir, Vector3.UP).rotated(dir, -fl.turn * 3.0)
		for i in BIRDS_PER_FLOCK:
			if not fl.alive[i]:
				_put(false, idx, hidden)
			else:
				var o: Vector3 = fl.offs[i]
				var bob := Vector3(0, sin(_time * 0.8 + i) * 0.6, 0)
				var p := c + basis * o + bob
				_put(false, idx, Transform3D(basis, p))
				if _strike(p):
					fl.alive[i] = false
			idx += 1
	# Gulls circle above the carrier's stern at different heights.
	var carrier: Node3D = world.carrier if world else null
	var gulls_far := carrier == null or carrier.global_position.distance_squared_to(_cam_pos) > BIRD_VIEW * BIRD_VIEW
	for i in GULLS:
		if gulls_far or not _gull_alive[i]:
			_put(false, idx, hidden)
		else:
			var r := 35.0 + (i % 5) * 12.0
			var a := _time * (0.25 + (i % 3) * 0.05) + i * 1.7
			var centre := carrier.global_position + carrier.global_basis * Vector3(0, 0, 60)
			var p := centre + Vector3(cos(a) * r, 45.0 + (i % 4) * 14.0 + sin(_time + i) * 3.0, sin(a) * r)
			var tangent := Vector3(-sin(a), 0.0, cos(a))
			var b := Basis.looking_at(tangent, Vector3.UP).rotated(tangent, 0.35)
			_put(false, idx, Transform3D(b.scaled(Vector3.ONE * 0.85), p))
			if _strike(p):
				_gull_alive[i] = false
		idx += 1


## Writes one instance transform into a MultiMesh buffer (much faster than
## one set_instance_transform call per instance).
## (Packed arrays are copied when passed to a function, so this writes to the
## member arrays directly: fish = false -> birds.)
func _put(fish: bool, i: int, t: Transform3D) -> void:
	var o := i * 16
	var b := t.basis
	if fish:
		_fish_buf[o] = b.x.x; _fish_buf[o + 1] = b.y.x; _fish_buf[o + 2] = b.z.x; _fish_buf[o + 3] = t.origin.x
		_fish_buf[o + 4] = b.x.y; _fish_buf[o + 5] = b.y.y; _fish_buf[o + 6] = b.z.y; _fish_buf[o + 7] = t.origin.y
		_fish_buf[o + 8] = b.x.z; _fish_buf[o + 9] = b.y.z; _fish_buf[o + 10] = b.z.z; _fish_buf[o + 11] = t.origin.z
	else:
		_bird_buf[o] = b.x.x; _bird_buf[o + 1] = b.y.x; _bird_buf[o + 2] = b.z.x; _bird_buf[o + 3] = t.origin.x
		_bird_buf[o + 4] = b.x.y; _bird_buf[o + 5] = b.y.y; _bird_buf[o + 6] = b.z.y; _bird_buf[o + 7] = t.origin.y
		_bird_buf[o + 8] = b.x.z; _bird_buf[o + 9] = b.y.z; _bird_buf[o + 10] = b.z.z; _bird_buf[o + 11] = t.origin.z


func _strike(p: Vector3) -> bool:
	if plane == null or plane.get("crashed_flag"):
		return false
	if plane.global_position.distance_squared_to(p) < STRIKE_RADIUS * STRIKE_RADIUS:
		bird_strike.emit()
		return true
	return false


# ---------------------------------------------------------------- fish

func _build_fish() -> void:
	_fish_mm = _mm_instance(_fish_mesh(), FISH_SHADER, SCHOOLS * FISH_PER_SCHOOL, [Color(0.3, 0.42, 0.55), Color(0.85, 0.87, 0.9)])
	# Place schools where the water is 3-25 m deep (the shallows round the island).
	var half: float = world.terrain_size * 0.5 if world else 4000.0
	var tries := 0
	while _schools.size() < SCHOOLS and tries < 5000:
		tries += 1
		var x := _rng.randf_range(-half, half)
		var z := _rng.randf_range(-half, half)
		var h: float = world.height_at(x, z) if world else -10.0
		if h > -3.0 or h < -25.0:
			continue
		_schools.append({"centre": Vector3(x, 0, z), "radius": _rng.randf_range(10.0, 22.0),
			"depth": _rng.randf_range(0.8, 2.0), "speed": _rng.randf_range(0.15, 0.3) * (1.0 if _rng.randf() < 0.5 else -1.0),
			"phase": _rng.randf() * TAU, "jump_t": _rng.randf_range(1.0, 8.0), "jump_i": 0})
	_fish_buf.resize(_fish_mm.instance_count * 16)
	for i in _fish_mm.instance_count:
		var cd := Color(_rng.randf(), 0, 0, 0)
		_fish_mm.set_instance_custom_data(i, cd)
		_fish_buf[i * 16 + 12] = cd.r


func _update_fish(delta: float) -> void:
	var idx := 0
	var hidden := HIDDEN
	for s in _schools:
		s.jump_t -= delta
		if (s.centre as Vector3).distance_squared_to(_cam_pos) > FISH_VIEW * FISH_VIEW:
			if not s.get("hidden", false):
				for i in FISH_PER_SCHOOL:
					_put(true, idx + i, hidden)
				s.hidden = true
			idx += FISH_PER_SCHOOL
			continue
		s.hidden = false
		if s.jump_t < -1.4:
			s.jump_t = _rng.randf_range(3.0, 10.0)
			s.jump_i = _rng.randi_range(0, FISH_PER_SCHOOL - 1)
		for i in FISH_PER_SCHOOL:
			var a: float = s.phase + _time * s.speed + i * 0.35
			var lane := 1.0 + (i % 4) * 0.08
			var r: float = s.radius * lane
			var p: Vector3 = s.centre + Vector3(cos(a) * r, -s.depth - (i % 3) * 0.4, sin(a) * r)
			var dir := Vector3(-sin(a), 0.0, cos(a)) * signf(s.speed)
			var b := Basis.looking_at(dir, Vector3.UP)
			if i == s.jump_i and s.jump_t < 0.0:
				# Leap: a 1.4 s ballistic arc out of the water, nose up then down.
				var t: float = -s.jump_t / 1.4
				p.y = -0.5 + sin(t * PI) * 2.6
				var pitch := lerpf(0.9, -0.9, t)
				b = Basis.looking_at(dir + Vector3.UP * pitch, Vector3.UP)
			_put(true, idx, Transform3D(b, p) if i < FISH_PER_SCHOOL else hidden)
			idx += 1
	while idx < _fish_mm.instance_count:
		_put(true, idx, hidden)
		idx += 1


func _process(delta: float) -> void:
	_time += delta
	var cam := get_viewport().get_camera_3d()
	if cam:
		_cam_pos = cam.global_position
	_update_birds(delta)
	_update_fish(delta)
	_bird_mm.buffer = _bird_buf
	_fish_mm.buffer = _fish_buf
