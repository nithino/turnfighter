extends Node3D
## M0 tech test entry point. Builds the world, the player's plane, a chase
## camera, the HUD/touch controls, and handles the stress-test options.

const AircraftModel := preload("res://scripts/aircraft_model.gd")
const PlaneController := preload("res://scripts/plane_controller.gd")
const AIPlane := preload("res://scripts/ai_plane.gd")
const World := preload("res://scripts/world.gd")
const Hud := preload("res://scripts/hud.gd")

var world
var plane
var model
var camera: Camera3D
var hud
var ai_root: Node3D
var autopilot := false
var _autopilot_angle := 0.0

const PAINTS := [
	[Color(0.9, 0.25, 0.2), Color(0.95, 0.95, 0.95), Color(0.15, 0.3, 0.8)],
	[Color(1.0, 0.8, 0.1), Color(0.15, 0.15, 0.15), Color(0.95, 0.4, 0.1)],
	[Color(0.2, 0.7, 0.4), Color(0.9, 0.9, 0.8), Color(0.6, 0.3, 0.8)],
	[Color(0.3, 0.5, 0.95), Color(1.0, 1.0, 1.0), Color(1.0, 0.3, 0.5)],
]
var _paint_index := 0


func _ready() -> void:
	world = World.new()
	world.name = "World"
	add_child(world)

	plane = PlaneController.new()
	plane.name = "Player"
	plane.world = world
	plane.position = Vector3(0, 120, 300)
	add_child(plane)
	model = AircraftModel.new()
	model.name = "Model"
	model.segments = Settings.detail_segments()
	plane.add_child(model)
	plane.reset_plane()

	ai_root = Node3D.new()
	ai_root.name = "AIPlanes"
	add_child(ai_root)

	camera = Camera3D.new()
	camera.fov = 70.0
	camera.far = 4000.0
	add_child(camera)
	camera.make_current()
	_snap_camera()

	hud = Hud.new()
	hud.main = self
	add_child(hud)

	get_viewport().scaling_3d_scale = Settings.render_scale

	# Optional command-line test options, e.g.:  -- --detail=2 --ai=10 --scale=0.7 --autobench
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--detail="):
			Settings.detail_index = clampi(int(arg.get_slice("=", 1)), 0, Settings.DETAIL_PRESETS.size() - 1)
			_on_detail_changed()
		elif arg.begins_with("--ai="):
			add_ai_planes(int(arg.get_slice("=", 1)))
		elif arg.begins_with("--scale="):
			Settings.render_scale = clampf(float(arg.get_slice("=", 1)), 0.25, 1.0)
			get_viewport().scaling_3d_scale = Settings.render_scale
	Settings.detail_changed.connect(_on_detail_changed)
	plane.ring_passed.connect(func(n): hud.flash("Ring %d / %d!" % [n, world.ring_count]))
	plane.bumped.connect(func(): hud.flash("Bump! Pull up!"))


func _process(delta: float) -> void:
	if autopilot:
		_fly_autopilot(delta)
	else:
		plane.touch_roll = hud.stick_value().x
		plane.touch_pitch = hud.stick_value().y
		plane.touch_throttle = hud.throttle_input()
	_follow_camera(delta)


# ---------------------------------------------------------------- camera

func _camera_target() -> Transform3D:
	# Behind and above the plane, but only follows yaw + some pitch,
	# so rolling doesn't spin the whole world (less motion sickness for kids).
	var fwd: Vector3 = -plane.global_basis.z
	var flat := Vector3(fwd.x, fwd.y * 0.5, fwd.z).normalized()
	var pos: Vector3 = plane.global_position - flat * 15.0 + Vector3.UP * 4.0
	return Transform3D(Basis.looking_at(plane.global_position + fwd * 20.0 - pos, Vector3.UP), pos)


func _snap_camera() -> void:
	camera.global_transform = _camera_target()


func _follow_camera(delta: float) -> void:
	var t := _camera_target()
	var w := 1.0 - exp(-6.0 * delta)
	camera.global_position = camera.global_position.lerp(t.origin, w)
	camera.global_basis = camera.global_basis.slerp(t.basis.orthonormalized(), w).orthonormalized()


# ---------------------------------------------------------------- autopilot (benchmark)

func set_autopilot(on: bool) -> void:
	autopilot = on
	plane.set_physics_process(not on)
	if on:
		_autopilot_angle = 0.0


func _fly_autopilot(delta: float) -> void:
	# Fixed route over the whole map so every benchmark run renders the same things.
	_autopilot_angle += delta * 0.12
	var r := 700.0
	var p := Vector3(cos(_autopilot_angle) * r, 0, sin(_autopilot_angle) * r)
	p.y = maxf(world.height_at(p.x, p.z), 0.0) + 90.0
	var tangent := Vector3(-sin(_autopilot_angle), 0, cos(_autopilot_angle))
	plane.look_at_from_position(p, p + tangent, Vector3.UP)
	plane.rotate_object_local(Vector3.FORWARD, deg_to_rad(15.0))


# ---------------------------------------------------------------- stress-test options

func _on_detail_changed() -> void:
	model.segments = Settings.detail_segments()
	model.rebuild()
	for ai in ai_root.get_children():
		var m = ai.get_child(0)
		m.segments = Settings.detail_segments()
		m.rebuild()


func add_ai_planes(n: int) -> void:
	var rng := RandomNumberGenerator.new()
	for i in n:
		var ai := AIPlane.new()
		ai.centre = Vector3(rng.randf_range(-300, 300), 0, rng.randf_range(-300, 300))
		ai.radius = rng.randf_range(150, 450)
		ai.height = rng.randf_range(110, 220)
		ai.speed = rng.randf_range(35, 60)
		ai.angle = rng.randf() * TAU
		var m := AircraftModel.new()
		m.segments = Settings.detail_segments()
		var pal: Array = PAINTS[rng.randi() % PAINTS.size()]
		m.primary = pal[0]
		m.secondary = pal[1]
		m.trim = pal[2]
		ai.add_child(m)
		ai_root.add_child(ai)


func clear_ai_planes() -> void:
	for c in ai_root.get_children():
		c.queue_free()


func ai_count() -> int:
	return ai_root.get_child_count()


func cycle_render_scale() -> void:
	var steps := [1.0, 0.85, 0.7, 0.5]
	var i := steps.find(Settings.render_scale)
	Settings.render_scale = steps[(i + 1) % steps.size()]
	get_viewport().scaling_3d_scale = Settings.render_scale

	# Optional command-line test options, e.g.:  -- --detail=2 --ai=10 --scale=0.7 --autobench
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--detail="):
			Settings.detail_index = clampi(int(arg.get_slice("=", 1)), 0, Settings.DETAIL_PRESETS.size() - 1)
			_on_detail_changed()
		elif arg.begins_with("--ai="):
			add_ai_planes(int(arg.get_slice("=", 1)))
		elif arg.begins_with("--scale="):
			Settings.render_scale = clampf(float(arg.get_slice("=", 1)), 0.25, 1.0)
			get_viewport().scaling_3d_scale = Settings.render_scale


func cycle_paint() -> void:
	_paint_index = (_paint_index + 1) % PAINTS.size()
	var p: Array = PAINTS[_paint_index]
	model.set_paint(p[0], p[1], p[2])


func reset_player() -> void:
	plane.reset_plane()
	world.reset_rings()
	_snap_camera()
