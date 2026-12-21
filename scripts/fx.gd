class_name Fx
extends RefCounted
## One-shot visual effects built from CPU particles: explosions, bullet
## sparks, water splashes, burning wrecks and smoke trails. Each effect
## frees itself when done. Shared meshes and materials are made once.

static var _fire_mesh: SphereMesh
static var _smoke_mesh: SphereMesh
static var _debris_mesh: BoxMesh
static var _spark_mesh: SphereMesh
static var _splash_mesh: SphereMesh


static func _mat(c: Color, emissive: bool, alpha: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	# Unshaded fire is multiplied up (HDR) so it stays orange after tonemapping.
	m.albedo_color = Color(c.r * 3.0, c.g * 3.0, c.b * 3.0, c.a) if emissive else c
	m.vertex_color_use_as_albedo = true
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emissive:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.roughness = 1.0
	return m


static func _sphere(r: float, mat: Material) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 8
	s.rings = 4
	s.material = mat
	return s


static func _init_meshes() -> void:
	if _fire_mesh:
		return
	_fire_mesh = _sphere(1.0, _mat(Color.WHITE, true, true))
	_smoke_mesh = _sphere(1.0, _mat(Color.WHITE, false, true))
	_spark_mesh = _sphere(0.15, _mat(Color.WHITE, true, false))
	_splash_mesh = _sphere(0.6, _mat(Color.WHITE, false, true))
	_debris_mesh = BoxMesh.new()
	_debris_mesh.size = Vector3(0.6, 0.3, 0.8)
	_debris_mesh.material = _mat(Color(0.15, 0.15, 0.15), false, false)


static func _ramp(colors: Array) -> Gradient:
	var offs := PackedFloat32Array()
	for i in colors.size():
		offs.append(float(i) / (colors.size() - 1))
	var g := Gradient.new()
	g.offsets = offs
	g.colors = PackedColorArray(colors)
	return g


static func _root(tree: SceneTree) -> Node:
	return tree.current_scene if tree.current_scene else tree.root


static func _particles(mesh: Mesh, amount: int, life: float, one_shot: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = mesh
	p.amount = amount
	p.lifetime = life
	p.one_shot = one_shot
	p.explosiveness = 0.95 if one_shot else 0.0
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	return p


## Adds the effect to the scene and frees it after `ttl` seconds.
static func _spawn(tree: SceneTree, node: Node3D, pos: Vector3, ttl: float) -> void:
	var root := _root(tree)
	root.add_child(node)
	node.global_position = pos
	for c in node.get_children():
		if c is CPUParticles3D:
			c.emitting = true
	if node is CPUParticles3D:
		node.emitting = true
	tree.create_timer(ttl, false).timeout.connect(node.queue_free)


## Fireball, smoke and flying debris. size 1 = a car-sized blast.
static func explosion(tree: SceneTree, pos: Vector3, size := 1.0) -> void:
	_init_meshes()
	var root := Node3D.new()
	root.name = "Explosion"
	var fire := _particles(_fire_mesh, 24, 0.9, true)
	fire.direction = Vector3.UP
	fire.spread = 180.0
	fire.initial_velocity_min = 4.0 * size
	fire.initial_velocity_max = 14.0 * size
	fire.damping_min = 8.0
	fire.damping_max = 12.0
	fire.gravity = Vector3(0, 3, 0)
	fire.scale_amount_min = 1.5 * size
	fire.scale_amount_max = 4.0 * size
	fire.color_ramp = _ramp([Color(1, 0.9, 0.5, 1), Color(1, 0.45, 0.05, 0.95), Color(0.75, 0.15, 0.02, 0.7), Color(0.1, 0.05, 0.03, 0.0)])
	root.add_child(fire)
	var smoke := _particles(_smoke_mesh, 18, 4.0, true)
	smoke.explosiveness = 0.7
	smoke.direction = Vector3.UP
	smoke.spread = 60.0
	smoke.initial_velocity_min = 2.0 * size
	smoke.initial_velocity_max = 6.0 * size
	smoke.gravity = Vector3(0, 2, 0)
	smoke.scale_amount_min = 2.5 * size
	smoke.scale_amount_max = 5.0 * size
	smoke.color_ramp = _ramp([Color(0.1, 0.09, 0.08, 0.0), Color(0.12, 0.11, 0.1, 0.85), Color(0.3, 0.3, 0.3, 0.5), Color(0.5, 0.5, 0.5, 0.0)])
	root.add_child(smoke)
	var debris := _particles(_debris_mesh, 14, 2.5, true)
	debris.direction = Vector3.UP
	debris.spread = 70.0
	debris.initial_velocity_min = 8.0 * sqrt(size)
	debris.initial_velocity_max = 22.0 * sqrt(size)
	debris.gravity = Vector3(0, -9.8, 0)
	debris.angular_velocity_min = -400.0
	debris.angular_velocity_max = 400.0
	debris.scale_amount_min = 0.5 * size
	debris.scale_amount_max = 1.5 * size
	root.add_child(debris)
	_spawn(tree, root, pos, 4.5)


## Small spark puff where a bullet hits metal or concrete.
static func sparks(tree: SceneTree, pos: Vector3) -> void:
	_init_meshes()
	var p := _particles(_spark_mesh, 6, 0.35, true)
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 10.0
	p.gravity = Vector3(0, -9.8, 0)
	p.color = Color(1.0, 0.8, 0.3)
	_spawn(tree, p, pos, 0.6)


## Dust puff where a bullet hits the ground.
static func dust(tree: SceneTree, pos: Vector3) -> void:
	_init_meshes()
	var p := _particles(_smoke_mesh, 4, 0.8, true)
	p.direction = Vector3.UP
	p.spread = 40.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	p.color_ramp = _ramp([Color(0.55, 0.48, 0.35, 0.7), Color(0.55, 0.5, 0.4, 0.0)])
	_spawn(tree, p, pos, 1.0)


## White water column. size 1 = a bullet or small bomb.
static func splash(tree: SceneTree, pos: Vector3, size := 0.3) -> void:
	_init_meshes()
	var p := _particles(_splash_mesh, int(clampf(6.0 + 14.0 * size, 6, 30)), 1.2 + size * 0.5, true)
	p.direction = Vector3.UP
	p.spread = 12.0
	p.initial_velocity_min = 5.0 * size + 2.0
	p.initial_velocity_max = 14.0 * size + 4.0
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.6 * maxf(size, 0.3)
	p.scale_amount_max = 2.0 * maxf(size, 0.3)
	p.color_ramp = _ramp([Color(0.95, 0.97, 1.0, 0.9), Color(0.9, 0.95, 1.0, 0.0)])
	_spawn(tree, p, Vector3(pos.x, 0.2, pos.z), 2.5 + size)


## Fire and black smoke that keeps going (a burning wreck). Attached to
## `parent` at local `offset`; free it yourself (or it goes with the parent).
static func burning(parent: Node3D, offset: Vector3, size := 1.0) -> Node3D:
	_init_meshes()
	var root := Node3D.new()
	root.name = "Burning"
	root.position = offset
	var fire := _particles(_fire_mesh, 10, 0.8, false)
	fire.direction = Vector3.UP
	fire.spread = 15.0
	fire.initial_velocity_min = 2.0 * size
	fire.initial_velocity_max = 4.0 * size
	fire.scale_amount_min = 0.8 * size
	fire.scale_amount_max = 1.8 * size
	fire.color_ramp = _ramp([Color(1, 0.8, 0.3, 0.9), Color(1, 0.4, 0.05, 0.6), Color(0.2, 0.1, 0.05, 0.0)])
	root.add_child(fire)
	var smoke := _particles(_smoke_mesh, 16, 6.0, false)
	smoke.direction = Vector3.UP
	smoke.spread = 10.0
	smoke.initial_velocity_min = 4.0 * size
	smoke.initial_velocity_max = 6.0 * size
	smoke.gravity = Vector3(1.0, 1.0, 0)
	smoke.scale_amount_min = 1.5 * size
	smoke.scale_amount_max = 3.0 * size
	smoke.color_ramp = _ramp([Color(0.12, 0.11, 0.1, 0.8), Color(0.2, 0.2, 0.2, 0.5), Color(0.4, 0.4, 0.4, 0.0)])
	root.add_child(smoke)
	parent.add_child(root)
	for c in root.get_children():
		c.emitting = true
	return root


## Grey smoke trail for a rocket or missile (attach to it; local_coords off).
static func trail(parent: Node3D, offset: Vector3, size := 1.0) -> CPUParticles3D:
	_init_meshes()
	var p := _particles(_smoke_mesh, 60, 3.0, false)
	p.spread = 6.0
	p.direction = Vector3(0, 0, 1)
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.0
	p.scale_amount_min = 0.6 * size
	p.scale_amount_max = 1.4 * size
	p.color_ramp = _ramp([Color(1, 0.8, 0.5, 0.9), Color(0.85, 0.85, 0.85, 0.6), Color(0.9, 0.9, 0.9, 0.0)])
	p.position = offset
	parent.add_child(p)
	p.emitting = true
	return p
